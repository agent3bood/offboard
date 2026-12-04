#!/usr/bin/env python3
"""Run the Offboard testnet demo against an enrolled deployment. See docs/DEPLOYMENT.md."""

import argparse
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.dont_write_bytecode = True
from verify_demo import NETWORKS, callback_records, calldata, check_source, keccak, verify, word
from verify_demo import cap_attempt as verify_cap_attempt


ROOT = Path(__file__).resolve().parents[1]
VAULTS = ("base", "unichain", "pilot")
ADDRESS = re.compile(r"0x[0-9a-fA-F]{40}")
HASH = re.compile(r"0x[0-9a-fA-F]{64}")
ZERO = "0x" + "00" * 20
CALLBACK_PROXIES = {
    "base": "0x476F44b11F5C942c58f4c8E3d0300E5710743585",
    "unichain": "0x775c9B990ADe401060B78D0e98684eEf8d2466C1",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def cast(*args, env=None):
    result = subprocess.run(["cast", *args], text=True, stdout=subprocess.PIPE,
                            env=env, check=True)
    return result.stdout.strip()


def persist(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as tmp:
        json.dump(data, tmp, indent=2)
        tmp.write("\n")
        tmp.flush()
        os.fsync(tmp.fileno())
    os.replace(tmp.name, path)


def load_manifest(path):
    if path.exists():
        manifest = json.loads(path.read_text())
    else:
        fields = {"operator": "OPERATOR", "sourceSafe": "SOURCE_SAFE",
                  "registry": "REGISTRY", "router": "ROUTER"}
        manifest = {key: os.getenv(var) for key, var in fields.items()}
        manifest["vaults"] = {}
        for key, prefix in (("base", "BASE"), ("unichain", "UNI"), ("pilot", "PILOT")):
            target = {"vault": os.getenv(prefix + "_VAULT")}
            if key != "pilot":
                target["adapter"] = os.getenv(prefix + "_ADAPTER")
            manifest["vaults"][key] = target
    addresses = {key: manifest.get(key) for key in ("operator", "sourceSafe", "registry", "router")}
    for key in VAULTS:
        route = manifest["vaults"][key]
        addresses[key + " vault"] = route.get("vault")
        if key != "pilot":
            addresses[key + " adapter"] = route.get("adapter")
    missing = [key for key, addr in addresses.items()
               if not ADDRESS.fullmatch(addr or "") or addr.lower() == ZERO]
    require(not missing, "Missing or invalid addresses: " + ", ".join(missing))
    require(manifest["operator"].lower() != manifest["sourceSafe"].lower(),
            "The demo operator must be distinct from the source Safe")
    return manifest


def call(key, contract, signature, *args):
    data = calldata(signature, *args)
    return NETWORKS[key].rpc("eth_call", {"to": contract, "data": data}, "latest")


def check_deployment(m, role):
    for key, chain in NETWORKS.items():
        require(int(chain.rpc("eth_chainId"), 16) == chain.chain_id, f"Wrong RPC network for {key}")
    router = m["router"]
    require(int(call("lasna", router, "active()"), 16) == 1, "Lasna router is inactive")
    for field in ("sourceSafe", "sourceRegistry"):
        expected = m["registry" if field == "sourceRegistry" else field]
        require(call("lasna", router, field + "()").lower() == word(expected).lower(),
                "Lasna router does not match " + field)
    require(int(call("pilot", m["sourceSafe"], "getThreshold()"), 16) > 0,
            "Source Safe is not initialized")
    for key in VAULTS:
        route = m["vaults"][key]
        adapter = route.get("adapter") if key != "pilot" else ZERO
        require(call(key, route["vault"], "adapter()").lower() == word(adapter).lower(),
                f"{key} vault adapter differs from deployment")
        require(int(call(key, route["vault"], "enrollable()"), 16) == int(key != "pilot"),
                f"{key} vault has the wrong enrollment policy")
        if key != "pilot":
            require(call("lasna", router, key + "Adapter()").lower() == word(adapter).lower(),
                    f"Lasna router has a different {key} route")
            for sig, addr in (("vault()", route["vault"]), ("_CALLBACK_SENDER()", router),
                              ("_SERVICE_PROVIDER()", CALLBACK_PROXIES[key])):
                require(call(key, adapter, sig).lower() == word(addr).lower(),
                        f"{key} adapter mismatch for {sig}")
        if not route.get("beforeTx"):
            require(int(call(key, route["vault"], "hasRole(bytes32,address)", role, m["operator"]), 16),
                    f"Grant the cap role on {key} before starting")
    if not all(route.get("beforeTx") for route in m["vaults"].values()):
        require(int(call("pilot", m["registry"], "hasRole(bytes32,address)", role, m["operator"]), 16),
                "Grant the source registry cap role before starting")


def wallet(m):
    account = os.getenv("OPERATOR_ACCOUNT")
    keystore = os.getenv("OPERATOR_KEYSTORE")
    require(bool(account) != bool(keystore), "Set exactly one of OPERATOR_ACCOUNT or OPERATOR_KEYSTORE")
    options = ["--account", account] if account else ["--keystore", keystore]
    if os.getenv("OPERATOR_PASSWORD_FILE"):
        options.extend(["--password-file", os.environ["OPERATOR_PASSWORD_FILE"]])
    require(cast("wallet", "address", *options).lower() == m["operator"].lower(),
            "Operator keystore does not match the manifest")
    return options


def wait_receipt(chain, tx_hash, deadline):
    while True:
        receipt = chain.rpc("eth_getTransactionReceipt", tx_hash)
        if receipt is not None:
            return receipt
        require(time.monotonic() < deadline, f"Receipt pending for {chain.link(tx_hash)}. Rerun to resume.")
        time.sleep(3)


def deadline_after(seconds):
    return time.monotonic() + seconds if seconds else float("inf")


def cap_attempt(key, amount, m, path, signed_path, options, timeout):
    """Journal the signed bytes locally before submission so restarts cannot send a new nonce."""
    chain = NETWORKS[key]
    route = m["vaults"][key]
    field = "beforeTx" if amount == 100 else "afterTx"
    vault = route["vault"]
    tx_hash = route.get(field)
    pending = json.loads(signed_path.read_text()) if signed_path.exists() else None
    applies = pending and pending["key"] == key and pending["field"] == field
    if not tx_hash and not applies:
        require(not pending, "Another transaction is pending in the runner journal")
        env = dict(os.environ, ETH_RPC_URL=chain.url)
        raw = cast("mktx", vault, "setDepositCap(uint256)", str(amount),
                   "--chain", str(chain.chain_id), "--from", m["operator"], "--value", "0",
                   "--gas-limit", "150000", *options, env=env)
        require(re.fullmatch(r"0x(?:[0-9a-fA-F]{2})+", raw), "cast returned invalid signed transaction")
        pending = {"key": key, "field": field, "hash": keccak(raw), "raw": raw}
        persist(signed_path, pending)
        applies = True
    if applies:
        require(not tx_hash or tx_hash == pending["hash"], "Journal and manifest transaction hashes differ")
        tx_hash = route[field] = pending["hash"]
        persist(path, m)
        if not chain.rpc("eth_getTransactionByHash", tx_hash):
            # Re-submit identical signed bytes if the previous process stopped before/after broadcast.
            try:
                observed = chain.rpc("eth_sendRawTransaction", pending["raw"])
            except RuntimeError:
                if not chain.rpc("eth_getTransactionByHash", tx_hash):
                    raise
            else:
                require(observed.lower() == tx_hash.lower(), "RPC returned a different transaction hash")
    wait_receipt(chain, tx_hash, deadline_after(timeout))
    expected = amount == 100 or key == "pilot"
    verify_cap_attempt(chain, tx_hash, vault.lower(), m["operator"].lower(), amount, expected)
    if applies:
        signed_path.unlink()
    action = "accepted" if expected else "rejected"
    print(f"{chain.name}  •  cap {amount} {action}  •  {chain.link(tx_hash)}", flush=True)


def capture_callbacks(m, path, removal_id, timeout):
    """Discover independently mined events. Persist the hashes so the replay needs no log scans."""
    targets = {"lasna": (m, "reactionTx", m["router"], "RemovalRecorded(bytes32,address)")}
    for key in ("base", "unichain"):
        route = m["vaults"][key]
        targets[key] = (route, "callbackTx", route["adapter"], "RemovalApplied(bytes32,address)")
    cursors = dict(m["startBlocks"])
    deadline = deadline_after(timeout)
    topics = {sig: [keccak(sig), removal_id, word(m["operator"])] for _, _, _, sig in targets.values()}
    while any(not record.get(field) for record, field, _, _ in targets.values()):
        for key, (record, field, contract, signature) in targets.items():
            if record.get(field):
                continue
            chain = NETWORKS[key]
            tip = int(chain.rpc("eth_blockNumber"), 16)
            while cursors[key] <= tip:
                end = min(tip, cursors[key] + 499)
                logs = chain.rpc("eth_getLogs", {"address": contract, "topics": topics[signature],
                                 "fromBlock": hex(cursors[key]), "toBlock": hex(end)})
                hits = [item for item in logs if not item.get("removed", False)]
                if hits:
                    record[field] = hits[0]["transactionHash"]
                    persist(path, m)
                    print(f"{chain.name}  •  {signature.split('(')[0]}  •  {chain.link(record[field])}", flush=True)
                    break
                cursors[key] = end + 1
            # Re-scan the tip on the next poll in case the indexer lagged or a block changed.
            if not record.get(field):
                cursors[key] = max(m["startBlocks"][key], min(cursors[key], tip - 10))
        waiting = [key for key, (record, field, _, _) in targets.items() if not record.get(field)]
        if waiting:
            require(time.monotonic() < deadline, "Still waiting on " + ", ".join(waiting) +
                    ". Inspect Reactscan, then rerun the same command to resume.")
            time.sleep(4)


def wait_reported(m, timeout):
    """Reactscan's callback hashes may arrive after the destination transactions are mined."""
    deadline = deadline_after(timeout)
    expected = {}
    for key in ("base", "unichain"):
        route = m["vaults"][key]
        request = route.get("requestTx") or m["reactionTx"]
        expected.setdefault(request, set()).add((NETWORKS[key].chain_id, int(route["callbackTx"], 16)))
    while True:
        for request in list(expected):
            confirmed = {(dst, tx) for _, sender, _, dst, tx, err in callback_records(request)
                         if err == "0x" and sender == m["router"].lower()}
            if expected[request] <= confirmed:
                del expected[request]
        if not expected:
            return
        require(time.monotonic() < deadline, "Destinations mined; waiting for Lasna to report both callback hashes. "
                "Rerun the same command to resume.")
        time.sleep(4)


def run(args):
    require(args.timeout >= 0, "--timeout must be 0 or a positive number")
    path = args.manifest.resolve()
    m = load_manifest(path)
    role = keccak("CAP_OPERATOR")
    check_deployment(m, role)
    if not args.broadcast:
        print("Preflight passed on all four testnets. Use --broadcast to run the operator transactions.")
        return
    options = wallet(m)
    local = ROOT / "broadcast" / "offboard" / hashlib.sha256(str(path).encode()).hexdigest()[:24]
    local.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (local / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        # Another process may have finished a step between preflight and lock acquisition.
        m = load_manifest(path)
        if "startBlocks" not in m:
            m["startBlocks"] = {key: int(NETWORKS[key].rpc("eth_blockNumber"), 16)
                                for key in ("lasna", "base", "unichain")}
        persist(path, m)
        for key in VAULTS:
            cap_attempt(key, 100, m, path, local / "signed.json", options, args.timeout)
        if not (args.source_tx or m.get("sourceTx")):
            print("\nAll three caps are 100. Execute this zero-value call from the Ethereum Sepolia Safe.")
            print(f"Safe     {m['sourceSafe']}\nRegistry {m['registry']}")
            print("Calldata", calldata("revokeRole(bytes32,address)", role, m["operator"]))
            print("Resume with --broadcast --source-tx <executed on-chain Safe transaction hash>.")
            return
        source_tx = args.source_tx or m["sourceTx"]
        require(HASH.fullmatch(source_tx), "Invalid Safe transaction hash")
        require(not m.get("sourceTx") or m["sourceTx"].lower() == source_tx.lower(),
                "The manifest already identifies another source transaction")
        chain = NETWORKS["pilot"]
        receipt = wait_receipt(chain, source_tx, deadline_after(args.timeout))
        source_manifest = dict(m, sourceTx=source_tx)
        removal_id = check_source(source_manifest, receipt)
        m["sourceTx"] = source_tx
        persist(path, m)
        print(f"Safe revoked CAP_OPERATOR  •  {chain.link(source_tx)}", flush=True)
        capture_callbacks(m, path, removal_id, args.timeout)
        for entry in args.retry_tx:
            key, _, tx_hash = entry.partition("=")
            require(key in ("base", "unichain") and HASH.fullmatch(tx_hash),
                    "--retry-tx expects base=0x... or unichain=0x...")
            m["vaults"][key]["requestTx"] = tx_hash
        persist(path, m)
        for key in VAULTS:
            route = m["vaults"][key]
            if not route.get("afterTx"):
                holds = int(call(key, route["vault"], "hasRole(bytes32,address)", role, m["operator"]), 16)
                require(holds == int(key == "pilot"), f"Unexpected operator membership on {key} after callbacks")
            cap_attempt(key, 200, m, path, local / "signed.json", options, args.timeout)
        wait_reported(m, args.timeout)
        verify(m)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="JSON evidence file, created from deployment env on first broadcast")
    parser.add_argument("--broadcast", action="store_true", help="sign and send real operator transactions on testnets")
    parser.add_argument("--source-tx", help="executed Ethereum Sepolia Safe revocation transaction hash")
    parser.add_argument("--retry-tx", action="append", default=[], help="Lasna recovery transaction, e.g. unichain=0x...")
    parser.add_argument("--timeout", type=int, default=300, help="seconds to wait for a receipt or callbacks (0 = unlimited)")
    try:
        run(parser.parse_args())
    except (ValueError, RuntimeError, OSError, KeyError, subprocess.CalledProcessError) as error:
        # Signing commands include only public inputs and keystore references. RPC URLs and signed bytes
        # are never included in our Python error messages.
        message = f"cast or verifier exited with status {error.returncode}" if isinstance(
            error, subprocess.CalledProcessError) else str(error)
        sys.exit(f"Demo stopped: {message}")
