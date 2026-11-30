// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {RoleRegistry} from "./RoleRegistry.sol";

interface IVaultBinding {
    function vault() external view returns (address);
}

/// @notice A testnet vault whose deposit cap demonstrates an operator's effective permission.
contract DemoVault is RoleRegistry {
    error EnrollmentDisabled();
    error AdapterAlreadySet();
    error InvalidAdapter(address adapter);
    error RetiredOperator(address operator);

    event AdapterSet(address indexed adapter);
    event OperatorRetired(address indexed operator);
    event DepositCapChanged(address indexed operator, uint256 cap);

    bool public immutable enrollable;
    address public adapter;
    uint256 public depositCap;
    mapping(address operator => bool) public retired;

    constructor(address safe, bool enrollable_) RoleRegistry(safe) {
        enrollable = enrollable_;
    }

    /// @notice Bind a single, deployed adapter that points back to this vault.
    function setAdapter(address newAdapter) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (!enrollable) revert EnrollmentDisabled();
        if (adapter != address(0)) revert AdapterAlreadySet();
        if (newAdapter.code.length == 0 || IVaultBinding(newAdapter).vault() != address(this)) {
            revert InvalidAdapter(newAdapter);
        }
        adapter = newAdapter;
        emit AdapterSet(newAdapter);
    }

    function setDepositCap(uint256 cap) external onlyRole(CAP_OPERATOR) {
        depositCap = cap;
        emit DepositCapChanged(msg.sender, cap);
    }

    /// @notice Permanently retire this wallet's cap permission, including any future grant.
    function retireOperator(address operator) external {
        if (adapter == address(0) || msg.sender != adapter) _checkRole(DEFAULT_ADMIN_ROLE);
        if (operator == address(0)) revert ZeroAddress();
        if (retired[operator]) return;

        retired[operator] = true;
        _revokeRole(CAP_OPERATOR, operator);
        emit OperatorRetired(operator);
    }

    function _grantRole(bytes32 role, address account) internal override returns (bool) {
        if (role == CAP_OPERATOR && retired[account]) revert RetiredOperator(account);
        return super._grantRole(role, account);
    }
}
