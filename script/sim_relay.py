#!/usr/bin/env python3
"""LOCAL SIMULATION ONLY. Plays the part of Reactive Network on a local anvil chain:
reads origin Transfer logs, delivers matching ones to react() as the system contract, then delivers the requested
callback to the registry as the callback proxy (injecting the reactive address as first argument).
usage: sim_relay.py RPC REACTIVE TOKEN REGISTRY PROXY CHAIN_ID"""
import json, subprocess, sys
rpc, reactive, token, registry, proxy, chain = sys.argv[1:7]
SYSTEM = "0x8888888888888888888888888888888888888888"
T0 = "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
def sh(*a): return subprocess.run(a, check=True, capture_output=True, text=True).stdout.strip()
def call(addr, sig): return sh("cast", "call", "--rpc-url", rpc, addr, sig).split()[0]
escrow, payee = call(reactive, "escrow()(address)").lower(), call(reactive, "payee()(address)").lower()
for a in (SYSTEM, proxy): sh("cast", "rpc", "--rpc-url", rpc, "anvil_impersonateAccount", a); sh("cast", "rpc", "--rpc-url", rpc, "anvil_setBalance", a, "0x56BC75E2D63100000")
logs = json.loads(sh("cast", "logs", "--json", "--rpc-url", rpc, "--from-block", "0", "--address", token, T0))
def addr_of(t): return "0x" + t[-40:].lower()
n = 0
for lg in logs:
    t = lg["topics"]; frm, to = addr_of(t[1]), addr_of(t[2])
    if not (to == escrow or (frm == escrow and to == payee)): continue   # what the two subscriptions would deliver
    rec = f'({chain},{token},{t[0]},{t[1]},{t[2]},0,{lg["data"]},{int(lg["blockNumber"],16)},3,{lg["blockHash"]},{lg["transactionHash"]},{int(lg["logIndex"],16)})'
    sh("cast", "send", "--unlocked", "--from", SYSTEM, "--rpc-url", rpc, reactive,
       "react((uint256,address,uint256,uint256,uint256,uint256,bytes,uint256,uint256,uint256,uint256,uint256))", rec)
    n += 1
    print(f"[sim-relay] delivered origin log tx {lg['transactionHash'][:12]}.. to react()")
count = int(call(SYSTEM, "callbackCount()(uint256)"))
if count:
    payload = call(SYSTEM, "lastPayload()(bytes)")
    body = payload[2:]; body = body[:8] + reactive[2:].lower().rjust(64, "0") + body[8 + 64:]   # inject reactive address
    sh("cast", "send", "--unlocked", "--from", proxy, "--rpc-url", rpc, registry, "--data", "0x" + body)
    print("[sim-relay] callback delivered to registry via callback proxy")
else:
    print("[sim-relay] no callback requested yet")
