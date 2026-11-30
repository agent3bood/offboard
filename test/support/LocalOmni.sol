// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";

/// @dev Simulates destination transport and the one debt outcome exercised by the demo.
contract LocalCallbackProxy {
    bool public blockedByDebt;

    function setBlockedByDebt(bool blocked) external {
        blockedByDebt = blocked;
    }

    function deliver(address requestingRouter, ISystemContract.CallbackConfiguration_V_1_0 calldata config)
        external
        returns (bool)
    {
        if (blockedByDebt) return false;
        bytes calldata payload = config.payload;
        require(abi.decode(payload[4:36], (address)) == address(0), "missing router placeholder");
        bytes memory injected = bytes.concat(payload[:4], abi.encode(requestingRouter), payload[36:]);
        (bool success,) = config.recipient.call{gas: config.gasLimit}(injected);
        return success;
    }
}

/// @dev The Foundry fixture installs this runtime at the Omni system address. Each
/// request is captured exactly as emitted by the application and delivered separately.
contract LocalOmni {
    uint256 private constant ANY_TOPIC = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;

    struct Request {
        address router;
        ISystemContract.CallbackConfiguration_V_1_0 config;
        bool attempted;
    }

    bytes32 private subscription;
    IReactive private subscriber;
    Request[] private requests;
    mapping(uint256 => LocalCallbackProxy) private proxies;

    function setProxy(uint256 chain, LocalCallbackProxy proxy) external {
        proxies[chain] = proxy;
    }

    function subscribe(uint256 chain, address source, uint256 t0, uint256 t1, uint256 t2, uint256 t3) external {
        subscription = keccak256(abi.encode(chain, source, t0, t1, t2, t3));
        subscriber = IReactive(payable(msg.sender));
    }

    function observe(IReactive.LogRecord calldata logRecord) external {
        bytes32 matchKey = keccak256(
            abi.encode(
                logRecord.chainId,
                logRecord.contractAddress,
                logRecord.topic0,
                logRecord.topic1,
                ANY_TOPIC,
                logRecord.topic3
            )
        );
        if (matchKey == subscription) subscriber.react(logRecord);
    }

    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 calldata config) external {
        requests.push(Request(msg.sender, config, false));
    }

    function requestCount() external view returns (uint256) {
        return requests.length;
    }

    function deliver(uint256 index) external returns (bool) {
        Request storage request = requests[index];
        require(!request.attempted, "request already attempted");
        request.attempted = true;
        return proxies[request.config.chainId].deliver(request.router, request.config);
    }
}
