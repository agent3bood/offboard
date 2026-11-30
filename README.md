# Offboard

**You revoked a contractor’s access on Ethereum. Their key can still raise your vault’s deposit cap on Base.**

*Reactive Omni Buildathon · Set It and Forget It*

Choose once which vaults follow your team’s role removals. When a contractor leaves, revoke their role through your usual Safe multisig and close the tab. Reactive enforces that decision on each enrolled vault.

Aave’s Guardian retired its temporary `POOL_ADMIN` role on Linea and Sonic. Each chain’s Safe had to act separately. Celo kept the role because it had just undergone a network migration. [Aave’s decision](https://governance.aave.com/t/technical-maintenance-proposals/15274/75) · [Execution report](https://governance.aave.com/t/technical-maintenance-proposals/15274?page=4#post_76)

## Run the demo

From a fresh checkout with Foundry installed, run:

```sh
git submodule update --init --depth 1
forge test --match-contract OffboardDemoTest -vv
```

Two signers execute one revocation through a Safe v1.4.1. The router receives the registry’s actual OpenZeppelin `RoleRevoked` event and requests two callbacks. The test runs the application contracts in Foundry and simulates Reactive transport between the chains. The same operator then tries to raise all three caps.

| Vault represented in the demo | Before revocation | Attempt after callbacks | Final cap |
|---|---|---|---:|
| Base Sepolia · enrolled | Set to 100 | Reverted for missing role | 100 |
| Unichain Sepolia · enrolled | Set to 100 | Reverted for missing role | 100 |
| Ethereum Sepolia · exempt pilot | Set to 100 | Set to 200 | 200 |

The second scenario blocks delivery on Unichain. Base already rejects the old key while Unichain still allows it to set the cap to 150. Clearing the simulated debt and retrying just Unichain retires the key there. No application server or keeper participates in either flow. Run `forge test` for the full suite.

## Public testnet proof

The contracts and deployment scripts are ready for a testnet run. Public deployment addresses, the source, Lasna and destination transaction receipts, and a demo video under three minutes are still pending. [Deployment and evidence guide](docs/DEPLOYMENT.md) · [Engineering design](ENGINEERING.md) · [Buildathon rules](https://blog.reactive.network/reactive-omni-buildathon-thirty-days-to-find-out-what-one-second-buys/)

Offboard’s original code and documentation use the [MIT license](LICENSE). Dependencies retain their upstream licenses.
