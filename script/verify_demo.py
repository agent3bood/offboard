#!/usr/bin/env python3
"""Replay an Offboard evidence manifest using public receipts and historical state."""

import argparse
from dataclasses import dataclass
from functools import lru_cache
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
from urllib import error, request
from urllib.parse import urlsplit


class EvidenceError(RuntimeError):
    pass


def require(condition, message):
    if not condition:
        raise EvidenceError(message)


def fixed_hex(value, size, label):
    require(isinstance(value, str) and re.fullmatch(rf"0x[0-9a-fA-F]{{{2 * size}}}", value),
            f"Invalid {label}: expected {size} bytes of hex")
    return value.lower()


def word(value):
    number = int(value, 16) if isinstance(value, str) else value
    require(0 <= number < 2**256, "Value is outside the ABI uint256 range")
    return f"0x{number:064x}"


def cast(*args):
    try:
        result = subprocess.run(["cast", *args], capture_output=True, text=True, timeout=15)
    except FileNotFoundError as exc:
        raise EvidenceError("Install Foundry's cast to hash and decode Ethereum ABI values") from exc
    require(result.returncode == 0, f"cast {args[0]} failed")
    return result.stdout.strip()


@lru_cache(maxsize=128)
def keccak(text_or_hex):
    return cast("keccak", text_or_hex)


def calldata(signature, *args):
    return keccak(signature)[:10] + "".join(word(arg)[2:] for arg in args)


@dataclass(frozen=True)
class Network:
    name: str
    chain_id: int
    env: str
    default_url: str
    explorer: str

    @property
    def url(self):
        return os.environ.get(self.env) or self.default_url

    def rpc(self, method, *params):
        body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
        query = request.Request(self.url, data=body, headers={"Content-Type": "application/json",
                                                             "User-Agent": "Offboard-demo/1"})
        for attempt in range(4):
            try:
                with request.urlopen(query, timeout=20) as response:
                    reply = json.load(response)
                break
            except (error.URLError, TimeoutError, OSError, ValueError) as exc:
                status = getattr(exc, "code", None)
                transient = status is None or status in (408, 429, 500, 502, 503, 504)
                if not transient or method == "eth_sendRawTransaction" or attempt == 3:
                    raise EvidenceError(f"{self.name}: {method} unavailable ({status or type(exc).__name__}) "
                                        f"on {self.env}") from exc
                time.sleep(2 ** attempt)
        require("result" in reply, f"{self.name}: {method} returned an RPC error "
                f"({reply.get('error', {}).get('code', 'unknown')}); check {self.env} and historical RPC access")
        return reply["result"]

    def receipt(self, tx_hash):
        tx_hash = fixed_hex(tx_hash, 32, f"{self.name} transaction hash")
        receipt = self.rpc("eth_getTransactionReceipt", tx_hash)
        require(receipt and receipt["transactionHash"].lower() == tx_hash, f"{self.name}: missing receipt {tx_hash}")
        return receipt

    def read(self, contract, signature, *args, block):
        data = calldata(signature, *args)
        raw = self.rpc("eth_call", {"to": contract, "data": data}, block)
        return int(fixed_hex(raw, 32, f"{self.name} {signature} result"), 16)

    def link(self, tx_hash):
        if urlsplit(self.url).hostname in ("localhost", "127.0.0.1", "::1"):
            return f"{tx_hash} (local RPC)"
        return f"https://{self.explorer}/tx/{tx_hash}"


NETWORKS = {
    "pilot": Network("Ethereum Sepolia", 11155111, "SOURCE_RPC",
                     "https://gateway.tenderly.co/public/sepolia", "sepolia.etherscan.io"),
    "lasna": Network("Reactive Lasna", 5318007, "LASNA_RPC", "https://lasna-rpc.rnk.dev", "lasna.reactscan.net"),
    "base": Network("Base Sepolia", 84532, "BASE_RPC", "https://sepolia.base.org", "sepolia.basescan.org"),
    "unichain": Network("Unichain Sepolia", 1301, "UNI_RPC", "https://sepolia.unichain.org", "sepolia.uniscan.xyz"),
}
DESTINATIONS = ("base", "unichain")
VAULTS = (*DESTINATIONS, "pilot")
SYSTEM = "0x8888888888888888888888888888888888888888"
CALLBACK_PROXIES = {
    "base": "0x476F44b11F5C942c58f4c8E3d0300E5710743585",
    "unichain": "0x775c9B990ADe401060B78D0e98684eEf8d2466C1",
}


