// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {AbstractPayer} from "@reactive/src/base/AbstractPayer.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {ISubscriptionService} from "@reactive/src/interfaces/ISubscriptionService.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";

import {OffboardAdapter} from "../src/OffboardAdapter.sol";
import {OffboardRouter} from "../src/OffboardRouter.sol";

contract RouterTest is Test {
    address private constant SYSTEM = 0x8888888888888888888888888888888888888888;
    uint256 private constant ANY_TOPIC = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;
    uint256 private constant ORIGIN = 11155111;
    uint256 private constant BASE = 84532;
    uint256 private constant UNICHAIN = 1301;
    uint256 private constant START = 123;
    bytes32 private constant ROLE = keccak256("CAP_OPERATOR");
    address private constant REGISTRY = address(0x11);
    address private constant SAFE = address(0x22);
    address private constant ADMIN = address(0x33);
    address private constant WALLET = address(0x44);
    address private constant BASE_ADAPTER = address(0x55);
    address private constant UNI_ADAPTER = address(0x66);

    OffboardRouter private router;

    function setUp() public {
        // The system accepts requests. Each test inspects exact outgoing calldata or injects a rejection.
        vm.etch(SYSTEM, hex"00");
        router = new OffboardRouter(REGISTRY, SAFE, ADMIN);
    }

    function testOnlyAdminCanActivateAndLockTwoRoutes() public {
        vm.expectRevert(OffboardRouter.OnlyRecoveryAdmin.selector);
        router.activate(START, BASE_ADAPTER, UNI_ADAPTER);

        bytes memory subscription = abi.encodeCall(
            ISubscriptionService.subscribe,
            (
                ORIGIN,
                REGISTRY,
                uint256(IAccessControl.RoleRevoked.selector),
                uint256(ROLE),
                ANY_TOPIC,
                uint256(uint160(SAFE))
            )
        );
        vm.expectCall(SYSTEM, subscription, 1);
        _activate();
        assertTrue(router.active());
        assertEq(router.baseAdapter(), BASE_ADAPTER);
        assertEq(router.unichainAdapter(), UNI_ADAPTER);
        assertEq(router.firstSourceBlock(), START);

        vm.prank(ADMIN);
        vm.expectRevert(OffboardRouter.AlreadyActive.selector);
        router.activate(START + 1, UNI_ADAPTER, BASE_ADAPTER);
    }

    function testActivationRejectsAnIncompleteConfiguration() public {
        vm.startPrank(ADMIN);
        vm.expectRevert(OffboardRouter.InvalidStartBlock.selector);
        router.activate(0, BASE_ADAPTER, UNI_ADAPTER);
        vm.expectRevert(OffboardRouter.InvalidAddress.selector);
        router.activate(START, address(0), UNI_ADAPTER);
        vm.expectRevert(OffboardRouter.InvalidAddress.selector);
        router.activate(START, BASE_ADAPTER, address(0));
        vm.stopPrank();
        assertFalse(router.active());
    }

    function testDirectCallsCannotImpersonateReactiveSystem() public {
        _activate();
        vm.expectRevert(abi.encodeWithSelector(AbstractPayer.NotAuthorized.selector, address(this), SYSTEM));
        router.react(_validLog());
    }

    function testIgnoresInactiveHistoricalAndForeignEvents() public {
        _expectNoDispatch();
        IReactive.LogRecord memory record = _validLog();
        _expectIgnored(record);
        _activate();
        record.blockNumber = START - 1;
        _expectIgnored(record);
        record = _validLog();
        record.chainId = BASE;
        _expectIgnored(record);
        record = _validLog();
        record.contractAddress = address(0x77);
        _expectIgnored(record);
    }

    function testIgnoresOtherRolesEventsAndSelfRenounces() public {
        _activate();
        _expectNoDispatch();
        IReactive.LogRecord memory record = _validLog();
        record.topic3 = uint160(WALLET);
        _expectIgnored(record);
        record = _validLog();
        record.topic0 = uint256(IAccessControl.RoleGranted.selector);
        _expectIgnored(record);
        record = _validLog();
        record.topic1 = uint256(keccak256("DIFFERENT_ROLE"));
        _expectIgnored(record);
    }

    function testIgnoresMalformedSourceLogs() public {
        _activate();
        _expectNoDispatch();
        IReactive.LogRecord memory record = _validLog();
        record.opCode = 3;
        _expectIgnored(record);
        record = _validLog();
        record.data = hex"01";
        _expectIgnored(record);
        record = _validLog();
        record.topic2 |= 1 << 160;
        _expectIgnored(record);
        record.topic2 = 0;
        _expectIgnored(record);
    }

    function testDuplicateDeliveryDispatchesEachRouteOnlyOnce() public {
        _activate();
        IReactive.LogRecord memory record = _validLog();
        bytes32 id = _id(record);
        vm.expectCall(SYSTEM, _callback(id, BASE, BASE_ADAPTER), 1);
        vm.expectCall(SYSTEM, _callback(id, UNICHAIN, UNI_ADAPTER), 1);
        _deliver(record);
        _deliver(record);
        assertEq(router.removedWallet(id), WALLET);
    }

    function testDifferentLogIndexInSameTransactionHasItsOwnRemovalId() public {
        _activate();
        IReactive.LogRecord memory record = _validLog();
        _deliver(record);
        bytes32 firstId = _id(record);
        ++record.logIndex;
        record.topic2 = uint160(address(0x77));
        _deliver(record);
        assertEq(router.removedWallet(firstId), WALLET);
        assertEq(router.removedWallet(_id(record)), address(0x77));
    }

    function testLocalRequestRejectionPreservesOtherRouteAndCanRetryOnlyFailedRoute() public {
        _activate();
        IReactive.LogRecord memory record = _validLog();
        bytes32 id = _id(record);
        bytes memory baseRequest = _callback(id, BASE, BASE_ADAPTER);
        bytes memory reason = bytes("request rejected");
        vm.mockCallRevert(SYSTEM, baseRequest, reason);
        vm.expectCall(SYSTEM, baseRequest, 2); // One initial request and one admin retry.
        vm.expectCall(SYSTEM, _callback(id, UNICHAIN, UNI_ADAPTER), 1);
        vm.expectEmit(address(router));
        emit OffboardRouter.RequestFailed(id, BASE, reason);
        _deliver(record);
        assertEq(router.removedWallet(id), WALLET);

        vm.clearMockedCalls();
        vm.expectEmit(address(router));
        emit OffboardRouter.RemovalRequested(id, BASE, BASE_ADAPTER);
        vm.prank(ADMIN);
        router.retry(id, BASE);
    }

    function testRetryRequiresAdminKnownRemovalAndEnrolledRoute() public {
        _activate();
        IReactive.LogRecord memory record = _validLog();
        bytes32 id = _id(record);
        _deliver(record);
        vm.expectRevert(OffboardRouter.OnlyRecoveryAdmin.selector);
        router.retry(id, BASE);
        vm.startPrank(ADMIN);
        vm.expectRevert(abi.encodeWithSelector(OffboardRouter.UnknownRemoval.selector, bytes32(0)));
        router.retry(bytes32(0), BASE);
        vm.expectRevert(abi.encodeWithSelector(OffboardRouter.UnsupportedDestination.selector, ORIGIN));
        router.retry(id, ORIGIN);
        vm.expectCall(SYSTEM, _callback(id, UNICHAIN, UNI_ADAPTER), 1);
        router.retry(id, UNICHAIN);
        vm.stopPrank();
    }

    function _activate() private {
        vm.prank(ADMIN);
        router.activate(START, BASE_ADAPTER, UNI_ADAPTER);
    }

    function _deliver(IReactive.LogRecord memory record) private {
        vm.prank(SYSTEM);
        router.react(record);
    }

    function _expectNoDispatch() private {
        vm.expectCall(SYSTEM, abi.encodePacked(ISystemContract.requestCallbackV_1_0.selector), 0);
    }

    function _expectIgnored(IReactive.LogRecord memory record) private {
        _deliver(record);
        assertEq(router.removedWallet(_id(record)), address(0));
    }

    function _validLog() private pure returns (IReactive.LogRecord memory record) {
        record.chainId = ORIGIN;
        record.contractAddress = REGISTRY;
        record.opCode = 4;
        record.topic0 = uint256(IAccessControl.RoleRevoked.selector);
        record.topic1 = uint256(ROLE);
        record.topic2 = uint160(WALLET);
        record.topic3 = uint160(SAFE);
        record.blockNumber = START;
        record.txHash = uint256(keccak256("source tx"));
        record.logIndex = 1;
    }

    function _id(IReactive.LogRecord memory record) private pure returns (bytes32) {
        return keccak256(abi.encode(record.chainId, record.contractAddress, record.txHash, record.logIndex));
    }

    function _callback(bytes32 id, uint256 chain, address adapter) private view returns (bytes memory) {
        bytes memory payload = abi.encodeCall(OffboardAdapter.applyRemoval, (address(0), id, WALLET));
        return abi.encodeCall(
            ISystemContract.requestCallbackV_1_0,
            (ISystemContract.CallbackConfiguration_V_1_0(chain, adapter, router.CALLBACK_GAS_LIMIT(), payload))
        );
    }
}
