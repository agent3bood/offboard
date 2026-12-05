# Offboard

**A contractor leaves. Your team signs one removal in its shared Ethereum wallet, called a Safe. Offboard removes the contractor’s permission from the vaults you enrolled on other chains.**

In our public testnet demo, the old key tried to raise the deposit limit on three vaults. Base and Unichain rejected it. The pilot vault, which the team deliberately left out, accepted it.

**Already using a Safe to administer a vault?** Its owners can enable the Offboard Safe module. The module calls the vault's existing OpenZeppelin `revokeRole` function through the Safe. Each installation is restricted to one vault and one role. [Safe module demo and receipts](docs/SAFE_MODULE.md)

## How it works

During setup, owners either enable the module in the vault's admin Safe or bind a dedicated adapter in a vault that supports permanent key retirement. After that, the team uses its usual Safe. Reactive Network watches for the removal and sends a callback to each enrolled chain. The team signs once and runs no monitoring service. The diagram shows the original adapter deployment.

```mermaid
flowchart TD
    signers["Team signers"] -->|Approve one removal| safe["Main Safe on Ethereum Sepolia"]
    safe -->|Remove the operator role| registry["Role registry on Ethereum Sepolia"]
    registry -->|RoleRevoked event| router["Offboard on Reactive Network (Lasna)"]
    router -->|Callback| base["Base Sepolia adapter"]
    router -->|Callback| uni["Unichain Sepolia adapter"]
    base -->|Retire the key| bv["Base vault"]
    uni -->|Retire the key| uv["Unichain vault"]
```

Each vault enforces the removal when its own callback succeeds. If delivery fails on one chain, the key retains its permission there until the removal is applied. An authorized admin can retry that chain. [Delivery and recovery](ENGINEERING.md)

## What happened on testnet

On December 4, 2026, the same operator key set the deposit limit to **100** on all three vaults. Both Safe owners then approved its removal. After the callbacks, the operator tried to raise each limit to **200**. [Safe transaction](https://sepolia.etherscan.io/tx/0xa9124268e53a81ce151805c78d80cd1a86cd7dae00b7ddef9520e8f153b9c57b) · [Reactive transaction](https://lasna.reactscan.net/tx/0x194d5b8aff05e268e231071d929de7b3a7ed0aec8c204d8170fde3dae6191a1f)

| Vault | Team’s choice | Old key’s attempt | Final limit |
|---|---|---|---:|
| Base Sepolia | Enrolled | [Rejected](https://sepolia.basescan.org/tx/0x13d3d703c7875c371e50c7135be9992cd82d88bfb87bcfd800c0af5e89cf8338) | 100 |
| Unichain Sepolia | Enrolled | [Rejected](https://sepolia.uniscan.xyz/tx/0xb4d2933c8aecb0b6ce4cc7291fa410c924c5c4acc35fd8a8f5e7cc6997131953) | 100 |
| Ethereum Sepolia pilot | Exempt | [Accepted](https://sepolia.etherscan.io/tx/0xded6f3d1e945152b009d065d0894ff747ff5480876765d3ee4721425e81a5e9d) | 200 |

## A real case from Aave

On April 7, 2025, Aave’s Guardian gave up its own temporary pool-admin role on Linea and Sonic. The Safe on each chain had to act separately. Aave kept the role on Celo because that network had recently migrated. Offboard gives teams the same choice of chains when they remove a contractor’s access. [Aave’s proposal](https://governance.aave.com/t/technical-maintenance-proposals/15274/75) · [Confirmation that both removals happened](https://governance.aave.com/t/technical-maintenance-proposals/15274?page=4#post_76)

## Verify it yourself

With Python 3 and Foundry’s `cast` installed, run this from the repository root to check all ten public receipts and read the final vault limits. It needs no wallet.

```sh
python3 script/verify_demo.py evidence/testnet-run.json
```

[Contract addresses and all ten receipts](docs/TESTNET.md) · [Terminal demo](evidence/offboard-terminal-demo.mp4) · [Run your own deployment](docs/DEPLOYMENT.md)

<details>
<summary>Run the local demo tests</summary>

These Foundry tests cover successful delivery to both vaults and a separate run where Unichain needs a retry.

```sh
git submodule update --init --depth 1
forge test --match-contract OffboardDemoTest -vv
```

</details>

Built for the Reactive Omni Buildathon’s *Set It and Forget It* track. Dependencies retain their upstream licenses. [MIT license](LICENSE)
