// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

bytes32 constant CAP_OPERATOR_ROLE = keccak256("CAP_OPERATOR");

/// @notice The source Safe grants and revokes operators through standard AccessControl calls.
contract RoleRegistry is AccessControl {
    error ZeroAddress();

    bytes32 public constant CAP_OPERATOR = CAP_OPERATOR_ROLE;

    constructor(address safe) {
        if (safe == address(0)) revert ZeroAddress();
        _grantRole(DEFAULT_ADMIN_ROLE, safe);
    }
}
