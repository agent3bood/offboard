// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Script} from "forge-std/Script.sol";
import {RoleRegistry} from "../src/RoleRegistry.sol";
import {DemoVault} from "../src/DemoVault.sol";
import {OffboardRouter} from "../src/OffboardRouter.sol";
import {OffboardAdapter} from "../src/OffboardAdapter.sol";

interface ISafeThreshold {
    function getThreshold() external view returns (uint256);
}

/// @notice Each entry point creates one contract. Forge simulates unless --broadcast is supplied.
contract Deploy is Script {
    uint256 internal constant SEPOLIA = 11155111;
    uint256 internal constant LASNA = 5318007;
    uint256 internal constant BASE_SEPOLIA = 84532;
    uint256 internal constant UNICHAIN_SEPOLIA = 1301;

    address internal constant LASNA_SYSTEM = 0x8888888888888888888888888888888888888888;
    address internal constant BASE_PROXY = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;
    address internal constant UNICHAIN_PROXY = 0x775c9B990ADe401060B78D0e98684eEf8d2466C1;

    function deployRegistry(address sourceSafe) external returns (RoleRegistry registry) {
        _checkChain(SEPOLIA);
        _checkSafe(sourceSafe);
        vm.broadcast();
        registry = new RoleRegistry(sourceSafe);
    }

    function deployVault(uint256 chainId, address localSafe) external returns (DemoVault vault) {
        _checkChain(chainId);
        require(chainId == SEPOLIA || chainId == BASE_SEPOLIA || chainId == UNICHAIN_SEPOLIA, "unsupported vault chain");
        _checkSafe(localSafe);
        bool enrollable = chainId != SEPOLIA;
        vm.broadcast();
        vault = new DemoVault(localSafe, enrollable);
    }

    function deployRouter(address registry, address sourceSafe, address recoveryAdmin, uint256 fundingWei)
        external
        returns (OffboardRouter router)
    {
        _checkChain(LASNA);
        require(LASNA_SYSTEM.code.length > 0, "Lasna system missing");
        // The registry and source Safe live on Ethereum Sepolia.
        require(registry != address(0) && sourceSafe != address(0) && recoveryAdmin != address(0), "zero address");
        vm.broadcast();
        router = new OffboardRouter{value: fundingWei}(registry, sourceSafe, recoveryAdmin);
    }

    function deployAdapter(uint256 chainId, DemoVault vault, address lasnaRouter, uint256 fundingWei)
        external
        returns (OffboardAdapter adapter)
    {
        _checkChain(chainId);
        require(chainId == BASE_SEPOLIA || chainId == UNICHAIN_SEPOLIA, "unsupported destination");
        address proxy = chainId == BASE_SEPOLIA ? BASE_PROXY : UNICHAIN_PROXY;
        require(proxy.code.length > 0, "callback proxy missing");
        require(address(vault).code.length > 0 && lasnaRouter != address(0), "missing vault or router");
        require(vault.enrollable() && vault.adapter() == address(0), "vault cannot enroll");
        vm.broadcast();
        adapter = new OffboardAdapter{value: fundingWei}(proxy, lasnaRouter, vault);
    }

    function _checkChain(uint256 expected) internal view {
        require(block.chainid == expected, "wrong RPC chain");
    }

    function _checkSafe(address account) internal view {
        require(
            account.code.length > 0 && ISafeThreshold(account).getThreshold() > 0, "initialized local Safe required"
        );
    }
}
