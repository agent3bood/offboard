# Offboard Safe module on public testnets

On December 5, 2026, we used Offboard’s 2-of-2 Ethereum Sepolia Safe to remove a demo operator’s cap-setting role. Reactive Network delivered that decision to our existing Base Sepolia and Unichain Sepolia vaults. Each destination Safe revoked the role through a module enabled by its owners. We left the Ethereum pilot out of the policy.

[System diagram](../README.md#how-one-removal-reaches-two-existing-vaults) · [Replay manifest](../evidence/safe-module-run.json) · [Raw transaction receipts](../evidence/safe-module-receipts.json)

## Follow one offboarding

The same operator set all three caps to 100. Both Safe owners then approved one Ethereum transaction. The Lasna router recorded the removal and requested both callbacks. [Source Safe transaction](https://sepolia.etherscan.io/tx/0x50ab90c1606c80f5e71b74c7fc14c1ffbee2089c23b7975fba921f8dee505977) · [Reactive transaction](https://lasna.reactscan.net/tx/0x8e7986b5a6fb3f67b5a5f2da115669d6b4b97937c2b53671ebf180aef2ab45e6)

| Network | Before removal | Destination Safe execution | Same key afterwards | Final cap |
|---|---|---|---|---:|
| Base Sepolia | [Set to 100](https://sepolia.basescan.org/tx/0x32e6f520b8d0f21325b9542a7814f43407b6be3c311c435693e0c75cf7b74717) | [Module executed](https://sepolia.basescan.org/tx/0xe7d081be3ae26d00b4f78ded1b9ee52cbc21133290541c9cb40d94d59ba30aab) | [Attempt reverted](https://sepolia.basescan.org/tx/0xe4796f1af4dd886dc23f96d40dc5ff1c30da27df0efcd0bca4c99abe0ff26358) | 100 |
| Unichain Sepolia | [Set to 100](https://sepolia.uniscan.xyz/tx/0xc28232d7c52ce6306744c6c00317e13e5104a9fe590fb818483fbc2afde3c054) | [Module executed](https://sepolia.uniscan.xyz/tx/0x68eccd0b9cd8ae7c6727e35f3e18a9e0f7200f9bac2b51ce682d34046b496b86) | [Attempt reverted](https://sepolia.uniscan.xyz/tx/0xb89bc9c93448ad279ae45d9ea788a946293ae2cc3752da9e32aa564f7251507b) | 100 |
| Ethereum Sepolia pilot | [Set to 100](https://sepolia.etherscan.io/tx/0x979256033c45cc293df47d45660eaa77c104f983d7ecc4621580e8d42009748c) | Exempt | [Set to 200](https://sepolia.etherscan.io/tx/0x2f536c82b1ebf53225ac427337595b4f525bf9b68c968fe72e51044c740828dd) | 200 |

### Time to enforcement in this run

| Event | Block | Block time on December 5 (UTC) | Since source |
|---|---:|---|---:|
| Ethereum Safe revoked the source role | 12276820 | 15:52:12 | 0 s |
| Lasna recorded the removal | 10024094 | 15:52:13 | 1 s |
| Base Safe revoked the vault role | 67820331 | 15:52:15 | 3 s |
| Unichain Safe revoked the vault role | 69633508 | 15:52:16 | 4 s |

These are differences between the chains’ block timestamps for this run. Each destination enforces the removal in its own callback transaction.

## How to tell these were existing vaults

Both destination vaults belong to Offboard’s testnet demo. Their original deployments and first use were on December 4. The module demo reused each contract at its original address. The verifier checks its runtime bytecode at the earlier use, module enrollment, callback and final operator attempt.

| Network | Original vault | Module installation | Owner approval |
|---|---|---|---|
| Base Sepolia | [December 4 deployment](https://sepolia.basescan.org/tx/0x06a18d3a15043d14e5b7bf5b2f35883ac4ac3d620c064ddee8b1bb88d0c5cca3) · [Prior use](https://sepolia.basescan.org/tx/0xd7af89fe9ff50db57c5db15cb9e64470c5985763c28316babe2b4fbf601de823) | [Deploy module](https://sepolia.basescan.org/tx/0x24f32218c36485757303e7bf350297d640e6897377d7113a4a9252d1180a087c) | [Enable module](https://sepolia.basescan.org/tx/0xf51b04ba2090bd6d5a68533cecbb12eeb539df713f31065b31c65a8b7df6ba87) |
| Unichain Sepolia | [December 4 deployment](https://sepolia.uniscan.xyz/tx/0xdd216f83dda82fc8b726160862aef5b74d1e44693f690540d0cca292f20870d2) · [Prior use](https://sepolia.uniscan.xyz/tx/0xc052d1ec5681597b6d8dec00ad3710caea1f9ce6425770607006d95f2cfb2233) | [Deploy module](https://sepolia.uniscan.xyz/tx/0x787d66fca3166f3c2506e7158777bf1839675fee29b23068df0081baf85f20e3) | [Enable module](https://sepolia.uniscan.xyz/tx/0x5c146e3e0900639742ab62f6399ebeda7a857dec747868a97484988ba15c4f33) |

| Contract | Network | Address |
|---|---|---|
| Admin Safe | Ethereum, Base and Unichain Sepolia | `0xDBbC898d8B2d9463C5bB309612bBc88c3CB6378B` |
| Vault | Base and Unichain Sepolia | `0xfa426d832F5AE5302C54c042240124E12b5A479e` |
| Module | Base and Unichain Sepolia | `0x53545326436b0e4E57403d93Fe2e3aFA0A48eE31` |
| Exempt pilot vault | Ethereum Sepolia | `0x53545326436b0e4E57403d93Fe2e3aFA0A48eE31` |
| Source role registry | Ethereum Sepolia | `0x63c87a97667467d37aF662064B638bFBD73Ee757` |
| Reactive router | Lasna | `0x65bb8dBA86b5920b91e71f17389DC46DF4b2E8Bc` |
| Operator | All three vault chains | `0xb7cdb7afa9026898fde1106396fb87bc103538ec` |

The runtime bytecode hash for both destination vaults was `0xcb503c16f5f34dc2a17722e6d0ba51631d1542e7ba22732f1ce3c285216a02ac`. The run used a fresh source registry and router so the December 4 adapter subscription received no matching source event. [Registry deployment](https://sepolia.etherscan.io/tx/0xa3670d13b93f65dfef5267d30bf55ff5cccdbadf44ff568cd4b50b9215fc5dd2) · [Router deployment](https://lasna.reactscan.net/tx/0x0a0c4848ae05f94415e97c8f1b03a17744e55736ba41e5d1ab8ca8d02d36ca1d) · [Subscription and routes](https://lasna.reactscan.net/tx/0xbac893364f85d5d3e3553a4751f155b96aca8e1388cbc08d7822b6b4c6ffc95a)

## What the Safe authorizes

The destination Safe must already hold the admin role for the permission being revoked. Its owners enable a module with a fixed vault, role, Reactive router and local callback proxy. For each new removal, the module asks the Safe to call `revokeRole(role, operator)` with zero value. The vault sees its existing admin Safe as the caller. The contract also checks that the role is absent before recording success. An admin can deliberately grant it again later. The module ignores repeat deliveries of the same removal.

The Ethereum pilot received no callback because the router had routes only to Base and Unichain. Its local permission remained active. The manifest uses the field `adapter` for a destination callback recipient in both demos. In this run, `deliveryMode` is `safe-module` and that address is the module enabled by the local Safe.

The destination callback receipt ties three events to the same execution. The vault emits `RoleRevoked` naming the Safe as sender, the Safe emits `ExecutionFromModuleSuccess` naming the module, and the module emits `RemovalApplied` with the source removal ID. Each destination enforces the change when its own callback confirms. The two module installations remain enabled on these demo Safes.

The original demo vaults also expose a custom `retireOperator` function. The module uses only the standard OpenZeppelin AccessControl interface on the vault. Both public module creation transactions match the locally compiled creation bytecode and all five constructor arguments. A separate Foundry test exercises the same module against a stock AccessControl target. [Module source](../src/OffboardSafeModule.sol) · [Integration tests](../test/OffboardSafeModule.t.sol) · [Safe modules](https://docs.safe.global/advanced/smart-account-modules)

## Replay the evidence

From the repository root, use Python 3 and Foundry’s `cast`. Reading the public receipts and historical state needs no wallet. During this replay, Lasna’s validator index returned no delivery records. The verifier matched the payload in each Lasna system request to the transaction input of the official destination proxy, then verified the vault, Safe and module events in that transaction.

```sh
python3 script/verify_demo.py evidence/safe-module-run.json
```

To reproduce the setup with your own dedicated testnet keys, use the two owners from your earlier vault deployment and a fresh operator keystore. Configure their paths and pass that earlier manifest and a new checkpoint directory. The first command checks permissions. The second funds and submits testnet transactions. Rerun with the same directory to resume an interrupted deployment. [Keystore and RPC configuration](DEPLOYMENT.md)

```sh
python3 script/prepare_module_demo.py --original broadcast/offboard-setup/run.json
python3 script/prepare_module_demo.py --original broadcast/offboard-setup/run.json --state-dir broadcast/my-module-demo --broadcast
```
