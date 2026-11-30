// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {AbstractCallback} from "@reactive/src/base/AbstractCallback.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";
import {DemoVault} from "./DemoVault.sol";

/// @notice Applies removals from one Lasna router to one destination vault.
contract OffboardAdapter is AbstractCallback {
    error InvalidAddress(address account);

    event RemovalApplied(bytes32 indexed id, address indexed wallet);

    DemoVault public immutable vault;
    mapping(bytes32 removalId => bool) public processed;

    constructor(address callbackProxy, address router, DemoVault vault_)
        payable
        AbstractCallback(IPayable(payable(callbackProxy)), router)
    {
        if (callbackProxy == address(0)) revert InvalidAddress(callbackProxy);
        if (router == address(0)) revert InvalidAddress(router);
        if (address(vault_).code.length == 0) revert InvalidAddress(address(vault_));
        vault = vault_;
    }

    /// @param reactive The authorized router address inserted by the destination callback proxy.
    function applyRemoval(address reactive, bytes32 removalId, address operator)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive)
    {
        if (processed[removalId]) return;

        vault.retireOperator(operator);
        processed[removalId] = true;
        emit RemovalApplied(removalId, operator);
    }
}
