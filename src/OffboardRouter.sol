// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";

import {OffboardAdapter} from "./OffboardAdapter.sol";
import {CAP_OPERATOR_ROLE} from "./RoleRegistry.sol";

/// @notice Carries one Safe's operator revocations to two enrolled testnet vaults.
contract OffboardRouter is AbstractReactive {
    uint256 public constant SOURCE_CHAIN_ID = 11155111;
    uint256 public constant BASE_CHAIN_ID = 84532;
    uint256 public constant UNICHAIN_CHAIN_ID = 1301;
    uint64 public constant CALLBACK_GAS_LIMIT = 500_000;
    bytes32 public constant CAP_OPERATOR = CAP_OPERATOR_ROLE;

    address public immutable sourceRegistry;
    address public immutable sourceSafe;
    address public immutable recoveryAdmin;

    bool public active;
    uint256 public firstSourceBlock;
    address public baseAdapter;
    address public unichainAdapter;
    mapping(bytes32 removalId => address wallet) public removedWallet;

    error InvalidAddress();
    error InvalidStartBlock();
    error AlreadyActive();
    error OnlyRecoveryAdmin();
    error UnknownRemoval(bytes32 removalId);
    error UnsupportedDestination(uint256 destinationChainId);

    event Activated(uint256 firstSourceBlock, address baseAdapter, address unichainAdapter);
    event RemovalRecorded(bytes32 indexed removalId, address indexed wallet);
    event RemovalRequested(bytes32 indexed removalId, uint256 indexed destinationChainId, address indexed adapter);
    event RequestFailed(bytes32 indexed removalId, uint256 indexed destinationChainId, bytes reason);

    constructor(address sourceRegistry_, address sourceSafe_, address recoveryAdmin_) payable {
        if (sourceRegistry_ == address(0) || sourceSafe_ == address(0) || recoveryAdmin_ == address(0)) {
            revert InvalidAddress();
        }
        sourceRegistry = sourceRegistry_;
        sourceSafe = sourceSafe_;
        recoveryAdmin = recoveryAdmin_;
    }

    modifier onlyRecoveryAdmin() {
        if (msg.sender != recoveryAdmin) revert OnlyRecoveryAdmin();
        _;
    }

    /// @notice Lock both routes and subscribe once the destination adapters are ready.
    function activate(uint256 firstSourceBlock_, address baseAdapter_, address unichainAdapter_)
        external
        onlyRecoveryAdmin
    {
        if (active) revert AlreadyActive();
        if (firstSourceBlock_ == 0) revert InvalidStartBlock();
        if (baseAdapter_ == address(0) || unichainAdapter_ == address(0)) revert InvalidAddress();

        firstSourceBlock = firstSourceBlock_;
        baseAdapter = baseAdapter_;
        unichainAdapter = unichainAdapter_;
        active = true;
        SYSTEM.subscribe(
            SOURCE_CHAIN_ID,
            sourceRegistry,
            uint256(IAccessControl.RoleRevoked.selector),
            uint256(CAP_OPERATOR),
            REACTIVE_IGNORE,
            uint160(sourceSafe)
        );
        emit Activated(firstSourceBlock_, baseAdapter_, unichainAdapter_);
    }

    /// @dev All three RoleRevoked arguments are indexed: role, removed account, sender.
    function react(LogRecord calldata log) external override onlySystem {
        if (!active || log.blockNumber < firstSourceBlock) return;
        if (log.chainId != SOURCE_CHAIN_ID || log.contractAddress != sourceRegistry) return;
        if (log.topic0 != uint256(IAccessControl.RoleRevoked.selector) || log.opCode != 4 || log.data.length != 0) {
            return;
        }
        if (log.topic1 != uint256(CAP_OPERATOR) || log.topic3 != uint160(sourceSafe)) return;
        if (log.topic2 == 0 || log.topic2 > type(uint160).max) return;

        bytes32 removalId = keccak256(abi.encode(log.chainId, log.contractAddress, log.txHash, log.logIndex));
        if (removedWallet[removalId] != address(0)) return;
        address wallet = address(uint160(log.topic2));
        removedWallet[removalId] = wallet;
        emit RemovalRecorded(removalId, wallet);

        _request(removalId, wallet, BASE_CHAIN_ID, baseAdapter);
        _request(removalId, wallet, UNICHAIN_CHAIN_ID, unichainAdapter);
    }

    /// @notice Reissue one recorded removal. Wallets and adapter addresses cannot be supplied by the caller.
    function retry(bytes32 removalId, uint256 destinationChainId) external onlyRecoveryAdmin {
        address wallet = removedWallet[removalId];
        if (wallet == address(0)) revert UnknownRemoval(removalId);
        if (destinationChainId == BASE_CHAIN_ID) {
            _request(removalId, wallet, BASE_CHAIN_ID, baseAdapter);
        } else if (destinationChainId == UNICHAIN_CHAIN_ID) {
            _request(removalId, wallet, UNICHAIN_CHAIN_ID, unichainAdapter);
        } else {
            revert UnsupportedDestination(destinationChainId);
        }
    }

    function _request(bytes32 removalId, address wallet, uint256 destinationChainId, address adapter) private {
        // The proxy replaces the reserved address with this router's address before delivery.
        bytes memory payload = abi.encodeCall(OffboardAdapter.applyRemoval, (address(0), removalId, wallet));
        ISystemContract.CallbackConfiguration_V_1_0 memory config = ISystemContract.CallbackConfiguration_V_1_0({
            chainId: destinationChainId, recipient: adapter, gasLimit: CALLBACK_GAS_LIMIT, payload: payload
        });
        // A rejected request on Lasna must leave the removal available to retry on that route.
        try SYSTEM.requestCallbackV_1_0(config) {
            emit RemovalRequested(removalId, destinationChainId, adapter);
        } catch (bytes memory reason) {
            emit RequestFailed(removalId, destinationChainId, reason);
        }
    }
}
