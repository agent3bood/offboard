# Testnet deployment and Safe calls

One Ethereum Sepolia Safe controls the source registry. Its exempt pilot vault shares that chain. Two destination Safes control the Base Sepolia and Unichain Sepolia vaults. The recovery admin controls activation and retries on Lasna.

| Network | Chain ID | Reactive service used |
|---|---:|---|
| Ethereum Sepolia | 11155111 | Source events |
| Lasna | 5318007 | System · `0x8888888888888888888888888888888888888888` |
| Base Sepolia | 84532 | Callback proxy · `0x476F44b11F5C942c58f4c8E3d0300E5710743585` |
| Unichain Sepolia | 1301 | Callback proxy · `0x775c9B990ADe401060B78D0e98684eEf8d2466C1` |

The deployment script checks the chain ID and local service code before deploying. Confirm the network addresses before a live run. [Reactive network directory](https://dev.reactive.network/origins-and-destinations#testnet-chains)

## Replay the Safe-module demo

From the checkout, use Python 3 and Foundry’s `cast` to replay the existing public run. This reads historical state and needs no keys.

```sh
python3 script/verify_demo.py evidence/safe-module-run.json
```

## Configure a new testnet run

Install Foundry and Python 3.9 or later on macOS or Linux. Run `git submodule update --init --depth 1` from the checkout. Use three distinct encrypted Foundry keystores for the deployer, second Safe owner and cap operator. The deployer also pays transaction fees and can retry a callback. Both owners sign the actual Safe transaction. For this scripted demonstration both demo signers are available on the same machine.

Set the following to the paths of your local keystores and password files. The layout below matches this project's dedicated demo setup. Keep these files in a private directory outside version control.

```sh
export DEPLOYER_KEYSTORE="$PWD/.env.offboard/deployer"
export DEPLOYER_PASSWORD_FILE="$PWD/.env.offboard/deployer.password"
export COOWNER_KEYSTORE="$PWD/.env.offboard/coowner"
export COOWNER_PASSWORD_FILE="$PWD/.env.offboard/coowner.password"
export OPERATOR_KEYSTORE="$PWD/.env.offboard/operator"
export OPERATOR_PASSWORD_FILE="$PWD/.env.offboard/operator.password"
```

Use `SOURCE_RPC`, `LASNA_RPC`, `BASE_RPC` and `UNI_RPC` to override the public RPCs. Replays need historical contract calls. The submitting account needs gas on all four testnets.

### Enable modules on existing demo Safes

Use the manifest from **your own earlier vault deployment**, its two Safe-owner keystores and a fresh operator key. The published manifest identifies the project’s demo Safes. The script expects those owners and the same Safe address on the three vault chains. Each Safe must already administer the cap-setting role. [Original vault deployment](#create-the-vaults-with-the-direct-adapter) · [Module permissions and receipts](SAFE_MODULE.md)

```sh
python3 script/prepare_module_demo.py --original broadcast/offboard-setup/run.json
python3 script/prepare_module_demo.py --original broadcast/offboard-setup/run.json --state-dir broadcast/my-module-demo --broadcast
python3 script/verify_demo.py broadcast/my-module-demo/run.json
```

The first command checks the owners, threshold and role-admin permissions. The broadcast command deploys a fresh source registry and router, installs a module on each destination Safe and reuses the vaults. It funds the router with 0.2 testnet REACT and each module with 0.001 local test ETH. After activation, the script grants the fresh key access, runs the cap changes and captures the receipts. Use the same state directory and identities to resume.

For an existing AccessControl-compatible target outside this scripted demo, the local owners approve `enableModule(module)` on their Safe after checking the module’s fixed proxy, router, Safe, vault and role. The normal revocation uses the local Safe’s existing role-admin authority. The demo’s deposit-cap calls and original-manifest requirement are specific to the test harness.

### Create the vaults with the direct adapter

The following commands reproduce the December 4 setup and create the earlier manifest used by the module script.

```sh
python3 script/prepare_demo.py
python3 script/prepare_demo.py --broadcast
```

The first command checks the public network IDs and deployer balances. Fund the deployer with test ETH on Ethereum Sepolia, Base Sepolia and Unichain Sepolia, and lREACT on Lasna. The broadcast command supplies 0.2 lREACT to the router, 0.001 test ETH to each adapter, and tops the operator up to 0.0005 test ETH on each vault chain. Gas is additional. Override the amounts with `--router-wei`, `--adapter-wei` and `--operator-wei`. Use `SOURCE_RPC`, `LASNA_RPC`, `BASE_RPC` and `UNI_RPC` to override public RPC defaults. [Lasna funding](https://dev.reactive.network/reactive-mainnet#get-testnet-react)

The script initializes Safe v1.4.1 proxies, creates and enrolls the vaults, grants the operator role, sets three caps to 100, and signs one Safe revocation. Reactive then handles both callbacks. After observing the two application events, the script submits all three cap-to-200 attempts. Keep the state directory and repeat the same command to resume after a timeout. [Safe deployments](https://docs.safe.global/advanced/smart-account-supported-networks)

The finished adapter manifest contains public addresses and transaction hashes. Replay it with `python3 script/verify_demo.py broadcast/offboard-setup/run.json`.

### Use your own signing workflow for the direct adapter

The phases below support teams that already have initialized Safes and use their own signing workflow. After enrollment and the role grants, set `OPERATOR_ACCOUNT` or `OPERATOR_KEYSTORE` and the contract variables listed below. Run `python3 script/run_demo.py broadcast/team-run.json --broadcast` to set the three caps to 100. The command prints the Safe call's target and calldata. Once it executes, rerun with `--broadcast --source-tx <ethereum-sepolia-transaction-hash>` to capture the callbacks and perform the three final attempts.

## 1. Deploy the direct adapter in phases

Set the four RPC URLs (`SOURCE_RPC`, `LASNA_RPC`, `BASE_RPC`, `UNI_RPC`), the matching Safe addresses (`SOURCE_SAFE`, `BASE_SAFE`, `UNI_SAFE`), `DEPLOYER`, and `RECOVERY_ADMIN`. Select wei amounts for `ROUTER_WEI` in Lasna testnet REACT and `BASE_ADAPTER_WEI` / `UNI_ADAPTER_WEI` in their native testnet ETH. Fund the deployer on all four chains. The separate `OPERATOR` address needs testnet ETH on each vault chain for the demo.

Run from the repository root. Each invocation simulates **one creation** using the selected RPC. For a later public testnet deployment, append `--account "$DEPLOYER_ACCOUNT" --broadcast` to that invocation, using a Foundry keystore matching `DEPLOYER`. Record the confirmed address and receipt for each row before moving to a dependent phase. An RPC simulation discards its state, so later phases need earlier contracts present on that network.

```sh
deploy() {
  local rpc="$1"
  shift
  forge script script/Deploy.s.sol:Deploy --rpc-url "$rpc" --sender "$DEPLOYER" "$@"
}

# Record REGISTRY and PILOT_VAULT, respectively.
deploy "$SOURCE_RPC" --sig 'deployRegistry(address)' "$SOURCE_SAFE"
deploy "$SOURCE_RPC" --sig 'deployVault(uint256,address)' 11155111 "$SOURCE_SAFE"

# Record ROUTER, BASE_VAULT and UNI_VAULT.
deploy "$LASNA_RPC" --sig 'deployRouter(address,address,address,uint256)' \
  "$REGISTRY" "$SOURCE_SAFE" "$RECOVERY_ADMIN" "$ROUTER_WEI"
deploy "$BASE_RPC" --sig 'deployVault(uint256,address)' 84532 "$BASE_SAFE"
deploy "$UNI_RPC" --sig 'deployVault(uint256,address)' 1301 "$UNI_SAFE"

# Record BASE_ADAPTER and UNI_ADAPTER.
deploy "$BASE_RPC" --sig 'deployAdapter(uint256,address,address,uint256)' \
  84532 "$BASE_VAULT" "$ROUTER" "$BASE_ADAPTER_WEI"
deploy "$UNI_RPC" --sig 'deployAdapter(uint256,address,address,uint256)' \
  1301 "$UNI_VAULT" "$ROUTER" "$UNI_ADAPTER_WEI"
```

Keep addresses keyed by **chain and contract**. A deployer can get the same address on two chains. On interruption, check the creation receipts and rerun only a missing phase. Each new broadcast creates a fresh contract.

## 2. Enroll, activate, then grant

The commands below generate calldata locally. Each comment identifies the signer, network and **target contract** for a zero-value call. Use the Safe’s existing transaction builder for Safe-owned calls. An EOA recovery admin can send the same activation or retry calldata on Lasna.

```sh
# Base Safe → BASE_VAULT. Unichain Safe → UNI_VAULT.
cast calldata 'setAdapter(address)' "$BASE_ADAPTER"
cast calldata 'setAdapter(address)' "$UNI_ADAPTER"
```

After both transactions confirm, verify each adapter's immutable bindings before locking the routes. Repeat the Base reads below on Unichain with its addresses and RPC. The pilot vault's adapter must be zero. Check that the router and both adapters have funds for execution.

```sh
cast call --rpc-url "$LASNA_RPC" "$ROUTER" 'sourceRegistry()(address)'
cast call --rpc-url "$LASNA_RPC" "$ROUTER" 'sourceSafe()(address)'
cast call --rpc-url "$BASE_RPC" "$BASE_VAULT" 'adapter()(address)'
cast call --rpc-url "$BASE_RPC" "$BASE_ADAPTER" 'vault()(address)'
cast call --rpc-url "$BASE_RPC" "$BASE_ADAPTER" '_CALLBACK_SENDER()(address)'  # ROUTER
cast call --rpc-url "$BASE_RPC" "$BASE_ADAPTER" '_SERVICE_PROVIDER()(address)'  # local proxy
cast call --rpc-url "$SOURCE_RPC" "$PILOT_VAULT" 'adapter()(address)'
```

```sh
# Recovery admin on Lasna → ROUTER. Use the source chain's height.
FIRST_BLOCK=$(cast block-number --rpc-url "$SOURCE_RPC")
cast calldata 'activate(uint256,address,address)' "$FIRST_BLOCK" "$BASE_ADAPTER" "$UNI_ADAPTER"
```

Confirm `active()(bool)` on Lasna before granting the demo roles. Use a fresh operator that is distinct from the source Safe. The same grant calldata goes to four targets, each through its local Safe.

```sh
ROLE=$(cast keccak 'CAP_OPERATOR')
# Source Safe → REGISTRY and PILOT_VAULT. Base Safe → BASE_VAULT. Unichain Safe → UNI_VAULT.
cast calldata 'grantRole(bytes32,address)' "$ROLE" "$OPERATOR"
```

## 3. Capture the proof

1. From `OPERATOR`, set all three caps to 100. Record each operator receipt.
2. From `SOURCE_SAFE`, call **REGISTRY** with the output of `cast calldata 'revokeRole(bytes32,address)' "$ROLE" "$OPERATOR"`. Record this Safe transaction’s **executed on-chain hash**.
3. Search that hash on [Lasna Reactscan](https://lasna.reactscan.net). Record the Lasna transaction, both destination transactions and each adapter’s matching `RemovalApplied` log. On each destination, confirm membership is false at the callback block. An outer transaction confirmation alone does not prove the vault call succeeded. [Callback lifecycle](https://dev.reactive.network/reactscan#callback-lifecycle)
4. From the **same operator**, submit `setDepositCap(200)` on all three vaults. Use an explicit gas limit for the two expected reverts so gas estimation does not stop the transaction before submission. Capture both rejection receipts and the exempt vault’s success receipt. The caps should read **100 / 100 / 200**.

```sh
# Example operator call for each vault. Substitute the matching RPC, vault, and amount.
cast send --rpc-url "$BASE_RPC" --account "$OPERATOR_ACCOUNT" --gas-limit 150000 \
  "$BASE_VAULT" 'setDepositCap(uint256)' 200
cast call --rpc-url "$BASE_RPC" --block "$BASE_CALLBACK_BLOCK" "$BASE_VAULT" \
  'hasRole(bytes32,address)(bool)' "$ROLE" "$OPERATOR"
cast call --rpc-url "$BASE_RPC" "$BASE_VAULT" 'depositCap()(uint256)'
```

## 4. Recover one destination

If one callback has no posted result, continue tracing it. If a destination is debt-blocked, read `debt(address)` and `reserves(address)` on its **local callback proxy**, passing its adapter address. Fund that proxy’s payable `depositTo(address)` for the adapter with enough testnet ETH to clear debt and cover the next execution. For router debt, do the same on Lasna’s system contract with testnet REACT. [Fee and reserve accounting](https://dev.reactive.network/economy)

Once the cause is resolved, get the removal ID from the router’s event. Generate **one** recovery-admin call to the Lasna router, e.g. for Unichain:

```sh
cast calldata 'retry(bytes32,uint256)' "$REMOVAL_ID" 1301
```

Trace the retry’s new Lasna transaction to its destination receipt. For the Safe-module path, use the module address to check callback fees and confirm the module is enabled and its Safe still administers the role. If the source event never produced a stored removal, use the affected vault’s local Safe to call `revokeRole(role, operator)` and record that separate receipt. For a direct-adapter vault that requires permanent retirement, its admin Safe can use `retireOperator(operator)`.
