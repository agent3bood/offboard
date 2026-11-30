// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Vm} from "forge-std/Vm.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {DemoVault} from "../src/DemoVault.sol";
import {OffboardAdapter} from "../src/OffboardAdapter.sol";
import {OffboardRouter} from "../src/OffboardRouter.sol";
import {RoleRegistry, CAP_OPERATOR_ROLE} from "../src/RoleRegistry.sol";
import {LocalOmni, LocalCallbackProxy} from "./support/LocalOmni.sol";
import {SafeFixture} from "./support/SafeFixture.sol";

contract OffboardDemoTest is SafeFixture {
    LocalOmni private constant NETWORK = LocalOmni(0x8888888888888888888888888888888888888888);
    uint256 private constant START_BLOCK = 1000;
    address private operator;
    RoleRegistry private registry;
    OffboardRouter private router;
    DemoVault private base;
    DemoVault private unichain;
    DemoVault private pilot;
    LocalCallbackProxy private unichainProxy;
    OffboardAdapter private baseAdapter;
    OffboardAdapter private unichainAdapter;

    function setUp() public {
        vm.chainId(11155111);
        vm.roll(START_BLOCK);
        deployTeamSafe();
        operator = makeAddr("cap operator");
        registry = new RoleRegistry(address(teamSafe));
        pilot = new DemoVault(address(teamSafe), false);
        vm.etch(address(NETWORK), address(new LocalOmni()).code);
        router = new OffboardRouter(address(registry), address(teamSafe), address(this));
        LocalCallbackProxy baseProxy = new LocalCallbackProxy();
        unichainProxy = new LocalCallbackProxy();
        NETWORK.setProxy(router.BASE_CHAIN_ID(), baseProxy);
        NETWORK.setProxy(router.UNICHAIN_CHAIN_ID(), unichainProxy);
        (base, baseAdapter) = enroll("Base vault", baseProxy);
        (unichain, unichainAdapter) = enroll("Unichain vault", unichainProxy);
        router.activate(START_BLOCK, address(baseAdapter), address(unichainAdapter));

        grantOperator(registry);
        grantOperator(base);
        grantOperator(unichain);
        grantOperator(pilot);
        vm.startPrank(operator);
        base.setDepositCap(100);
        unichain.setDepositCap(100);
        pilot.setDepositCap(100);
        vm.stopPrank();
    }

    function testDemo_OneSafeRevocationThreeVaults() public {
        emit log("Before: operator sets Base, Unichain and exempt pilot to 100");
        IReactive.LogRecord memory change = revokeThroughSafe();
        NETWORK.observe(change);
        assertEq(NETWORK.requestCount(), 2);
        bytes32 id = removalId(change);
        assertEq(router.removedWallet(id), operator);
        vm.expectEmit(true, true, false, false, address(baseAdapter));
        emit OffboardAdapter.RemovalApplied(id, operator);
        assertTrue(NETWORK.deliver(0));
        vm.expectEmit(true, true, false, false, address(unichainAdapter));
        emit OffboardAdapter.RemovalApplied(id, operator);
        assertTrue(NETWORK.deliver(1));

        assertCapChangeDenied(base);
        assertCapChangeDenied(unichain);
        vm.prank(operator);
        pilot.setDepositCap(200);
        assertEq(base.depositCap(), 100);
        assertEq(unichain.depositCap(), 100);
        assertEq(pilot.depositCap(), 200);
        assertTrue(pilot.hasRole(CAP_OPERATOR_ROLE, operator));
        emit log("After: same wallet tries 200. Base rejected (100), Unichain rejected (100), exempt pilot accepted (200)");
    }

    function testDemo_BlockedUnichainRecoversIndependently() public {
        unichainProxy.setBlockedByDebt(true);
        IReactive.LogRecord memory change = revokeThroughSafe();
        bytes32 id = removalId(change);
        NETWORK.observe(change);
        assertTrue(NETWORK.deliver(0));
        assertFalse(NETWORK.deliver(1));
        assertTrue(baseAdapter.processed(id));
        assertFalse(unichainAdapter.processed(id));
        assertCapChangeDenied(base);
        vm.prank(operator);
        unichain.setDepositCap(150);
        emit log("Partial delivery: Base rejected, Unichain operator still changed its cap to 150");

        unichainProxy.setBlockedByDebt(false);
        router.retry(id, router.UNICHAIN_CHAIN_ID());
        assertEq(NETWORK.requestCount(), 3, "retry must request exactly one additional callback");
        assertTrue(NETWORK.deliver(2));
        assertTrue(unichainAdapter.processed(id));
        assertCapChangeDenied(unichain);
        assertEq(unichain.depositCap(), 150);
        assertEq(base.depositCap(), 100);
        emit log("Recovery: one Unichain retry retired the key; Base received no second callback");
    }

    function enroll(string memory label, LocalCallbackProxy proxy)
        private
        returns (DemoVault vault, OffboardAdapter adapter)
    {
        vault = new DemoVault(address(teamSafe), true);
        vm.label(address(vault), label);
        adapter = new OffboardAdapter(address(proxy), address(router), vault);
        executeFromSafe(address(vault), abi.encodeCall(DemoVault.setAdapter, (address(adapter))));
    }

    function grantOperator(RoleRegistry target) private {
        executeFromSafe(address(target), abi.encodeCall(IAccessControl.grantRole, (CAP_OPERATOR_ROLE, operator)));
    }

    function revokeThroughSafe() private returns (IReactive.LogRecord memory change) {
        vm.recordLogs();
        bytes32 safeTxHash = executeFromSafe(
            address(registry), abi.encodeCall(IAccessControl.revokeRole, (CAP_OPERATOR_ROLE, operator))
        );
        Vm.Log[] memory entries = vm.getRecordedLogs();
        for (uint256 i; i < entries.length; ++i) {
            Vm.Log memory entry = entries[i];
            if (entry.emitter != address(registry) || entry.topics[0] != IAccessControl.RoleRevoked.selector) continue;
            // Foundry executes inside one test transaction. Use the actual Safe digest as
            // its stand-in origin transaction hash; all event fields come from the registry.
            return IReactive.LogRecord({
                chainId: block.chainid,
                contractAddress: entry.emitter,
                topic0: uint256(entry.topics[0]),
                topic1: uint256(entry.topics[1]),
                topic2: uint256(entry.topics[2]),
                topic3: uint256(entry.topics[3]),
                data: entry.data,
                blockNumber: block.number,
                opCode: entry.topics.length,
                blockHash: 0,
                txHash: uint256(safeTxHash),
                logIndex: i
            });
        }
        revert("Safe emitted no registry revocation");
    }

    function removalId(IReactive.LogRecord memory change) private pure returns (bytes32) {
        return keccak256(abi.encode(change.chainId, change.contractAddress, change.txHash, change.logIndex));
    }

    function assertCapChangeDenied(DemoVault vault) private {
        assertFalse(vault.hasRole(CAP_OPERATOR_ROLE, operator));
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, operator, CAP_OPERATOR_ROLE
            )
        );
        vm.prank(operator);
        vault.setDepositCap(200);
    }
}
