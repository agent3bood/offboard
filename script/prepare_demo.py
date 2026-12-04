#!/usr/bin/env python3
"""Prepare a fresh demo with dedicated 2-of-2 Safes, then optionally run the proof."""

import argparse
from decimal import Decimal
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

sys.dont_write_bytecode = True
from run_demo import ROOT, VAULTS, persist, require
from verify_demo import NETWORKS, fixed_hex


def command(args, env=None):
    result = subprocess.run(args, cwd=ROOT, env=env, text=True, capture_output=True)
    if result.returncode:
        # Never print Forge traces, signed payloads or credential-bearing RPC URLs.
        reason = next((s[:300] for s in result.stderr.splitlines() if s.startswith("Error:")), "")
        for net in NETWORKS.values():
            reason = reason.replace(net.url, net.name)
        raise RuntimeError(f"{args[0]} {args[1]} failed. {reason}")
    return result.stdout


def credential(prefix):
    key = os.environ.get(prefix + "_KEYSTORE")
    password = os.environ.get(prefix + "_PASSWORD_FILE")
    require(key and password, f"Set {prefix}_KEYSTORE and {prefix}_PASSWORD_FILE to local files")
    args = ["--keystore", str(Path(key).resolve()), "--password-file", str(Path(password).resolve())]
    address = command(["cast", "wallet", "address", *args]).strip()
    return fixed_hex(address, 20, prefix), args


def proof_phase(manifest, *args):
    subprocess.run([sys.executable, str(ROOT / "script" / "run_demo.py"), str(manifest), "--broadcast", *args],
                   cwd=ROOT, check=True)


class Setup:
    def __init__(self, folder, deployer, coowner, keys):
        self.folder = folder
        self.deployer = deployer
        self.coowner = coowner
        self.keys = keys
        self.confirmed_blocks = {}

    def step(self, name, net, script, signature, *args):
        """One Forge invocation per directory. Recover its original tx after an interrupted run."""
        chain = NETWORKS[net]
        prefix = self.folder / name
        done = prefix / "complete.json"
        artifact = prefix / (script + ".s.sol") / str(chain.chain_id) / (signature.split("(")[0] + "-latest.json")
        if done.exists():
            record = json.loads(done.read_text())
            if record["hash"]:
                receipt = chain.receipt(record["hash"])
                require(int(receipt["status"], 16) == 1, f"{name}: receipt changed")
                self.confirmed_blocks[net] = max(self.confirmed_blocks.get(net, 0), int(receipt["blockNumber"], 16))
            return record
        caller = f"script/{script}.s.sol:{script}"
        env = dict(os.environ, DEPLOYER=self.deployer, DEMO_COOWNER=self.coowner, RUST_LOG="off",
                   FOUNDRY_BROADCAST=str(prefix))
        result = None
        if artifact.exists():
            prior = json.loads(artifact.read_text())
            require(prior["chain"] == chain.chain_id and len(prior["transactions"]) == 1, f"{name}: wrong broadcast")
            prior_hash = prior["transactions"][0].get("hash")
            if prior_hash and int(chain.receipt(prior_hash)["status"], 16) == 0:
                artifact.rename(artifact.with_name(f"reverted-{prior_hash}.json"))
                print(f"{chain.name}  retrying {name} after confirmed revert {prior_hash}", flush=True)
        if not artifact.exists():
            print(f"{chain.name}  {name}", flush=True)
            cmd = ["forge", "script", caller, "--sig", signature, *map(str, args), "--rpc-url", chain.url,
                   "--sender", self.deployer, "--json", "--slow", "--broadcast", *self.keys[0]]
            if net in ("base", "unichain") and net in self.confirmed_blocks:
                # Public rollup RPC replicas can disagree at the tip. Fork an indexed height
                # that also contains the preceding deployment or Safe nonce change.
                floor = self.confirmed_blocks[net]
                height = int(chain.rpc("eth_blockNumber"), 16)
                if height - 5 < floor:
                    time.sleep(5)
                cmd.extend(["--fork-block-number", str(max(0, floor, height - 5))])
            if net == "pilot":
                # Forge uses the live RPC gas estimate when broadcasting with this flag.
                cmd.append("--skip-simulation")
            if script == "DemoSafe":
                cmd.extend(self.keys[1])
            result = command(cmd, env)
        if artifact.exists():
            report = json.loads(artifact.read_text())
            require(report["chain"] == chain.chain_id and len(report["transactions"]) == 1, f"{name}: wrong broadcast")
            tx_hash = report["transactions"][0].get("hash")
            require(tx_hash, f"{name}: unsigned Forge plan. Inspect {artifact} before resuming.")
            receipt = chain.receipt(tx_hash)
            require(int(receipt["status"], 16) == 1, f"{name}: reverted transaction {tx_hash}")
            self.confirmed_blocks[net] = max(self.confirmed_blocks.get(net, 0), int(receipt["blockNumber"], 16))
            values = report.get("returns", {}).values()
            value = next((item["value"] for item in values), None)
            record = {"hash": tx_hash, "value": value}
        else:
            # Idempotent Safe creation, enrollment, and top-up can legitimately make zero transactions.
            report = json.loads(result)
            require(report.get("success") is True, f"{name}: Forge did not confirm a successful run")
            returned = report.get("returned", "0x")
            address = "0x" + returned[-40:] if returned and len(returned) == 66 else None
            record = {"hash": None, "value": address}
        persist(done, record)
        return record


