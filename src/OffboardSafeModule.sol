// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {AbstractCallback} from "@reactive/src/base/AbstractCallback.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";
import {ModuleManager, Enum} from "@safe/base/ModuleManager.sol";

/// @notice Lets one Reactive router revoke one role on one existing AccessControl vault through its admin Safe.
contract OffboardSafeModule is AbstractCallback {
    ModuleManager public immutable safe;
    IAccessControl public immutable vault;
    bytes32 public immutable role;
    mapping(bytes32 removalId => bool) public processed;

    error InvalidConfiguration();
    error RevocationFailed();

    event RemovalApplied(bytes32 indexed id, address indexed wallet);

    constructor(IPayable proxy, address router, ModuleManager safe_, IAccessControl vault_, bytes32 role_)
        payable
        AbstractCallback(proxy, router)
    {
        if (
            address(proxy).code.length == 0 || router == address(0) || address(safe_).code.length == 0
                || address(vault_).code.length == 0 || address(safe_) == address(vault_) || role_ == bytes32(0)
        ) revert InvalidConfiguration();
        safe = safe_;
        vault = vault_;
        role = role_;
    }

    function applyRemoval(address reactive, bytes32 id, address operator)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive)
    {
        if (processed[id]) return;
        processed[id] = true;
        bytes memory data = abi.encodeCall(IAccessControl.revokeRole, (role, operator));
        if (!safe.execTransactionFromModule(address(vault), 0, data, Enum.Operation.Call)) revert RevocationFailed();
        if (vault.hasRole(role, operator)) revert RevocationFailed();
        emit RemovalApplied(id, operator);
    }
}
