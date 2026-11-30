# How Offboard revokes an operator across chains

*Engineering notes for the [Offboard contract demo](README.md). The local tests exercise the contracts through a real Safe and simulate cross-chain delivery.*

A Safe removes an operator on Ethereum Sepolia. Base Sepolia applies the removal, but the callback on Unichain Sepolia fails. **At that moment, the old key can still raise the Unichain vault’s deposit cap.** Each adapter records its own outcome. Recovery takes one retry on Unichain and zero additional transactions on Base.

## One decision, two independent transactions

```mermaid
flowchart TD
    S["Team Safe · Ethereum Sepolia"] -->|"revokeRole(CAP_OPERATOR, wallet)"| O["Source role registry"]
    O -->|"RoleRevoked event"| R["Offboard router · Reactive Lasna"]
    R -->|"Callback via Base proxy"| B["Base Sepolia adapter"]
    R -->|"Callback via Unichain proxy"| U["Unichain Sepolia adapter"]
    B -->|"retireOperator(wallet)"| BV["Base vault"]
    U -->|"retireOperator(wallet)"| UV["Unichain vault"]
```

The third vault is the control. It keeps its own operator list on Ethereum Sepolia, has no enrolled adapter, and should continue accepting the same wallet. All four networks in the diagram are supported testnets. [Reactive network list](https://dev.reactive.network/origins-and-destinations#testnet-chains)

### 1. Enroll the vaults

The source is a Safe-administered OpenZeppelin `AccessControl` registry. Each vault checks its own `CAP_OPERATOR` role on `setDepositCap`. The local Safe grants that role. Either the local Safe or its designated adapter may call `retireOperator(wallet)`. The adapter fixes the vault address at deployment. The vault fixes the role that function can remove. This narrow entry point is the required vault integration. Giving the adapter a standard OpenZeppelin role-admin permission would also let it grant access. [OpenZeppelin role administration](https://docs.openzeppelin.com/contracts/5.x/access-control)

Deploy the Lasna router first so each adapter can pin its address. Configure the two destinations, fund the router with testnet REACT and each adapter with local testnet ETH, then lock the routes and activate the subscription. Record the first eligible source block. Grant the demo operator access after activation. For a vault with existing members, reconcile its operator list against a finalized source snapshot taken after activation, with event processing already running. [Deployment order](https://dev.reactive.network/callback-contracts) · [Reactive fees and reserves](https://dev.reactive.network/economy)

### 2. Turn the source event into a removal

The Safe calls `revokeRole` on the source registry. Only the Reactive system contract can invoke the router’s `react()`. The router checks the source chain, registry address, activation block, event signature and role. In OpenZeppelin’s `RoleRevoked(role, account, sender)`, **sender** must match the configured Safe and **account** is the wallet to retire. An operator who voluntarily gives up a local role therefore cannot trigger a team-wide decision. [OpenZeppelin event reference](https://docs.openzeppelin.com/contracts/5.x/api/access) · [Reactive event subscriptions](https://dev.reactive.network/reactive-contracts#subscriptions)

The router stores the wallet and a removal ID derived from the source chain ID, registry address, transaction hash and log index. For each fixed destination it requests a callback carrying that ID and wallet. The first callback argument is reserved for the router address that Reactive inserts. Each adapter checks **both** its chain’s callback proxy and the inserted router address before touching the vault. [Callback request format](https://dev.reactive.network/reactive-contracts#requesting-callbacks) · [Callback authentication](https://dev.reactive.network/callback-contracts#authorizing-callbacks)

### 3. Enforce once and prove it

The vault marks that wallet retired for `CAP_OPERATOR` and removes its role in the same transaction. All grant paths for that role check the retirement flag. The adapter records the removal ID and emits `RemovalApplied(id, wallet)` only after the vault succeeds. A revert rolls back the adapter record too. Repeated source logs reuse the same ID, and repeated callbacks for an applied ID leave the vault as it is.

**Key rotation uses a fresh address.** A delayed removal for the old key can only affect that key. The testnet vaults treat retirement as permanent for that address and role. If a source-chain reorganization later drops the original event, the Safe must review the removal and can grant a replacement key locally. Supporting same-address rehiring would require versioned grants.

## How to read the outcome on each destination

Once the Safe executes the source transaction, delivery depends on Reactive and the funded destination contracts. The application needs no hosted worker, database or signing key. The deployment guide shows how to read the following evidence through RPC and Reactscan.

| Evidence for one destination | Status | Recovery |
|---|---|---|
| Lasna requested a callback and no destination result is available | **Pending** | Trace the request. A missing result alone does not establish failure. |
| The router emitted `RequestFailed` on Lasna | **Request failed** | Inspect the recorded reason, resolve it and retry that destination. The router still tries the other route. |
| The proxy reports debt or the destination call reverts | **Blocked** | Clear the debt or resolve the call failure. The configured Lasna recovery admin can reissue the stored removal ID to that destination only. The retry uses the original wallet, vault and role. |
| The adapter emitted the matching `RemovalApplied` event and `hasRole(CAP_OPERATOR, wallet)` is false at that block | **Applied** | Link the receipt and block. An already-applied destination can absorb a late duplicate. |

Reactive exposes destination hashes and errors through `getCallbacks` on the Lasna transaction. A proxy transaction can be included even when the vault call fails. If the router missed the source event entirely, there is no stored removal to retry. The same situation arises if the operator already renounced the source role. A later Safe revocation of an absent member emits no event. In either case the team can use its existing destination admin authority to retire the wallet directly and record that separate receipt. [Tracing callback outcomes](https://dev.reactive.network/reactscan#callback-lifecycle) · [OpenZeppelin role revocation](https://docs.openzeppelin.com/contracts/5.x/api/access#AccessControl-revokeRole-bytes32-address-)

## Acceptance test

1. Have the same operator set a deposit cap of 100 on all three vaults. Save the three successful receipts.
2. Remove the operator through the source Safe. Capture the source log, Lasna reaction and each destination callback.
3. From the same wallet, submit `setDepositCap(200)` to all three. Base and Unichain must reject it for the missing role and keep the cap at 100. The exempt vault must accept it and report 200.
4. With a fresh operator, repeat while one adapter has outstanding fee debt. Verify the other vault enforces removal, clear the debt, retry only the blocked destination, and verify that vault now rejects the operator.
5. In contract tests, grant a replacement key and redeliver the old key’s removal twice. The replacement must still be able to change the cap. Also verify that a direct call to the adapter, a callback from a different router, and a revocation from a different source registry each leave the role intact.

Publish the contract addresses, transaction hashes, destination state reads and observed time to enforcement **for each enrolled vault**. Those records let a judge verify both the removal and the deliberate exception.
