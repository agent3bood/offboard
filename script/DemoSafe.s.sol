// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Script} from "forge-std/Script.sol";
import {Safe, Enum} from "@safe/Safe.sol";
import {SafeProxyFactory} from "@safe/proxies/SafeProxyFactory.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {DemoVault} from "../src/DemoVault.sol";
import {CAP_OPERATOR_ROLE} from "../src/RoleRegistry.sol";
import {OffboardSafeModule} from "../src/OffboardSafeModule.sol";
import {ModuleManager} from "@safe/base/ModuleManager.sol";

/// @notice Terminal alternative to the Safe transaction builder for two dedicated demo signers.
contract DemoSafe is Script {
    Safe private constant SINGLETON = Safe(payable(0x41675C099F32341bf84BFc5382aF534df5C7461a));
    SafeProxyFactory private constant FACTORY = SafeProxyFactory(0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67);

    modifier onVaultTestnet() {
        require(block.chainid == 11155111 || block.chainid == 84532 || block.chainid == 1301, "wrong chain");
        _;
    }

    /// @dev A fixed salt with a setup-specific address makes a repeated setup safe to resume.
    function createSafe() external onVaultTestnet returns (address account) {
        address[] memory owners = _owners();
        require(keccak256(bytes(SINGLETON.VERSION())) == keccak256("1.4.1"), "unexpected Safe version");
        bytes memory setup = abi.encodeCall(
            Safe.setup, (owners, 2, address(0), bytes(""), address(0), address(0), 0, payable(address(0)))
        );
        uint256 saltNonce = 1;
        bytes32 salt = keccak256(abi.encodePacked(keccak256(setup), saltNonce));
        bytes32 codeHash =
            keccak256(abi.encodePacked(FACTORY.proxyCreationCode(), uint256(uint160(address(SINGLETON)))));
        account = vm.computeCreate2Address(salt, codeHash, address(FACTORY));
        if (account.code.length == 0) {
            vm.broadcast(vm.envAddress("DEPLOYER"));
            require(
                address(FACTORY.createProxyWithNonce(address(SINGLETON), setup, saltNonce)) == account, "wrong proxy"
            );
        }
        _checkSafe(Safe(payable(account)), owners);
    }

    function bindAdapter(Safe safe, DemoVault vault, address adapter) external onVaultTestnet {
        if (vault.adapter() == adapter && adapter != address(0)) return;
        _execute(safe, address(vault), abi.encodeCall(DemoVault.setAdapter, (adapter)));
    }

    function grantOperator(Safe safe, IAccessControl target, address operator) external onVaultTestnet {
        require(operator != address(0), "missing operator");
        if (target.hasRole(CAP_OPERATOR_ROLE, operator)) return;
        _execute(safe, address(target), abi.encodeCall(IAccessControl.grantRole, (CAP_OPERATOR_ROLE, operator)));
    }

    function enableOffboardModule(Safe safe, OffboardSafeModule instance, address vault, address router)
        external
        onVaultTestnet
    {
        require(block.chainid == 84532 || block.chainid == 1301, "unsupported module chain");
        require(address(instance.safe()) == address(safe) && address(instance.vault()) == vault, "wrong module binding");
        require(instance._CALLBACK_SENDER() == router && instance.role() == CAP_OPERATOR_ROLE, "wrong module policy");
        if (safe.isModuleEnabled(address(instance))) return;
        _execute(safe, address(safe), abi.encodeCall(ModuleManager.enableModule, (address(instance))));
    }

    function revokeOperator(Safe safe, IAccessControl registry, address operator) external {
        require(block.chainid == 11155111, "expected Ethereum Sepolia");
        require(registry.hasRole(CAP_OPERATOR_ROLE, operator), "source role already absent");
        _execute(safe, address(registry), abi.encodeCall(IAccessControl.revokeRole, (CAP_OPERATOR_ROLE, operator)));
    }

    function _owners() private view returns (address[] memory owners) {
        address deployer = vm.envAddress("DEPLOYER");
        address coowner = vm.envAddress("DEMO_COOWNER");
        require(deployer != address(0) && coowner != address(0) && deployer != coowner, "expected two signers");
        owners = new address[](2);
        (owners[0], owners[1]) = deployer < coowner ? (deployer, coowner) : (coowner, deployer);
    }

    function _checkSafe(Safe safe, address[] memory owners) private view {
        require(
            safe.getThreshold() == 2 && safe.getOwners().length == 2 && safe.isOwner(owners[0])
                && safe.isOwner(owners[1]),
            "unexpected Safe owners or threshold"
        );
    }

    function _execute(Safe safe, address to, bytes memory data) private {
        address[] memory owners = _owners();
        _checkSafe(safe, owners);
        bytes32 digest =
            safe.getTransactionHash(to, 0, data, Enum.Operation.Call, 0, 0, 0, address(0), address(0), safe.nonce());
        bytes memory signatures;
        for (uint256 i; i < owners.length; ++i) {
            (uint8 v, bytes32 r, bytes32 s) = vm.sign(owners[i], digest);
            signatures = bytes.concat(signatures, abi.encodePacked(r, s, v));
        }
        vm.broadcast(vm.envAddress("DEPLOYER"));
        require(
            safe.execTransaction(
                to, 0, data, Enum.Operation.Call, 0, 0, 0, address(0), payable(address(0)), signatures
            ),
            "Safe execution failed"
        );
    }
}