def event(receipt, emitter, signature, *topics, data=None, required=True):
    expected = [keccak(signature), *[word(topic) for topic in topics]]
    matches = [entry for entry in receipt["logs"]
               if entry["address"].lower() == emitter.lower()
               and [topic.lower() for topic in entry["topics"]] == expected
               and (data is None or entry["data"].lower() == data)]
    if not matches and not required:
        return None
    require(len(matches) == 1, f"Expected one {signature} from {emitter} in {receipt['transactionHash']}")
    return matches[0]


def source_removal_id(manifest, source_receipt):
    registry = manifest["registry"]
    log = event(source_receipt, registry, "RoleRevoked(bytes32,address,address)", keccak("CAP_OPERATOR"),
                manifest["operator"], manifest["sourceSafe"], data="0x")
    fields = (NETWORKS["pilot"].chain_id, registry, source_receipt["transactionHash"], log["logIndex"])
    return keccak("0x" + "".join(word(field)[2:] for field in fields))


def check_source(manifest, receipt):
    safe = fixed_hex(manifest["sourceSafe"], 20, "source Safe")
    if manifest.get("sourceTx"):
        require(receipt["transactionHash"].lower() == manifest["sourceTx"].lower(), "Wrong source transaction")
    require(int(receipt["status"], 16) == 1, "Safe execution transaction reverted")
    require(any(log["address"].lower() == safe and log["topics"]
                and log["topics"][0].lower() == keccak("ExecutionSuccess(bytes32,uint256)")
                for log in receipt["logs"]), "Source receipt has no ExecutionSuccess from the Safe")
    return source_removal_id(manifest, receipt)


def callback_records(reaction_hash):
    """Return published Lasna callback records, which may be empty until validators report delivery."""
    raw = NETWORKS["lasna"].rpc("eth_call", {"to": SYSTEM,
                                "data": calldata("getCallbacks(uint256)", reaction_hash)}, "latest")
    records, = json.loads(cast("abi-decode", "--json", "f()((uint256,address,uint256,uint256,uint256,bytes)[])", raw))
    return [[int(height), router.lower(), int(index), int(chain), int(tx_hash), err.lower()]
            for height, router, index, chain, tx_hash, err in records]


def callback_envelope(chain_id, adapter, gas_limit, payload):
    """Canonical calldata body shared by Omni's CallbackRequest event and deliverCallback call."""
    config = cast("abi-encode", "f((uint256,address,uint64,bytes))",
                  f"({chain_id},{adapter},{gas_limit},{payload})")
    return cast("abi-encode", "f(uint8,bytes)", "0", config)


def check_delivery(name, router, adapter, request_receipt, callback_hash, removal, operator, records):
    net = NETWORKS[name]
    tx_number = int(callback_hash, 16)
    reported = [record for record in records if record[3] == net.chain_id or record[4] == tx_number]
    if reported:
        require(all(sender == router and dst == net.chain_id and tx == tx_number and err == "0x"
                    for _, sender, _, dst, tx, err in reported),
                f"{net.name}: validator record conflicts with the submitted callback")
        return "Lasna validator record confirmed"

    # Validators may never post getCallbacks records for an otherwise successful delivery.
    # Match the *system* request with the actual official proxy call; Omni replaces only
    # the reserved first argument of the application payload when forwarding it.
    gas = NETWORKS["lasna"].read(router, "CALLBACK_GAS_LIMIT()", block="latest")
    signature = "applyRemoval(address,bytes32,address)"
    original = callback_envelope(net.chain_id, adapter, gas, calldata(signature, 0, removal, operator))
    event(request_receipt, SYSTEM, "CallbackRequest(uint256,address,address,uint8,bytes)",
          net.chain_id, router, adapter, data=original)
    forwarded = callback_envelope(net.chain_id, adapter, gas, calldata(signature, router, removal, operator))
    tx = net.rpc("eth_getTransactionByHash", callback_hash)
    require(tx and tx.get("hash", "").lower() == callback_hash.lower() and tx.get("to")
            and tx["to"].lower() == CALLBACK_PROXIES[name].lower() and int(tx["value"], 16) == 0
            and tx["input"].lower() == keccak("deliverCallback(uint8,bytes)")[:10] + forwarded[2:],
            f"{net.name}: destination proxy call does not match the Lasna callback request")
    return "Lasna system request and destination proxy call matched; validator record unavailable"


