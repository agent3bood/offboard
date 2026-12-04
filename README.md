# Offboard

**You revoked a contractor’s access on Ethereum. Their key can still raise your vault’s deposit cap on Base.**

*Reactive Omni Buildathon · Set It and Forget It*

Choose once which vaults follow your team’s role removals. When a contractor leaves, revoke their role through your usual Safe multisig and close the tab. Reactive enforces that decision on each enrolled vault.

Aave’s Guardian retired its temporary `POOL_ADMIN` role on Linea and Sonic. Each chain’s Safe had to act separately. Celo kept the role because it had just undergone a network migration. [Aave’s decision](https://governance.aave.com/t/technical-maintenance-proposals/15274/75) · [Execution report](https://governance.aave.com/t/technical-maintenance-proposals/15274?page=4#post_76)

## Run the terminal demo

With funded testnet keystores, this command deploys the contracts, signs one revocation through a 2-of-2 Safe, waits for Reactive's callbacks and verifies the old operator's three attempts:

```sh
python3 script/prepare_demo.py --broadcast
```

It saves the addresses and transaction hashes to `broadcast/offboard-setup/run.json`. The read-only command below replays a completed run from its public receipts. It needs no wallet. [Keystore setup, funding and commands](docs/DEPLOYMENT.md#terminal-demo-from-a-fresh-deployment)

```sh
python3 script/verify_demo.py broadcast/offboard-setup/run.json
```

## Local rehearsal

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

The full terminal demo passed a four-node Anvil rehearsal with simulated Reactive delivery. Public testnet receipts and the submission video are pending. [Deployment and evidence guide](docs/DEPLOYMENT.md) · [Engineering design](ENGINEERING.md) · [Buildathon rules](https://blog.reactive.network/reactive-omni-buildathon-last-push-before-the-finish-line/)

Offboard’s original code and documentation use the [MIT license](LICENSE). Dependencies retain their upstream licenses.
