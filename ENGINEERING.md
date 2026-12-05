# How Offboard removes one role across chains

The team manages its operator list from a Safe on Ethereum. A vault on another chain has its own permissions. Offboard connects the two with a Reactive subscription and a module that the destination Safe’s owners enable. In the December 5 testnet run, both remote Safes revoked the cap-setting role on vaults deployed the day before. [Public receipts and addresses](docs/SAFE_MODULE.md)

## One event, two independent executions

```mermaid
sequenceDiagram
    participant Team as Team signers
    participant Main as Ethereum Safe
    participant Reg as Source registry
    participant R as Offboard on Lasna
    participant P as Local callback proxy
    participant M as Offboard Safe module
    participant S as Local admin Safe
    participant V as Existing vault
    Team->>Main: Approve one removal
    Main->>Reg: revokeRole(CAP_OPERATOR, operator)
    Reg-->>R: RoleRevoked event
    Note over R,V: Base and Unichain each execute this path independently
    R-->>P: Request callback for this chain
    P->>M: applyRemoval(router, id, operator)
    M->>S: execTransactionFromModule
    S->>V: revokeRole(CAP_OPERATOR, operator)
    M->>V: Check that the role is absent
    M-->>M: Emit RemovalApplied
```

The Ethereum pilot has its own operator list and no route in the router. Its successful cap change tests what happens to a vault outside the policy.

### What the owners authorize during setup

The local Safe must already administer the role on an OpenZeppelin AccessControl-compatible vault. Owners enable an Offboard module in that Safe. Its constructor fixes the local callback proxy, authorized router, Safe, vault and role. The module can make a zero-value `CALL` through the Safe to revoke that single role from the operator named in the callback. The callback cannot choose a target contract, function, role or value. [Module contract](src/OffboardSafeModule.sol) · [Safe modules](https://docs.safe.global/advanced/smart-account-modules)

Deploy the router, deploy and enable a module on each destination, then activate its two routes and subscription on Lasna. Activation locks the destination addresses and first eligible Ethereum block. Fund the router with testnet REACT and the modules with local testnet ETH for delivery. In this demo, role grants follow activation. For an existing operator list, reconcile permissions against a finalized source snapshot after activation so earlier removals are accounted for. [Deployment guide](docs/DEPLOYMENT.md)

### What the router accepts

Only the Reactive system can deliver a source log to `react()`. The router checks the source chain, registry, block boundary, event shape, role and sender. The registry’s `RoleRevoked(role, account, sender)` must name the configured Safe as sender. A contractor renouncing their own role does not trigger the policy. [Router contract](src/OffboardRouter.sol)

The router identifies the removal by hashing the source chain ID, registry, transaction hash and log index. It records the operator and independently requests callbacks on the two enrolled chains. Each module checks the official local callback proxy and the router address inserted by that proxy. [Reactive callback authorization](https://dev.reactive.network/callback-contracts#authorizing-callbacks)

### What a destination receipt proves

In the public run each callback produced three records in one transaction. The vault emitted `RoleRevoked` naming its admin Safe as sender, the Safe emitted `ExecutionFromModuleSuccess` naming the enabled module, and the module emitted `RemovalApplied` with the source removal ID. The verifier also reads role membership at the callback block. A successful outer proxy transaction alone is insufficient. [Replay verifier](script/verify_demo.py) · [Archived receipts](evidence/safe-module-receipts.json)

A failed Safe call or a failed role check reverts the module’s processing record, so the removal can be retried. A successfully applied ID is ignored on redelivery. An admin can explicitly grant the role again under the vault’s normal rules. An already-applied duplicate leaves that new grant intact. A first delivery that arrives late still applies to the named address, so check outstanding callbacks before reusing a key. [Module tests](test/OffboardSafeModule.t.sol)

## Delivery and recovery

| What the team sees | What to do |
|---|---|
| Lasna recorded the removal but a destination has no matching result | Trace the destination. Until that vault enforces the removal, its existing permission can still be used. |
| Lasna emitted `RequestFailed`, or the callback reverted | Fix the cause, such as fee debt, a disabled module or missing Safe admin authority. The recovery admin calls `retry(id, destinationChainId)` for the affected chain. The router reuses the stored operator and fixed route. |
| The module emitted `RemovalApplied` and the role is absent at that block | This chain applied the removal. Record the local receipt and check the other chain separately. |
| There is no stored removal on Lasna | The router requires a recorded ID to retry. The destination Safe can directly call the vault’s `revokeRole` and record the local receipt. |

The application needs no team-operated worker, database or signing key for delivery. Operators can trace it through RPCs. When the validator index supplies no callback record, the verifier matches the Lasna system request to the official destination proxy’s transaction input and checks the destination events and state. [Reactive callback lifecycle](https://dev.reactive.network/reactscan#callback-lifecycle)

## What the two demos cover

The December 5 **Safe-module run** reused existing demo vaults and their admin Safes. One source removal caused both destination Safes to act. The same key then failed to raise the cap on Base and Unichain and succeeded on the exempt pilot. A local Foundry test also uses a stock AccessControl target with no Offboard-specific methods. [Safe-module evidence](docs/SAFE_MODULE.md) · [Foundry test](test/OffboardSafeModule.t.sol)

The December 4 **direct-adapter run** exercised the demo vault’s custom `retireOperator` function, which permanently bars that key from the cap role. Its debt-and-retry scenario runs in local tests. The December 5 module calls standard `revokeRole` and follows the vault’s normal regrant rules. [Earlier testnet run](docs/TESTNET.md#december-4-direct-adapter) · [Local recovery test](test/OffboardDemo.t.sol)