def position(receipt):
    return (int(receipt["blockNumber"], 16), int(receipt["transactionIndex"], 16))


def cap_attempt(net, tx_hash, vault, operator, cap, success):
    receipt = net.receipt(tx_hash)
    tx = net.rpc("eth_getTransactionByHash", tx_hash)
    require(tx and tx["to"] and tx["to"].lower() == vault and tx["from"].lower() == operator
            and tx["input"].lower() == calldata("setDepositCap(uint256)", cap) and int(tx["value"], 16) == 0,
            f"{net.name}: {tx_hash} is not the operator's setDepositCap({cap}) call")
    require(int(receipt["status"], 16) == int(success), f"{net.name}: unexpected transaction status for {tx_hash}")
    if success:
        event(receipt, vault, "DepositCapChanged(address,uint256)", operator, data=word(cap))
    else:
        require(int(receipt["gasUsed"], 16) < int(tx["gas"], 16), f"{net.name}: failed attempt exhausted its gas")
    return receipt


def check_module(name, row, router, removal, before, callback, after):
    net = NETWORKS[name]
    safe = fixed_hex(row["safe"], 20, "destination Safe")
    module = fixed_hex(row["adapter"], 20, "Safe module")
    vault = row["vault"].lower()
    old = net.receipt(row["previousUseTx"])
    deploy = net.receipt(row["moduleDeployTx"])
    enable = net.receipt(row["enableTx"])
    require(all(int(tx["status"], 16) == 1 for tx in (old, deploy, enable))
            and position(old) < position(deploy) < position(enable) < position(before)
            and (old["to"] or "").lower() == vault and (deploy["contractAddress"] or "").lower() == module
            and (enable["to"] or "").lower() == safe, f"{net.name}: invalid module setup history")
    event(enable, safe, "EnabledModule(address)", module, data="0x")
    event(callback, safe, "ExecutionFromModuleSuccess(address)", module, data="0x")
    block = callback["blockNumber"]
    role = keccak("CAP_OPERATOR")
    admin_role = net.read(vault, "getRoleAdmin(bytes32)", role, block=enable["blockNumber"])
    require(net.read(safe, "isModuleEnabled(address)", module, block=block) == 1
            and net.read(safe, "getThreshold()", block=enable["blockNumber"]) == 2
            and net.read(vault, "hasRole(bytes32,address)", admin_role, safe, block=enable["blockNumber"]) == 1
            and net.read(module, "processed(bytes32)", removal, block=block) == 1,
            f"{net.name}: module enrollment, permissions or processing mismatch")
    for getter, value in (("safe()", safe), ("vault()", vault), ("role()", role),
                          ("_CALLBACK_SENDER()", router), ("_SERVICE_PROVIDER()", CALLBACK_PROXIES[name])):
        require(net.read(module, getter, block=block) == int(value, 16), f"{net.name}: wrong module {getter}")
    for height in (old["blockNumber"], enable["blockNumber"], block, after["blockNumber"]):
        code = net.rpc("eth_getCode", vault, height)
        require(code != "0x" and keccak(code) == fixed_hex(row["vaultCodeHash"], 32, "vault code hash"),
                f"{net.name}: vault runtime code changed")
    print(f"{net.name}: existing vault code verified; Safe executed its enabled module\n"
          f"  Enroll    {net.link(row['enableTx'])}")
    return safe


