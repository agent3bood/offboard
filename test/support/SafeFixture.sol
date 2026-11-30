// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {Safe} from "@safe/Safe.sol";
import {Enum} from "@safe/common/Enum.sol";
import {SafeProxy} from "@safe/proxies/SafeProxy.sol";

/// @dev Real Safe contracts with two ephemeral Foundry signers. Only used locally.
abstract contract SafeFixture is Test {
    Safe internal teamSafe;
    uint256 private firstKey;
    uint256 private secondKey;

    function deployTeamSafe() internal {
        (address alice, uint256 aliceKey) = makeAddrAndKey("local alice");
        (address bob, uint256 bobKey) = makeAddrAndKey("local bob");
        // Safe verifies packed EIP-712 signatures in ascending owner-address order.
        (firstKey, secondKey) = alice < bob ? (aliceKey, bobKey) : (bobKey, aliceKey);
        address[] memory owners = new address[](2);
        owners[0] = alice;
        owners[1] = bob;
        teamSafe = Safe(payable(address(new SafeProxy(address(new Safe())))));
        teamSafe.setup(owners, 2, address(0), "", address(0), address(0), 0, payable(address(0)));
        vm.label(address(teamSafe), "Team Safe (2 of 2)");
    }

    function executeFromSafe(address target, bytes memory data) internal returns (bytes32 digest) {
        digest = teamSafe.getTransactionHash(
            target, 0, data, Enum.Operation.Call, 0, 0, 0, address(0), address(0), teamSafe.nonce()
        );
        bytes memory signatures = bytes.concat(signature(firstKey, digest), signature(secondKey, digest));
        bool success = teamSafe.execTransaction(
            target, 0, data, Enum.Operation.Call, 0, 0, 0, address(0), payable(address(0)), signatures
        );
        assertTrue(success, "Safe transaction failed");
    }

    function signature(uint256 key, bytes32 digest) private view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }
}