def prepare(args):
    deployer, deployer_key = credential("DEPLOYER")
    owner, owner_key = credential("COOWNER")
    operator, _ = credential("OPERATOR")
    require(len({deployer, owner, operator}) == 3, "Use distinct deployer, second Safe owner, and operator keys")
    unfunded = []
    for key, net in NETWORKS.items():
        require(int(net.rpc("eth_chainId"), 16) == net.chain_id, f"{net.name}: wrong chain")
        balance = int(net.rpc("eth_getBalance", deployer, "latest"), 16)
        unit = "lREACT" if key == "lasna" else "test ETH"
        print(f"{net.name}  {deployer}  {Decimal(balance).scaleb(-18):f} {unit}", flush=True)
        if not balance:
            unfunded.append(net.name)
    require(not unfunded, "Fund the demo deployer on " + ", ".join(unfunded))
    if not args.broadcast:
        print("Testnet balances checked. Use --broadcast to deploy and run the demo.")
        return
    folder = args.state_dir.resolve()
    folder.mkdir(parents=True, exist_ok=True)
    with (folder / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        identity = {"deployer": deployer, "coowner": owner, "operator": operator}
        ident = folder / "identity.json"
        if ident.exists():
            saved = json.loads(ident.read_text())
            require(saved["wallets"] == identity, "Setup directory belongs to another deployment")
            for key, (number, block_hash) in saved["checkpoints"].items():
                block = NETWORKS[key].rpc("eth_getBlockByNumber", number, False)
                require(block and block["hash"] == block_hash, f"{key}: deployment network or history changed")
        else:
            checkpoints = {}
            for key, net in NETWORKS.items():
                height = int(net.rpc("eth_blockNumber"), 16)
                block = net.rpc("eth_getBlockByNumber", hex(max(0, height - 64)), False)
                checkpoints[key] = [block["number"], block["hash"]]
            persist(ident, {"wallets": identity, "checkpoints": checkpoints})
        setup = Setup(folder, deployer, owner, (deployer_key, owner_key))
        safes = {}
        for net in VAULTS:
            safes[net] = setup.step("safe-" + net, net, "DemoSafe", "createSafe()")["value"]
        registry = setup.step("registry", "pilot", "Deploy", "deployRegistry(address)", safes["pilot"])["value"]
        router = setup.step("router", "lasna", "Deploy", "deployRouter(address,address,address,uint256)",
                            registry, safes["pilot"], deployer, args.router_wei)["value"]
        vaults = {}
        for net in VAULTS:
            cid = NETWORKS[net].chain_id
            vault = setup.step("vault-" + net, net, "Deploy", "deployVault(uint256,address)", cid, safes[net])["value"]
            vaults[net] = {"vault": vault}
            if net != "pilot":
                adapter = setup.step("adapter-" + net, net, "Deploy", "deployAdapter(uint256,address,address,uint256)",
                                     cid, vault, router, args.adapter_wei)["value"]
                vaults[net]["adapter"] = adapter
                setup.step("bind-" + net, net, "DemoSafe", "bindAdapter(address,address,address)",
                           safes[net], vault, adapter)
            setup.step("gas-" + net, net, "Deploy", "fundDemoOperator(uint256,address,uint256)",
                       cid, operator, args.operator_wei)
        block = int(NETWORKS["pilot"].rpc("eth_blockNumber"), 16)
        setup.step("activate", "lasna", "Deploy", "activateRouter(address,uint256,address,address)",
                   router, block, vaults["base"]["adapter"], vaults["unichain"]["adapter"])
        setup.step("grant-registry", "pilot", "DemoSafe", "grantOperator(address,address,address)",
                   safes["pilot"], registry, operator)
        for net in VAULTS:
            setup.step("grant-" + net, net, "DemoSafe", "grantOperator(address,address,address)",
                       safes[net], vaults[net]["vault"], operator)
        manifest = folder / "run.json"
        if not manifest.exists():
            persist(manifest, {"operator": operator, "sourceSafe": safes["pilot"], "router": router,
                               "registry": registry, "vaults": vaults})
        print(f"Deployment prepared. Manifest: {manifest}", flush=True)
        if args.prepare_only:
            return
        if not json.loads(manifest.read_text()).get("sourceTx"):
            proof_phase(manifest)
        tx = setup.step("revocation", "pilot", "DemoSafe", "revokeOperator(address,address,address)",
                        safes["pilot"], registry, operator)["hash"]
        require(tx, "Missing executed Safe transaction hash")
        proof_phase(manifest, "--source-tx", tx)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--broadcast", action="store_true", help="submit transactions to the four configured testnets")
    parser.add_argument("--prepare-only", action="store_true", help="stop after enrollment and funding")
    parser.add_argument("--state-dir", type=Path, default=ROOT / "broadcast" / "offboard-setup")
    parser.add_argument("--router-wei", type=int, default=2 * 10**17, help="lREACT wei for the router (default 0.2)")
    parser.add_argument("--adapter-wei", type=int, default=10**15, help="test ETH wei per adapter (default 0.001)")
    parser.add_argument("--operator-wei", type=int, default=5 * 10**14, help="test ETH wei per operator chain (0.0005)")
    try:
        prepare(parser.parse_args())
    except (RuntimeError, ValueError, KeyError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"Setup stopped: {exc}")
