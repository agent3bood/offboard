// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {AbstractCallback} from "@reactive/src/base/AbstractCallback.sol";
import {AbstractPayer} from "@reactive/src/base/AbstractPayer.sol";
import {DemoVault} from "../src/DemoVault.sol";
import {OffboardAdapter} from "../src/OffboardAdapter.sol";
import {CAP_OPERATOR_ROLE} from "../src/RoleRegistry.sol";

contract VaultAdapterTest is Test {
    bytes32 private constant FIRST_REMOVAL = keccak256("first source event");
    bytes32 private constant SECOND_REMOVAL = keccak256("second source event");
    bytes32 private constant REPORTER_ROLE = keccak256("REPORTER");

    address private safe = makeAddr("local Safe");
    address private proxy = makeAddr("callback proxy");
    address private router = makeAddr("Lasna router");
    address private operator = makeAddr("operator");
    address private replacement = makeAddr("replacement operator");

    DemoVault private vault;
    OffboardAdapter private adapter;

    function setUp() public {
        vault = new DemoVault(safe, true);
        adapter = new OffboardAdapter(proxy, router, vault);
        vm.startPrank(safe);
        vault.setAdapter(address(adapter));
        vault.grantRole(CAP_OPERATOR_ROLE, operator);
        vm.stopPrank();
    }

    function testAuthorityStaysWithTheLocalSafe() public {
        assertFalse(vault.hasRole(bytes32(0), address(adapter)));

        vm.expectRevert(unauthorized(address(adapter), bytes32(0)));
        vm.prank(address(adapter));
        vault.grantRole(CAP_OPERATOR_ROLE, replacement);

        vm.expectRevert(unauthorized(address(adapter), CAP_OPERATOR_ROLE));
        vm.prank(address(adapter));
        vault.setDepositCap(100);

        vm.expectRevert(unauthorized(operator, bytes32(0)));
        vm.prank(operator);
        vault.retireOperator(replacement);
    }

    function testAdapterBindsOnlyOnceAndOnlyToItsOwnVault() public {
        DemoVault other = new DemoVault(safe, true);

        vm.expectRevert(unauthorized(operator, bytes32(0)));
        vm.prank(operator);
        other.setAdapter(address(adapter));

        vm.startPrank(safe);
        vm.expectRevert(abi.encodeWithSelector(DemoVault.InvalidAdapter.selector, address(adapter)));
        other.setAdapter(address(adapter));

        vm.expectRevert(abi.encodeWithSelector(DemoVault.InvalidAdapter.selector, replacement));
        other.setAdapter(replacement);

        vm.expectRevert(DemoVault.AdapterAlreadySet.selector);
        vault.setAdapter(address(adapter));
        vm.stopPrank();

        assertEq(other.adapter(), address(0));
        assertEq(vault.adapter(), address(adapter));
    }

    function testExemptVaultCannotEnrollEvenWithSafeApproval() public {
        DemoVault exempt = new DemoVault(safe, false);
        OffboardAdapter candidate = new OffboardAdapter(proxy, router, exempt);
        vm.expectRevert(DemoVault.EnrollmentDisabled.selector);
        vm.prank(safe);
        exempt.setAdapter(address(candidate));
        assertEq(exempt.adapter(), address(0));
    }

    function testBothTheProxyAndInjectedRouterMustMatch() public {
        vm.expectRevert(abi.encodeWithSelector(AbstractPayer.NotAuthorized.selector, operator, proxy));
        vm.prank(operator);
        adapter.applyRemoval(router, FIRST_REMOVAL, operator);

        vm.expectRevert(abi.encodeWithSelector(AbstractCallback.CallbackNotAuthorized.selector, operator, router));
        vm.prank(proxy);
        adapter.applyRemoval(operator, FIRST_REMOVAL, operator);

        assertFalse(adapter.processed(FIRST_REMOVAL));
        assertTrue(vault.hasRole(CAP_OPERATOR_ROLE, operator));
    }

    function testSafeCanRetireAnOperatorLocallyAndOnlyTheCapRoleIsRetired() public {
        vm.startPrank(safe);
        vault.grantRole(REPORTER_ROLE, operator);
        vault.retireOperator(operator);
        vault.retireOperator(operator);
        vm.expectRevert(abi.encodeWithSelector(DemoVault.RetiredOperator.selector, operator));
        vault.grantRole(CAP_OPERATOR_ROLE, operator);
        vault.revokeRole(REPORTER_ROLE, operator);
        vault.grantRole(REPORTER_ROLE, operator);
        vm.stopPrank();

        assertTrue(vault.retired(operator));
        assertFalse(vault.hasRole(CAP_OPERATOR_ROLE, operator));
        assertTrue(vault.hasRole(REPORTER_ROLE, operator));
    }

    function testRetirementCanBeRetriedAfterBindingTheAdapter() public {
        DemoVault fresh = new DemoVault(safe, true);
        OffboardAdapter candidate = new OffboardAdapter(proxy, router, fresh);
        vm.prank(safe);
        fresh.grantRole(CAP_OPERATOR_ROLE, operator);

        vm.expectRevert(unauthorized(address(candidate), bytes32(0)));
        vm.prank(proxy);
        candidate.applyRemoval(router, FIRST_REMOVAL, operator);
        assertFalse(candidate.processed(FIRST_REMOVAL));
        assertTrue(fresh.hasRole(CAP_OPERATOR_ROLE, operator));

        vm.prank(safe);
        fresh.setAdapter(address(candidate));
        vm.expectEmit(address(candidate));
        emit OffboardAdapter.RemovalApplied(FIRST_REMOVAL, operator);
        vm.prank(proxy);
        candidate.applyRemoval(router, FIRST_REMOVAL, operator);
        assertTrue(candidate.processed(FIRST_REMOVAL));
        assertFalse(fresh.hasRole(CAP_OPERATOR_ROLE, operator));
    }

    function testLateAndDuplicateDeliveriesDoNotTouchReplacementKey() public {
        address secondOperator = makeAddr("second departing operator");
        vm.startPrank(safe);
        vault.grantRole(CAP_OPERATOR_ROLE, secondOperator);
        vault.grantRole(CAP_OPERATOR_ROLE, replacement);
        vm.stopPrank();

        vm.startPrank(proxy);
        adapter.applyRemoval(router, SECOND_REMOVAL, secondOperator);
        adapter.applyRemoval(router, FIRST_REMOVAL, operator);
        vm.recordLogs();
        adapter.applyRemoval(router, FIRST_REMOVAL, operator);
        adapter.applyRemoval(router, SECOND_REMOVAL, secondOperator);
        vm.stopPrank();

        assertEq(vm.getRecordedLogs().length, 0, "duplicate emitted a second receipt");
        assertTrue(adapter.processed(SECOND_REMOVAL));
        assertTrue(adapter.processed(FIRST_REMOVAL));
        assertTrue(vault.retired(secondOperator));
        assertTrue(vault.retired(operator));
        vm.prank(replacement);
        vault.setDepositCap(200);
        assertEq(vault.depositCap(), 200);
    }

    function unauthorized(address account, bytes32 role) private pure returns (bytes memory) {
        return abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, account, role);
    }
}
