#!/usr/bin/env bash
# SettleWatch deploy + demo driver.
#   MODE=live  -> Ethereum Sepolia (origin+destination) + Reactive Lasna testnet. Needs a FUNDED deployer key FILE.
#   MODE=sim   -> local anvil, mocked system contract + python relayer (for the demo video before Lasna is live).
# The key is only ever read from the file named by DEPLOYER_KEY_FILE, imported into a throwaway keystore under
# /tmp/cxt, never printed, never written to the repo. Subcommands: preflight | fund-lasna | deploy | demo | all
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:$HOME/.foundry/bin"
export FOUNDRY_OUT="${FOUNDRY_OUT:-/tmp/cxt/out}" FOUNDRY_CACHE_PATH="${FOUNDRY_CACHE_PATH:-/tmp/cxt/cache}"
MODE="${MODE:-live}"
CMD="${1:-all}"

ORIGIN_CHAIN_ID="${ORIGIN_CHAIN_ID:-11155111}"                         # Ethereum Sepolia: origin AND destination
PROXY="${CALLBACK_PROXY:-0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4}"  # Sepolia callback proxy (dev.reactive.network/origins-and-destinations)
SEPOLIA_FAUCET="0x9b9BB25f1A81078C544C829c5EB7822d747Cf434"             # send SepETH here, get 100 lREACT per ETH
WINDOW_BLOCKS="${WINDOW_BLOCKS:-50}"                                    # origin blocks (Sepolia ~12s => ~10 min)
AMOUNT="${AMOUNT:-100000000}"                                           # 100 sUSD (6 decimals)
LEG2_AMOUNT="${LEG2_AMOUNT:-$AMOUNT}"                                   # set differently to demo an exception
REACTIVE_FUND="${REACTIVE_FUND:-0.2ether}"                              # lREACT sent into the reactive contract (pays per-reaction debt)
REGISTRY_FUND="${REGISTRY_FUND:-0.005ether}"                             # SepETH sent into the registry (pays callback gas)
FAUCET_ETH="${FAUCET_ETH:-0.02ether}"                                   # SepETH sent to the faucet => 2 lREACT
if [ "$MODE" = live ]; then
  ORIGIN_RPC="${ORIGIN_RPC:-https://ethereum-sepolia-rpc.publicnode.com}"
  REACTIVE_RPC="${REACTIVE_RPC:-https://lasna-rpc.rnk.dev/}"; REACTIVE_CHAIN_ID=5318007
  OUT="${OUT_FILE:-deployments/lasna-sepolia.json}"
else
  ORIGIN_RPC="${ORIGIN_RPC:-http://127.0.0.1:18545}"; REACTIVE_RPC="$ORIGIN_RPC"; REACTIVE_CHAIN_ID="$ORIGIN_CHAIN_ID"
  PROXY="${CALLBACK_PROXY:-0x00000000000000000000000000000000000000cB}"
  OUT="deployments/sim-local.json"
fi

TMP="" ; AUTH=()
cleanup() { if [ -n "$TMP" ]; then rm -rf "$TMP"; fi; return 0; }; trap cleanup EXIT
setup_auth() {
  if [ "$MODE" = sim ]; then
    FROM="$(cast rpc --rpc-url "$ORIGIN_RPC" eth_accounts | jq -r '.[0]')"; AUTH=(--unlocked --from "$FROM"); return
  fi
  : "${DEPLOYER_KEY_FILE:?needs a funded testnet deployer key FILE (path) from Snowden; never paste the key}"
  [ -r "$DEPLOYER_KEY_FILE" ] || { echo "DEPLOYER_KEY_FILE not readable" >&2; exit 2; }
  mkdir -p /tmp/cxt; TMP="$(mktemp -d /tmp/cxt/ks.XXXXXX)"; chmod 700 "$TMP"
  head -c 24 /dev/urandom | base64 > "$TMP/pw"; chmod 600 "$TMP/pw"
  cast wallet import dep --keystore-dir "$TMP" --private-key "$(tr -d '[:space:]' < "$DEPLOYER_KEY_FILE")" --unsafe-password "$(cat "$TMP/pw")" >/dev/null
  AUTH=(--keystore "$TMP/dep" --password-file "$TMP/pw")
  FROM="$(cast wallet address --keystore "$TMP/dep" --password-file "$TMP/pw")"
}
# Public RPCs sit behind load balancers: a node may not have seen our previous tx yet ("nonce too low",
# "replacement transaction underpriced", "already known"). Wait until latest nonce == pending nonce, retry on those errors.
nonce_settle() {
  [ "$MODE" = live ] || return 0
  local i; for i in $(seq 1 40); do
    [ "$(cast nonce --rpc-url "$1" --block latest "$FROM")" = "$(cast nonce --rpc-url "$1" --block pending "$FROM")" ] && return 0; sleep 3
  done; return 0
}
retry_tx() {   # retry_tx <rpc> <cmd...>
  local rpc=$1 out rc i; shift
  for i in 1 2 3 4 5 6; do
    nonce_settle "$rpc"; sleep "${TX_GAP_SECONDS:-4}"
    if out="$("$@" 2>/tmp/cxt/err.$$)"; then rm -f /tmp/cxt/err.$$; printf '%s\n' "$out"; return 0; fi
    rc=$?
    if grep -qiE "nonce too low|underpriced|already known|timed out|connection|502|503|429" /tmp/cxt/err.$$; then echo "retry $i: $(head -c 120 /tmp/cxt/err.$$)" >&2; sleep 8; continue; fi
    cat /tmp/cxt/err.$$ >&2; rm -f /tmp/cxt/err.$$; return "$rc"
  done; rm -f /tmp/cxt/err.$$; return 1
}
send()   { local rpc=$1; shift; retry_tx "$rpc" cast send --json --rpc-url "$rpc" "${AUTH[@]}" "$@"; }
create() { local rpc=$1; shift; retry_tx "$rpc" forge create --json --broadcast --rpc-url "$rpc" "${AUTH[@]}" "$@"; }
jset()   { local k=$1 v=$2; [ -f "$OUT" ] || echo '{}' > "$OUT"; jq --arg k "$k" --arg v "$v" '.[$k]=$v' "$OUT" > "$OUT.tmp" && mv "$OUT.tmp" "$OUT"; }
jget()   { jq -r --arg k "$1" '.[$k] // empty' "$OUT"; }

