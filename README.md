# Offboard

**You revoked a contractor’s access on Ethereum. Their key can still raise your vault’s deposit cap on Base.**

*Reactive Omni Buildathon · Set It and Forget It*

Choose once which vaults follow your team’s role removals. When a contractor leaves, revoke their role through your usual Safe multisig and close the tab. Reactive enforces that decision on each enrolled vault.

Aave’s Guardian retired its temporary `POOL_ADMIN` role on Linea and Sonic. Each chain’s Safe had to act separately. Celo kept the role because it had just undergone a network migration. [Aave’s decision](https://governance.aave.com/t/technical-maintenance-proposals/15274/75) · [Execution report](https://governance.aave.com/t/technical-maintenance-proposals/15274?page=4#post_76)

## Public testnet demo

[Watch the narrated terminal demo (1 min 22 sec, MP4)](evidence/offboard-terminal-demo.mp4)

On December 4, 2026, one 2-of-2 Safe revocation on Ethereum Sepolia removed the operator from both enrolled vaults. The same key then tried to raise all three deposit caps from 100 to 200. [Safe transaction](https://sepolia.etherscan.io/tx/0xa9124268e53a81ce151805c78d80cd1a86cd7dae00b7ddef9520e8f153b9c57b) · [Lasna reaction](https://lasna.reactscan.net/tx/0x194d5b8aff05e268e231071d929de7b3a7ed0aec8c204d8170fde3dae6191a1f)

| Vault | Operator’s attempt | Final cap |
|---|---|---:|
| Base Sepolia | [Reverted](https://sepolia.basescan.org/tx/0x13d3d703c7875c371e50c7135be9992cd82d88bfb87bcfd800c0af5e89cf8338) | 100 |
| Unichain Sepolia | [Reverted](https://sepolia.uniscan.xyz/tx/0xb4d2933c8aecb0b6ce4cc7291fa410c924c5c4acc35fd8a8f5e7cc6997131953) | 100 |
| Ethereum Sepolia · exempt pilot | [Succeeded](https://sepolia.etherscan.io/tx/0xded6f3d1e945152b009d065d0894ff747ff5480876765d3ee4721425e81a5e9d) | 200 |

Replay all ten receipts and the historical vault state with Python and Foundry’s `cast`. This command is read-only and needs no wallet. [Addresses, callbacks and timing](docs/TESTNET.md) · [Public manifest](evidence/testnet-run.json)

```sh
python3 script/verify_demo.py evidence/testnet-run.json
```

## Run a fresh terminal demo

With funded testnet keystores, this command deploys the contracts, signs the Safe revocation, waits for Reactive's callbacks and verifies the operator's three attempts.

```sh
python3 script/prepare_demo.py --broadcast
```

It saves the new run to `broadcast/offboard-setup/run.json`. [Keystore setup, funding and commands](docs/DEPLOYMENT.md#terminal-demo-from-a-fresh-deployment)

## Local rehearsal

From a fresh checkout with Foundry installed, run:

```sh
git submodule update --init --depth 1
forge test --match-contract OffboardDemoTest -vv
```

Two signers execute one revocation through a Safe v1.4.1. The router receives the registry’s actual OpenZeppelin `RoleRevoked` event and requests two callbacks. The test runs the application contracts in Foundry and simulates Reactive transport between the chains. The same operator then tries to raise all three caps.

The second scenario blocks delivery on Unichain. Base already rejects the old key while Unichain still allows it to set the cap to 150. Clearing the simulated debt and retrying just Unichain retires the key there. No application server or keeper participates in either flow. Run `forge test` for the full suite.

See the [engineering design](ENGINEERING.md) and the [buildathon submission requirements](https://blog.reactive.network/reactive-omni-buildathon-last-push-before-the-finish-line/).

Offboard’s original code and documentation use the [MIT license](LICENSE). Dependencies retain their upstream licenses.
