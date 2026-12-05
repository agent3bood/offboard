#!/usr/bin/env python3
"""Install Safe modules on the existing demo Safes and exercise their previously deployed vaults."""

import argparse
import fcntl
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from prepare_demo import Setup, credential, proof_phase
from run_demo import ROOT, VAULTS, persist, require
from verify_demo import DESTINATIONS, NETWORKS, keccak


def run(args):
    original = json.loads(args.original.read_text())
    safe = original["sourceSafe"]
    role = keccak("CAP_OPERATOR")
    deployer, deployer_key = credential("DEPLOYER")
    owner, owner_key = credential("COOWNER")
    operator, _ = credential("OPERATOR")
    require(len({deployer, owner, operator, original["operator"].lower()}) == 4,
            "Use a fresh operator and both original Safe owners")
    for key, net in NETWORKS.items():
        require(int(net.rpc("eth_chainId"), 16) == net.chain_id, f"Wrong RPC chain for {key}")
        if key == "lasna":
            continue
        vault = original["vaults"][key]["vault"]
        require(net.read(safe, "getThreshold()", block="latest") == 2 and
                all(net.read(safe, "isOwner(address)", who, block="latest") for who in (deployer, owner)),
                f"{key}: wrong Safe or signers")
        admin = net.read(vault, "getRoleAdmin(bytes32)", role, block="latest")
        require(net.read(vault, "hasRole(bytes32,address)", admin, safe, block="latest"),
                f"{key}: Safe lacks vault role administration")
    if not args.broadcast:
        print("Existing Safe permissions confirmed. Use --broadcast for the module demo.")
        return

    folder = args.state_dir.resolve()
    folder.mkdir(parents=True, exist_ok=True)
    manifest = folder / "run.json"
    with (folder / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        identity = {"safe": safe, "deployer": deployer, "coowner": owner, "operator": operator,
                    "original": {key: original["vaults"][key]["beforeTx"] for key in VAULTS}}
        ident = folder / "identity.json"
        if ident.exists():
            require(json.loads(ident.read_text()) == identity, "State directory belongs to another run")
        else:
            require(not manifest.exists(), "Choose an unused state directory")
            persist(ident, identity)
        setup = Setup(folder, deployer, owner, (deployer_key, owner_key))
        # The original router is permanently subscribed to its registry. An isolated source makes
        # the module's execution independently attributable, even with the original vault adapter bound.
        registry = setup.step("registry", "pilot", "Deploy", "deployRegistry(address)", safe)["value"]
        router = setup.step("router", "lasna", "Deploy", "deployRouter(address,address,address,uint256)",
                            registry, safe, deployer, 2 * 10**17)["value"]
        rows = {}
        for key in VAULTS:
            net = NETWORKS[key]
            old = original["vaults"][key]
            vault = old["vault"]
            row = rows[key] = {"vault": vault}
            if key in DESTINATIONS:
                proof = net.receipt(old["beforeTx"])
                require(proof["to"].lower() == vault.lower() and int(proof["status"], 16) == 1,
                        f"{key}: missing prior use of this vault")
                old_code = net.rpc("eth_getCode", vault, proof["blockNumber"])
                require(old_code != "0x" and old_code == net.rpc("eth_getCode", vault, "latest"),
                        f"{key}: deployed vault code differs from the original run")
                module = setup.step("module-" + key, key, "Deploy",
                                    "deployModule(uint256,address,address,bytes32,address,uint256)",
                                    net.chain_id, safe, vault, role, router, 10**15)
                enable = setup.step("enable-" + key, key, "DemoSafe",
                                    "enableOffboardModule(address,address,address,address)",
                                    safe, module["value"], vault, router)
                row.update(adapter=module["value"], safe=safe, previousUseTx=old["beforeTx"],
                           vaultCodeHash=keccak(old_code), moduleDeployTx=module["hash"], enableTx=enable["hash"])
            setup.step("gas-" + key, key, "Deploy", "fundDemoOperator(uint256,address,uint256)",
                       net.chain_id, operator, 5 * 10**14)
        height = int(NETWORKS["pilot"].rpc("eth_blockNumber"), 16)
        setup.step("activate", "lasna", "Deploy", "activateRouter(address,uint256,address,address)",
                   router, height, rows["base"]["adapter"], rows["unichain"]["adapter"])
        setup.step("grant-registry", "pilot", "DemoSafe", "grantOperator(address,address,address)",
                   safe, registry, operator)
        for key, row in rows.items():
            setup.step("grant-" + key, key, "DemoSafe", "grantOperator(address,address,address)",
                       safe, row["vault"], operator)
        if not manifest.exists():
            persist(manifest, {"deliveryMode": "safe-module", "sourceSafe": safe, "registry": registry,
                               "router": router, "operator": operator, "vaults": rows})
        if not json.loads(manifest.read_text()).get("sourceTx"):
            proof_phase(manifest)
        tx = setup.step("revocation", "pilot", "DemoSafe", "revokeOperator(address,address,address)",
                        safe, registry, operator)["hash"]
        proof_phase(manifest, "--source-tx", tx)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--broadcast", action="store_true")
    parser.add_argument("--original", type=Path, default=ROOT / "evidence" / "testnet-run.json")
    parser.add_argument("--state-dir", type=Path, default=ROOT / "broadcast" / "offboard-module")
    try:
        run(parser.parse_args())
    except (RuntimeError, ValueError, KeyError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"Module demo stopped: {exc}")