preflight() {
  setup_auth
  [ "$(cast chain-id --rpc-url "$ORIGIN_RPC")" = "$ORIGIN_CHAIN_ID" ] || { echo "origin chain id mismatch" >&2; exit 2; }
  [ "$(cast chain-id --rpc-url "$REACTIVE_RPC")" = "$REACTIVE_CHAIN_ID" ] || { echo "reactive chain id mismatch" >&2; exit 2; }
  local eth react; eth="$(cast balance --ether --rpc-url "$ORIGIN_RPC" "$FROM")"; react="$(cast balance --ether --rpc-url "$REACTIVE_RPC" "$FROM")"
  echo "deployer (public address): $FROM"; echo "origin balance: $eth ETH   reactive balance: $react REACT"
  if [ "$MODE" = live ]; then
    python3 -c "import sys; sys.exit(0 if float('$eth')>=float('${MIN_ETH:-0.04}') else 1)" || { echo "NEED >= ${MIN_ETH:-0.04} Sepolia ETH on $FROM (free faucet); stopping" >&2; exit 3; }
  fi
  mkdir -p deployments; jset deployer "$FROM"; jset mode "$MODE"
}
fund_lasna() {
  setup_auth
  local react; react="$(cast balance --ether --rpc-url "$REACTIVE_RPC" "$FROM")"
  if python3 -c "import sys; sys.exit(0 if float('$react')>=0.5 else 1)"; then echo "already has $react lREACT"; return; fi
  [ "$MODE" = live ] || { echo "sim: nothing to fund"; return; }
  send "$ORIGIN_RPC" "$SEPOLIA_FAUCET" "request(address)" "$FROM" --value "$FAUCET_ETH" | jq -r '"faucet tx: "+.transactionHash'
  for _ in $(seq 1 60); do
    react="$(cast balance --ether --rpc-url "$REACTIVE_RPC" "$FROM")"; python3 -c "import sys; sys.exit(0 if float('$react')>=0.5 else 1)" && { echo "lREACT: $react"; return; }; sleep 10
  done; echo "lREACT not received yet" >&2; exit 4
}
sim_prepare() {   # sim only: put the mock system contract at 0x8888...8888 and fund the fake proxy
  local code; code="$(forge inspect test/mocks/MockSystemContract.sol:MockSystemContract deployedBytecode)"
  cast rpc --rpc-url "$ORIGIN_RPC" anvil_setCode 0x8888888888888888888888888888888888888888 "$code" >/dev/null
}
deploy() {
  preflight; mkdir -p deployments
  forge build >/dev/null
  [ "$MODE" = sim ] && sim_prepare
  local PAYEE_ADDR="${PAYEE:-0x000000000000000000000000000000000000bEEF}" PAYER_ADDR="${PAYER:-$FROM}" j   # PAYER=0x0000000000000000000000000000000000000000 => any payer
  echo "1/7 DemoToken (origin)";  j="$(create "$ORIGIN_RPC" src/demo/DemoToken.sol:DemoToken)";   jset token "$(jq -r .deployedTo <<<"$j")"; jset token_tx "$(jq -r .transactionHash <<<"$j")"
  echo "2/7 DemoEscrow (origin)"; j="$(create "$ORIGIN_RPC" src/demo/DemoEscrow.sol:DemoEscrow)"; jset escrow "$(jq -r .deployedTo <<<"$j")"; jset escrow_tx "$(jq -r .transactionHash <<<"$j")"
  jset payee "$PAYEE_ADDR"; jset payer "$PAYER_ADDR"
  echo "3/7 SettleWatchReactive (reactive network)"
  j="$(create "$REACTIVE_RPC" src/SettleWatchReactive.sol:SettleWatchReactive --value "$REACTIVE_FUND" --constructor-args "$ORIGIN_CHAIN_ID" "$ORIGIN_CHAIN_ID" "$(jget token)" "$PAYER_ADDR" "$(jget escrow)" "$PAYEE_ADDR" "$WINDOW_BLOCKS")"
  jset reactive "$(jq -r .deployedTo <<<"$j")"; jset reactive_tx "$(jq -r .transactionHash <<<"$j")"
  echo "4/7 SettlementRegistry (destination)"
  j="$(create "$ORIGIN_RPC" src/SettlementRegistry.sol:SettlementRegistry --value "$REGISTRY_FUND" --constructor-args "$PROXY" "$(jget reactive)")"
  jset registry "$(jq -r .deployedTo <<<"$j")"; jset registry_tx "$(jq -r .transactionHash <<<"$j")"; jset callback_proxy "$PROXY"
  echo "5/7 setDestination"; send "$REACTIVE_RPC" "$(jget reactive)" "setDestination(address)" "$(jget registry)" | jq -r '.transactionHash' | while read -r h; do jset setDestination_tx "$h"; done
  echo "6/7 watch (two subscriptions)"; send "$REACTIVE_RPC" "$(jget reactive)" "watch()" | jq -r '.transactionHash' | while read -r h; do jset watch_tx "$h"; done
  echo "7/7 mint demo tokens"; send "$ORIGIN_RPC" "$(jget token)" "mint(address,uint256)" "$FROM" "$AMOUNT" | jq -r '.transactionHash' | while read -r h; do jset mint_tx "$h"; done
  echo "deployed. public addresses in $OUT"; jq 'del(.deployer)' "$OUT" | jq -r 'to_entries[] | select(.key|test("_tx$")|not) | "\(.key): \(.value)"'
}
demo() {
  setup_auth
  local token escrow payee reg; token="$(jget token)"; escrow="$(jget escrow)"; payee="$(jget payee)"; reg="$(jget registry)"
  echo "leg 1: payer -> escrow ($AMOUNT)"; local j1 j2; j1="$(send "$ORIGIN_RPC" "$token" "transfer(address,uint256)" "$escrow" "$AMOUNT")"
  jset leg1_tx "$(jq -r .transactionHash <<<"$j1")"; jset leg1_block "$(jq -r .blockNumber <<<"$j1" | xargs printf '%d')"
  sleep "${LEG_GAP_SECONDS:-15}"
  echo "leg 2: escrow -> payee ($LEG2_AMOUNT)"; j2="$(send "$ORIGIN_RPC" "$escrow" "release(address,address,uint256)" "$token" "$payee" "$LEG2_AMOUNT")"
  jset leg2_tx "$(jq -r .transactionHash <<<"$j2")"; jset leg2_block "$(jq -r .blockNumber <<<"$j2" | xargs printf '%d')"
  [ "$MODE" = sim ] && python3 script/sim_relay.py "$ORIGIN_RPC" "$(jget reactive)" "$token" "$reg" "$PROXY" "$ORIGIN_CHAIN_ID"
  echo "waiting for the callback on the destination chain..."
  local t0; t0="$(date +%s)"
  local deadline=$(( t0 + ${CALLBACK_TIMEOUT_SECONDS:-900} ))
  while [ "$(date +%s)" -lt "$deadline" ]; do
    st="$(cast call --rpc-url "$ORIGIN_RPC" "$reg" 'state()(uint8)')"
    if [ "$st" != 0 ]; then
      local ev; ev="$(cast logs --json --rpc-url "$ORIGIN_RPC" --from-block "$(jget leg1_block)" --address "$reg" 2>/dev/null | jq -c '.[0]')"
      jset callback_tx "$(jq -r .transactionHash <<<"$ev")"; jset registry_state "$st"
      jset loop_seconds_leg2_to_callback_observed "$(( $(date +%s) - t0 ))"
      echo "registry state=$st (1=Matched 2=Exception) callback tx: $(jget callback_tx)"; return
    fi; sleep 5
  done; echo "no callback within ${CALLBACK_TIMEOUT_SECONDS:-900}s: check reactive balance (coverDebt), subscriptions, or call resend() on the reactive contract" >&2; exit 5
}
case "$CMD" in
  preflight) preflight ;; fund-lasna) fund_lasna ;; deploy) fund_lasna; deploy ;; demo) demo ;;
  all) fund_lasna; deploy; demo ;;
  *) echo "usage: [MODE=live|sim] DEPLOYER_KEY_FILE=<path> $0 preflight|fund-lasna|deploy|demo|all" >&2; exit 1 ;;
esac
