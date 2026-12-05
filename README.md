# Offboard

**When a contractor leaves, your team approves one removal in its Ethereum Safe. Offboard revokes the key’s permission to change deposit limits on the vaults you enrolled on Base and Unichain.**

[Watch the public testnet demo on YouTube (2 min 23 sec)](https://youtu.be/FPUQc3IOSdM)

Each vault keeps its existing admin Safe. Its owners enable a module once for one vault and one role. After that, Reactive Network delivers removals automatically. In our public testnet demo, both enrolled vaults rejected the former operator’s next transaction. A pilot vault deliberately left out accepted the same key.

## How one removal reaches two existing vaults

```mermaid
flowchart TD
    owners["Team signers"] -->|Approve one removal| safe["Main Safe on Ethereum Sepolia"]
    safe -->|Revoke the operator role| registry["Source role registry"]
    registry -->|RoleRevoked event| router["Offboard router on Reactive Network (Lasna)"]
    router -->|Callback via Base proxy| bm["Offboard module on Base Sepolia"]
    router -->|Callback via Unichain proxy| um["Offboard module on Unichain Sepolia"]
    bm --> bs["Base admin Safe"]
    um --> us["Unichain admin Safe"]
    bs -->|Revoke the role| bv["Existing Base vault"]
    us -->|Revoke the role| uv["Existing Unichain vault"]
```

The local Safe calls the vault’s standard OpenZeppelin `revokeRole` function. Each vault enforces the change when its own callback succeeds. The team can retry a missed delivery on one chain. Offboard needs no team-operated server. [Engineering and recovery](ENGINEERING.md)

## What happened on public testnets

On December 5, 2026, the same operator key set the deposit limit to **100** on all three vaults. Both Ethereum Safe owners approved one removal. Reactive requested two callbacks. The operator then tried to set all three limits to **200**. [Ethereum Safe transaction](https://sepolia.etherscan.io/tx/0x50ab90c1606c80f5e71b74c7fc14c1ffbee2089c23b7975fba921f8dee505977) · [Reactive transaction](https://lasna.reactscan.net/tx/0x8e7986b5a6fb3f67b5a5f2da115669d6b4b97937c2b53671ebf180aef2ab45e6)

| Vault | Local Safe action | Old key’s next attempt | Final limit |
|---|---|---|---:|
| Base Sepolia | [Revoked the role](https://sepolia.basescan.org/tx/0xe7d081be3ae26d00b4f78ded1b9ee52cbc21133290541c9cb40d94d59ba30aab) | [Rejected](https://sepolia.basescan.org/tx/0xe4796f1af4dd886dc23f96d40dc5ff1c30da27df0efcd0bca4c99abe0ff26358) | 100 |
| Unichain Sepolia | [Revoked the role](https://sepolia.uniscan.xyz/tx/0x68eccd0b9cd8ae7c6727e35f3e18a9e0f7200f9bac2b51ce682d34046b496b86) | [Rejected](https://sepolia.uniscan.xyz/tx/0xb89bc9c93448ad279ae45d9ea788a946293ae2cc3752da9e32aa564f7251507b) | 100 |
| Ethereum Sepolia pilot | Exempt | [Accepted](https://sepolia.etherscan.io/tx/0x2f536c82b1ebf53225ac427337595b4f525bf9b68c968fe72e51044c740828dd) | 200 |

Both enrolled vaults had already processed transactions the day before. The verifier checks their addresses and bytecode before installation and after removal. [Module installations, contract addresses and receipts](docs/SAFE_MODULE.md)

## A real case from Aave

On April 7, 2025, Aave’s Guardian gave up its own temporary pool-admin role on Linea and Sonic. Each chain’s Guardian Safe had to act separately. Aave kept the role on Celo after a recent network migration. Our demo applies that same choice of chains to contractor offboarding. [Aave’s proposal](https://governance.aave.com/t/technical-maintenance-proposals/15274/75) · [Confirmation of execution](https://governance.aave.com/t/technical-maintenance-proposals/15274?page=4#post_76)

## Verify the demo

From the repository root, run the following with Python 3 and Foundry’s `cast`. It reads public testnet data without a wallet and checks who revoked the role, both callbacks and the three final limits.

```sh
python3 script/verify_demo.py evidence/safe-module-run.json
```

[Raw receipts](evidence/safe-module-receipts.json) · [Reproduce the deployment](docs/DEPLOYMENT.md) · [Testnet runs](docs/TESTNET.md)

To run the local contract tests, initialize the dependencies and run Foundry.

```sh
git submodule update --init --depth 1
forge test
```

Built for the Reactive Omni Buildathon’s *Set It and Forget It* track. [MIT license](LICENSE)