def verify(manifest):
    require(manifest.get("deliveryMode", "adapter") in ("adapter", "safe-module"), "Unknown delivery mode")
    operator = fixed_hex(manifest["operator"], 20, "operator")
    fixed_hex(manifest["sourceSafe"], 20, "source Safe")
    fixed_hex(manifest["registry"], 20, "registry")
    router = fixed_hex(manifest["router"], 20, "router")
    for key in ("sourceTx", "reactionTx"):
        fixed_hex(manifest[key], 32, key)
    for name in VAULTS:
        row = manifest["vaults"][name]
        fixed_hex(row["vault"], 20, f"{name} vault")
        for key in ("beforeTx", "afterTx"):
            fixed_hex(row[key], 32, f"{name} {key}")
        if name in DESTINATIONS:
            fixed_hex(row["adapter"], 20, f"{name} adapter")
            fixed_hex(row["callbackTx"], 32, f"{name} callback")
            if "requestTx" in row:
                fixed_hex(row["requestTx"], 32, f"{name} callback request")
    for net in NETWORKS.values():
        require(int(net.rpc("eth_chainId"), 16) == net.chain_id, f"{net.name}: wrong network on {net.env}")

    origin = NETWORKS["pilot"]
    source = origin.receipt(manifest["sourceTx"])
    removal = check_source(manifest, source)
    if manifest.get("deliveryMode") == "safe-module":
        require(origin.read(manifest["sourceSafe"], "getThreshold()", block=source["blockNumber"]) == 2,
                "Source Safe threshold mismatch")
    print(f"Safe revoked CAP_OPERATOR for {operator}\n  {origin.link(source['transactionHash'])}")

    lasna = NETWORKS["lasna"]
    reaction = lasna.receipt(manifest["reactionTx"])
    require(int(reaction["status"], 16) == 1, "Lasna reaction reverted")
    event(reaction, router, "RemovalRecorded(bytes32,address)", removal, operator)
    records_by_request = {}
    print(f"Lasna recorded removal {removal}\n  {lasna.link(reaction['transactionHash'])}")

    for name in VAULTS:
        net = NETWORKS[name]
        row = manifest["vaults"][name]
        vault = row["vault"].lower()
        before = cap_attempt(net, row["beforeTx"], vault, operator, 100, True)
        cap = 100 if name in DESTINATIONS else 200
        after = cap_attempt(net, row["afterTx"], vault, operator, 200, name == "pilot")
        marker = source
        if name in DESTINATIONS:
            adapter = row["adapter"].lower()
            request_hash = row.get("requestTx", reaction["transactionHash"]).lower()
            retried = request_hash != reaction["transactionHash"].lower()
            request_event = "RemovalRequested(bytes32,uint256,address)"
            initial = event(reaction, router, request_event, removal, net.chain_id, adapter, required=not retried)
            if not initial:
                event(reaction, router, "RequestFailed(bytes32,uint256,bytes)", removal, net.chain_id)
            if retried:
                retry = lasna.receipt(request_hash)
                require(int(retry["status"], 16) == 1 and position(retry) > position(reaction),
                        f"{net.name}: expected a successful retry after the original reaction")
                event(retry, router, request_event, removal, net.chain_id, adapter)
            if request_hash not in records_by_request:
                records_by_request[request_hash] = callback_records(request_hash)
            marker = net.receipt(row["callbackTx"])
            require(int(marker["status"], 16) == 1, f"{net.name}: callback transaction reverted")
            delivery = check_delivery(name, router, adapter, retry if retried else reaction, row["callbackTx"],
                                      removal, operator, records_by_request[request_hash])
            event(marker, adapter, "RemovalApplied(bytes32,address)", removal, operator)
            sender = adapter
            if manifest.get("deliveryMode") == "safe-module":
                sender = check_module(name, row, router, removal, before, marker, after)
            event(marker, vault, "RoleRevoked(bytes32,address,address)", keccak("CAP_OPERATOR"), operator, sender)
            require(net.read(vault, "hasRole(bytes32,address)", keccak("CAP_OPERATOR"), operator,
                             block=marker["blockNumber"]) == 0, f"{net.name}: membership still active at callback")
        else:
            require(net.read(vault, "enrollable()", block=after["blockNumber"]) == 0,
                    "Pilot vault can enroll; this is not the exempt control")

        require(position(before) < position(marker) < position(after), f"{net.name}: receipts are out of order")
        require(net.read(vault, "hasRole(bytes32,address)", keccak("CAP_OPERATOR"), operator,
                         block=after["blockNumber"]) == int(name == "pilot"), f"{net.name}: unexpected final role")
        require(net.read(vault, "depositCap()", block=after["blockNumber"]) == cap, f"{net.name}: wrong final cap")
        result = "accepted (exempt)" if name == "pilot" else "rejected"
        print(f"{net.name}: 100 accepted, 200 {result}, final cap {cap}\n  Before    {net.link(row['beforeTx'])}")
        if name in DESTINATIONS:
            if retried:
                print(f"  Retry     {lasna.link(request_hash)}")
            print(f"  Callback  {net.link(row['callbackTx'])}")
            print(f"  Delivery  {delivery}")
        print(f"  After     {net.link(row['afterTx'])}")
    print("Verified one Safe revocation, two enforced removals and one exempt vault.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="Public JSON manifest from the completed demo")
    args = parser.parse_args()
    try:
        verify(json.loads(args.manifest.read_text()))
    except (EvidenceError, KeyError, TypeError, ValueError, OSError, subprocess.TimeoutExpired) as exc:
        print(f"Evidence verification failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
