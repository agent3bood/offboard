// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {AccessControl, IAccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ModuleManager} from "@safe/base/ModuleManager.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";
import {OffboardSafeModule} from "../src/OffboardSafeModule.sol";
import {SafeFixture} from "./support/SafeFixture.sol";

// A standard AccessControl target with no Offboard interfaces or hooks.
contract ExistingTarget is AccessControl {
    constructor(address admin) {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
    }
}

contract OffboardSafeModuleTest is SafeFixture {
    bytes32 private constant ROLE = keccak256("CAP_OPERATOR");
    bytes32 private constant OTHER = keccak256("OTHER");
    bytes32 private constant ID = keccak256("source removal");
    address private constant ROUTER = address(0x1234);
    address private constant OPERATOR = address(0x5678);
    ExistingTarget private vault;
    OffboardSafeModule private instance;

    function setUp() public {
        deployTeamSafe();
        vault = new ExistingTarget(address(teamSafe));
        instance = new OffboardSafeModule(IPayable(payable(address(this))), ROUTER, teamSafe, vault, ROLE);
        grant(ROLE);
        grant(OTHER);
    }

    function grant(bytes32 role) private {
        executeFromSafe(address(vault), abi.encodeCall(IAccessControl.grantRole, (role, OPERATOR)));
    }

    function enable() private {
        executeFromSafe(address(teamSafe), abi.encodeCall(ModuleManager.enableModule, (address(instance))));
    }

    function testOnlyTheFixedRoleIsRemovedAndDuplicateDoesNotUndoRegrant() public {
        enable();
        instance.applyRemoval(ROUTER, ID, OPERATOR);
        assertFalse(vault.hasRole(ROLE, OPERATOR));
        assertTrue(vault.hasRole(OTHER, OPERATOR));
        grant(ROLE);
        instance.applyRemoval(ROUTER, ID, OPERATOR);
        assertTrue(vault.hasRole(ROLE, OPERATOR));
    }

    function testRequiresOfficialProxyAndExpectedRouter() public {
        enable();
        vm.expectRevert();
        vm.prank(ROUTER);
        instance.applyRemoval(ROUTER, ID, OPERATOR);
        vm.expectRevert();
        instance.applyRemoval(address(this), ID, OPERATOR);
        assertTrue(vault.hasRole(ROLE, OPERATOR));
        assertFalse(instance.processed(ID));
    }

    function testDisabledModuleCanRetryTheSameRemovalAfterEnrollment() public {
        vm.expectRevert();
        instance.applyRemoval(ROUTER, ID, OPERATOR);
        assertFalse(instance.processed(ID));
        enable();
        instance.applyRemoval(ROUTER, ID, OPERATOR);
        assertTrue(instance.processed(ID));
    }

    function testInnerRevertRollsBackTheReceipt() public {
        enable();
        executeFromSafe(address(vault), abi.encodeCall(IAccessControl.renounceRole, (bytes32(0), address(teamSafe))));
        vm.expectRevert(OffboardSafeModule.RevocationFailed.selector);
        instance.applyRemoval(ROUTER, ID, OPERATOR);
        assertFalse(instance.processed(ID));
        assertTrue(vault.hasRole(ROLE, OPERATOR));
    }
}
