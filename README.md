# SettleWatch

> **Status: SIMULATED, NOT DEPLOYED.** This entry has **no live Reactive Lasna / Ethereum Sepolia deployment** and
> **no on-chain transaction hashes**. Every address and hash in the demo video and in `deployments/sim-local.json` comes from
> a local simulator (anvil + a mocked Reactive system contract + `script/sim_relay.py` playing the relayer). It proves the
> contract wiring and the match rule, not the network. The live path is one command (below) once a funded testnet-only
> deployer key exists; we did not have one before the deadline.

**Set it and forget it: a two-leg settlement matcher on Reactive Omni.** Reactive Omni Buildathon entry, track *Set It and Forget It*. MIT.

You pay an escrow; later the escrow pays the payee. Someone has to check that the two amounts match, in the right
order, in time, and record the verdict. SettleWatch does that with a Reactive contract instead of a bot or cron job.

## The problem
A payment is two steps: the payer funds an escrow, later the escrow pays the payee. Somebody has to confirm the two amounts agree, the legs happened in the right order and in time, then record the verdict. Today that is a keeper bot, a cron job or a person, and when it fails, money sits in limbo or a mismatch goes unnoticed.

## Why Reactive is essential
The watching and the deciding both run inside one Reactive contract that subscribes to the ERC-20 `Transfer` logs of both legs, so there is no indexer, no funded bot and no server. On Omni (~1s blocks, instant finality) the verdict lands within seconds of leg 2. The destination registry only accepts callbacks delivered by the Reactive callback proxy **and** sent by our reactive contract, so a verdict cannot be forged. Remove Reactive and you are back to running a bot.

## Judge path (about 2 minutes, no keys, no funds)
```
git clone https://github.com/Snedz/settlewatch && cd settlewatch
./script/setup-libs.sh && forge test                # 24 tests incl. a fuzz of the match rule
anvil --port 18545 --chain-id 11155111 &
MODE=sim ./script/settlewatch.sh all                # full loop: leg 1 -> leg 2 -> react() -> callback -> Matched/Exception
```
Or watch `demo/settlewatch-demo-sim.mp4` (captions only, ~1:47). The live Lasna run is the same script with `DEPLOYER_KEY_FILE` set (below); a funded testnet deploy is in progress and this README and the BUIDL will be updated with real addresses and tx hashes when it lands.

## Against the judging criteria
* **Execution:** local simulated loop today (honestly labelled); live Lasna deploy script ready and being run.
* **Integration:** the reactive contract does the matching itself (two subscriptions, amount/order/window rule, `requestCallbackV_1_0`); it is the product, not a bolt-on.
* **Usefulness:** payment and escrow verification without a keeper.
* **Craft:** 24 tests with a fuzz test, `react()` never reverts, pinned library commit, one-command scripts, honest limits below.

```
origin chain (Ethereum Sepolia)             Reactive Lasna                   destination (Ethereum Sepolia)
 leg 1  payer  -> escrow   Transfer log ─┐
                                         ├─> SettleWatchReactive.react() ──callback──> SettlementRegistry
 leg 2  escrow -> payee    Transfer log ─┘     amount equal? in order? within window?     SettlementMatched  /  SettlementException(reason)
```

* `src/SettleWatchReactive.sol`: Reactive contract. Two subscriptions (leg 1 pinned to a payer, or any payer if `payer == address(0)`; leg 2 escrow->payee).
  Verdict is **Matched** only if amounts are equal, leg 2 is not before leg 1, and leg 2 lands within `windowBlocks` origin blocks.
  Otherwise **Exception** with a reason: `1` amount mismatch, `2` late, `3` out of order. Nothing is ever auto-released on a bad match.
  `react()` never reverts (reverts are still billed); noise, wrong chain/token, short data and duplicates are ignored. First leg 1 and first leg 2 win; one watcher = one settlement.
* `src/SettlementRegistry.sol`: destination record. Accepts a callback only from the Reactive callback proxy **and** only if the proxy-injected sender is our reactive contract. One-shot.
* `src/demo/*`: testnet-only demo token (public `mint`) and a tiny owner-release escrow, so the demo needs a single key.
* Deployment order is forced by the registry's immutable callback sender: reactive -> registry -> `setDestination` -> `watch`.

Built on [`reactive-lib-omni`](https://github.com/Reactive-Network/reactive-lib-omni) (commit `3ade0dc`) using `requestCallbackV_1_0`; patterns checked against the Reactive demos and other Omni entries.

## Run the tests (24, includes a fuzz of the match rule)
```
git clone https://github.com/Snedz/settlewatch && cd settlewatch
./script/setup-libs.sh      # forge-std + reactive-lib-omni (pinned)
forge test
```

## Deploy + demo on Lasna (testnet, free)
Needs: Foundry >= 1.10, `jq`, a testnet-only deployer key in a file with ~0.12 Sepolia ETH (any Sepolia faucet).
```
DEPLOYER_KEY_FILE=/path/to/keyfile ./script/settlewatch.sh all      # fund lREACT via the faucet contract, deploy, run the demo
DEPLOYER_KEY_FILE=... LEG2_AMOUNT=99000000 ./script/settlewatch.sh demo   # (fresh deploy) shows the Exception path
```
The key is read only from the file, imported into a throwaway keystore under `/tmp/cxt`, and never printed or stored in the repo.
Public addresses and tx hashes land in `deployments/lasna-sepolia.json`.

Local simulation (no testnet): `anvil --port 18545 --chain-id 11155111 &` then `MODE=sim ./script/settlewatch.sh all`.
The sim mocks the Reactive system contract and plays the relayer in `script/sim_relay.py`; it proves the wiring, not the network.

## Limits (honest)
* One settlement per watcher; deploy another watcher for the next one.
* With `payer == address(0)` anyone can send dust to the escrow first and force an Exception. Pin the payer in real use.
* `windowBlocks` is in origin blocks (Sepolia ~12s). On Base Sepolia (200ms blocks) use a much larger window.
* Demo token has a public `mint`: testnet only.

## Demo video (captions only, local simulation)

`demo/settlewatch-demo-sim.mp4` (~1:47, under 3:00). Captions only, no voice or face. Every card is tagged as a local simulation (anvil + mocked Reactive system contract), not Lasna.
