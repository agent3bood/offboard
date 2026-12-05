# Offboard public testnet runs

## December 5 Safe module

Start with this run. One Ethereum Safe removal reached two **existing vaults**. On Base and Unichain, each vault’s own admin Safe executed the revocation through an enabled module. The former operator’s next cap increase failed on both chains. The exempt pilot accepted it. [Installation records, ten demo transactions and deployed addresses](SAFE_MODULE.md) · [Raw receipts](../evidence/safe-module-receipts.json)

```sh
python3 script/verify_demo.py evidence/safe-module-run.json
```

## December 4 direct adapter

This earlier run used the demo vault’s custom permanent-retirement function. The tables below refer to that run. Its vaults were reused in the Safe-module run with a fresh operator, source registry and router.

One 2-of-2 Safe revoked `CAP_OPERATOR` for `0x697093b1345d08b3aaf2fc27f6b300e0e4cbf8d6` on Ethereum Sepolia. The same operator then tried to raise the deposit cap from 100 to 200 on all three vaults. Base and Unichain rejected the change. The exempt pilot accepted it.

[Safe revocation on Ethereum Sepolia](https://sepolia.etherscan.io/tx/0xa9124268e53a81ce151805c78d80cd1a86cd7dae00b7ddef9520e8f153b9c57b) · [Reaction on Lasna](https://lasna.reactscan.net/tx/0x194d5b8aff05e268e231071d929de7b3a7ed0aec8c204d8170fde3dae6191a1f)

### Operator transactions

| Vault | Set cap to 100 | Callback | Try cap of 200 | Final cap |
|---|---|---|---|---:|
| Base Sepolia | [Accepted](https://sepolia.basescan.org/tx/0xd7af89fe9ff50db57c5db15cb9e64470c5985763c28316babe2b4fbf601de823) | [Removal applied](https://sepolia.basescan.org/tx/0xec03677ce79d4da0b4e193c4da3fa32d5de358feaa980533cbdaa55bc525767d) | [Reverted](https://sepolia.basescan.org/tx/0x13d3d703c7875c371e50c7135be9992cd82d88bfb87bcfd800c0af5e89cf8338) | 100 |
| Unichain Sepolia | [Accepted](https://sepolia.uniscan.xyz/tx/0xc052d1ec5681597b6d8dec00ad3710caea1f9ce6425770607006d95f2cfb2233) | [Removal applied](https://sepolia.uniscan.xyz/tx/0x18d2fac13aaec7d09959dd2bcf5a8416526adbd451229a56d3efd607621bc224) | [Reverted](https://sepolia.uniscan.xyz/tx/0xb4d2933c8aecb0b6ce4cc7291fa410c924c5c4acc35fd8a8f5e7cc6997131953) | 100 |
| Ethereum Sepolia | [Accepted](https://sepolia.etherscan.io/tx/0x10d2bcdd3542d6ed38ac20b23147c038aacf4e7fe5e29585405adb7927d82554) | Exempt by design | [Accepted](https://sepolia.etherscan.io/tx/0xded6f3d1e945152b009d065d0894ff747ff5480876765d3ee4721425e81a5e9d) | 200 |

The verifier matched each Lasna system callback request to its destination proxy payload, then checked the adapter’s removal event and the vault’s role membership at that block. Lasna’s validator callback records were empty on the first verification.

### Time from revocation to enforcement

| Event | Block | Block timestamp | Since source |
|---|---:|---|---:|
| Safe revocation | `12269907` | 2026-12-04 13:58:12 UTC | 0 s |
| Lasna reaction | `9938264` | 2026-12-04 13:58:12 UTC | 0 s |
| Base callback | `67354129` | 2026-12-04 13:58:14 UTC | 2 s |
| Unichain callback | `69540267` | 2026-12-04 13:58:15 UTC | 3 s |

The intervals subtract the Ethereum Sepolia source block timestamp from each receipt block’s timestamp. Each chain supplies its own clock. This is one observed run at whole-second resolution.

### Deployed contracts

| Network and chain ID | Contract | Address |
|---|---|---|
| Ethereum Sepolia · 11155111 | Source Safe (2 of 2) | [0xDBbC898d8B2d9463C5bB309612bBc88c3CB6378B](https://sepolia.etherscan.io/address/0xDBbC898d8B2d9463C5bB309612bBc88c3CB6378B) |
| Ethereum Sepolia · 11155111 | Role registry | [0xbE8f30143296Ec58fD266537931BE64CeBf62731](https://sepolia.etherscan.io/address/0xbE8f30143296Ec58fD266537931BE64CeBf62731) |
| Ethereum Sepolia · 11155111 | Exempt pilot vault | [0x53545326436b0e4E57403d93Fe2e3aFA0A48eE31](https://sepolia.etherscan.io/address/0x53545326436b0e4E57403d93Fe2e3aFA0A48eE31) |
| Reactive Lasna · 5318007 | Router | [0x24903E26D15313f3C80dc62E4E93a29f3625c1Ab](https://lasna.reactscan.net/address/0x24903E26D15313f3C80dc62E4E93a29f3625c1Ab) |
| Base Sepolia · 84532 | Local Safe (2 of 2) | [0xDBbC898d8B2d9463C5bB309612bBc88c3CB6378B](https://sepolia.basescan.org/address/0xDBbC898d8B2d9463C5bB309612bBc88c3CB6378B) |
| Base Sepolia · 84532 | Vault | [0xfa426d832F5AE5302C54c042240124E12b5A479e](https://sepolia.basescan.org/address/0xfa426d832F5AE5302C54c042240124E12b5A479e) |
| Base Sepolia · 84532 | Adapter | [0x65bb8dBA86b5920b91e71f17389DC46DF4b2E8Bc](https://sepolia.basescan.org/address/0x65bb8dBA86b5920b91e71f17389DC46DF4b2E8Bc) |
| Unichain Sepolia · 1301 | Local Safe (2 of 2) | [0xDBbC898d8B2d9463C5bB309612bBc88c3CB6378B](https://sepolia.uniscan.xyz/address/0xDBbC898d8B2d9463C5bB309612bBc88c3CB6378B) |
| Unichain Sepolia · 1301 | Vault | [0xfa426d832F5AE5302C54c042240124E12b5A479e](https://sepolia.uniscan.xyz/address/0xfa426d832F5AE5302C54c042240124E12b5A479e) |
| Unichain Sepolia · 1301 | Adapter | [0x65bb8dBA86b5920b91e71f17389DC46DF4b2E8Bc](https://sepolia.uniscan.xyz/address/0x65bb8dBA86b5920b91e71f17389DC46DF4b2E8Bc) |

### Replay the adapter receipts

Run from the repository root with Python and Foundry installed. The verifier uses public RPCs to check the logs, operator transactions, roles and final caps at the recorded blocks.

```sh
python3 script/verify_demo.py evidence/testnet-run.json
```

[Public evidence manifest](../evidence/testnet-run.json)
