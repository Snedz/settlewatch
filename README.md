# SettleWatch

> **Status: LIVE on Reactive Lasna + Ethereum Sepolia (Sat 2026-12-05, ~3:22-3:27 PM ET).** Both paths ran for real with
> real reactive transactions and callbacks: **Matched** and **Exception**. Addresses, transaction hashes and Reactscan links are in
> [Live deployments](#live-deployments-lasna-testnet) and in `deployments/lasna-sepolia.json` / `deployments/lasna-sepolia-exception.json`.
> The demo *video* (`demo/settlewatch-demo-sim.mp4`) is still the captions-only local simulation and is labelled as such; the on-chain
> proof is the live run below. The original BUIDL was submitted before the live run existed; the live run was completed after that.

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
Or watch `demo/settlewatch-demo-sim.mp4` (captions only, ~1:47). The live Lasna run is the same script with `DEPLOYER_KEY_FILE` set (below); its real addresses and tx hashes are in [Live deployments](#live-deployments-lasna-testnet).

## Against the judging criteria
* **Execution:** a live Lasna run (Matched and Exception) with real reactive executions and callbacks, links below; the local sim stays as the no-keys judge path.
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

## Live deployments (Lasna testnet)
Run on Sat 2026-12-05 by `script/settlewatch.sh all` from one testnet-only deployer `0x35866A6E446249F72557698f2e979750FDa08AEd` (public address; the key never leaves a local file). Origin and destination chain: Ethereum Sepolia (11155111); reactive contract on Reactive Lasna (5318007).

### Run 1: Matched (100 sUSD in, 100 sUSD out)
| What | Address / transaction |
|---|---|
| SettleWatchReactive (Lasna) | [`0x3cE1FB3C55Cd7DF25E7E0157De171efc0b2ca2f4`](https://lasna.reactscan.net/address/0x3cE1FB3C55Cd7DF25E7E0157De171efc0b2ca2f4) ([Reactscan](https://lasna.reactscan.net/address/0x3cE1FB3C55Cd7DF25E7E0157De171efc0b2ca2f4)) |
| SettlementRegistry (Sepolia, destination) | [`0x984345B67Cc3b5c23E44DDa3933298c8a54a7aC7`](https://sepolia.etherscan.io/address/0x984345B67Cc3b5c23E44DDa3933298c8a54a7aC7) |
| DemoToken / DemoEscrow (Sepolia) | [`0xbCD250D57e6b5e7c8D2f1DF166995D9bFFcF7d4f`](https://sepolia.etherscan.io/address/0xbCD250D57e6b5e7c8D2f1DF166995D9bFFcF7d4f) / [`0xdBDA2D3F947fA92718871A09738F889216B341b7`](https://sepolia.etherscan.io/address/0xdBDA2D3F947fA92718871A09738F889216B341b7) |
| Lasna: setDestination, watch (2 subscriptions) | [`0xb5c4d8a1…f5ccf6`](https://lasna.reactscan.net/tx/0xb5c4d8a10e3d2960ea526c78065e9579cc27e54277356567e5f554c242f5ccf6), [`0xb3a9edec…75a15a`](https://lasna.reactscan.net/tx/0xb3a9edec1cda890606b9eaf23eb673ac6f3c88d5c84550e96906008f8f75a15a) |
| Leg 1 (payer -> escrow, Sepolia) | [`0x70e6d9bd…bf2968`](https://sepolia.etherscan.io/tx/0x70e6d9bd692a3ab0abe93ecdd0cd05332608ea7c186150c9efc3d47923bf2968) |
| Leg 2 (escrow -> payee, Sepolia) | [`0x9f668b5e…9749e7`](https://sepolia.etherscan.io/tx/0x9f668b5eac882a849f29922c9d86acb8ed2035efbf64d44018fce6fd1c9749e7) |
| **Reactive execution on leg 1** (Lasna) | [`0x1f1a9161…d007ca`](https://lasna.reactscan.net/tx/0x1f1a916152b668ad56c4f2e8faeac54344217fccb3556bdf777df38422d007ca) |
| **Reactive execution on leg 2, emitted the callback** (Lasna) | [`0xd40aa9fa…8e8009`](https://lasna.reactscan.net/tx/0xd40aa9fa5b7451664306999546edb7947fe669471711c67d0b5b158ed98e8009) |
| **Callback delivered** (Sepolia, via the callback proxy `0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4`; registry state = 1, Matched) | [`0x40695190…41cc29`](https://sepolia.etherscan.io/tx/0x406951907198e2505c9fccb30a79d31b73cba7bf4f83736c87f5705ad941cc29) |

### Run 2: Exception (100 sUSD in, 99 sUSD out)
| What | Address / transaction |
|---|---|
| SettleWatchReactive (Lasna) | [`0xdBDA2D3F947fA92718871A09738F889216B341b7`](https://lasna.reactscan.net/address/0xdBDA2D3F947fA92718871A09738F889216B341b7) ([Reactscan](https://lasna.reactscan.net/address/0xdBDA2D3F947fA92718871A09738F889216B341b7)) |
| SettlementRegistry (Sepolia, destination) | [`0x24Ddd23FF66d0AB96D7E6B86D7b853E297b15050`](https://sepolia.etherscan.io/address/0x24Ddd23FF66d0AB96D7E6B86D7b853E297b15050) |
| DemoToken / DemoEscrow (Sepolia) | [`0x8619883dd836b0AD93C0CA79E6482427a838a224`](https://sepolia.etherscan.io/address/0x8619883dd836b0AD93C0CA79E6482427a838a224) / [`0x1cC7DBe44A5ecA1Fc3888e112F7d1E35EC33458e`](https://sepolia.etherscan.io/address/0x1cC7DBe44A5ecA1Fc3888e112F7d1E35EC33458e) |
| Lasna: setDestination, watch | [`0xa90bf743…b36077`](https://lasna.reactscan.net/tx/0xa90bf743f9c9e4997a34e916eea91e84e46603cc2d61d27340632788a0b36077), [`0x83b732cf…82df2b`](https://lasna.reactscan.net/tx/0x83b732cfd3724f035075d835f48950bc95568b74bc01315bc54f8abfe782df2b) |
| Leg 1 / Leg 2 (Sepolia) | [`0x59d756a7…9b9218`](https://sepolia.etherscan.io/tx/0x59d756a792c67f89c704ae557b2cbc5276a0c6eb1d43e9b73546f5b1cd9b9218) / [`0x72080936…0f0de8`](https://sepolia.etherscan.io/tx/0x72080936da50bb98ec939f3a42f3b8866dd15d7207d6007274218e75f20f0de8) |
| **Reactive execution on leg 1** (Lasna) | [`0x174939ba…3c6a73`](https://lasna.reactscan.net/tx/0x174939ba24cf7cf0f08e12a390273b8125f36384cd5c04dcf3410faad13c6a73) |
| **Reactive execution on leg 2, emitted the callback** (Lasna) | [`0x8b83b33b…8c7e62`](https://lasna.reactscan.net/tx/0x8b83b33ba68ef1ee2f939110ae241fcc39896411d7f6939773e6f25b438c7e62) |
| **Callback delivered** (Sepolia; registry state = 2, Exception) | [`0xbead8547…c16579`](https://sepolia.etherscan.io/tx/0xbead85477a109949d1ba621e3526d9cfbb5ba1b93cb7deac3590a8e1b0c16579) |

How to check: open the Reactscan link for either reactive contract, tabs *Reactive executions* (two, the second shows one callback) and *Subscriptions* (two). On Etherscan, the callback transaction is sent by the Reactive callback sender to the callback proxy and emits the registry's `Matched` / `Exception` event. About 15-21 seconds elapsed from leg 2 to the verdict being observable in each run (measured by the script's polling).

## Deploy + demo on Lasna (testnet, free)
Needs: Foundry >= 1.10, `jq`, a testnet-only deployer key in a file with ~0.05 Sepolia ETH (the whole live run above, faucet plus both deployments, used about 0.03) (any Sepolia faucet).
```
DEPLOYER_KEY_FILE=/path/to/keyfile ./script/settlewatch.sh all      # fund lREACT via the faucet contract, deploy, run the demo
DEPLOYER_KEY_FILE=... LEG2_AMOUNT=99000000 ./script/settlewatch.sh demo   # (fresh deploy) shows the Exception path
```
The key is read only from the file, imported into a throwaway keystore under `/tmp/cxt`, and never printed or stored in the repo.
Public addresses and tx hashes land in `deployments/lasna-sepolia*.json`. The script retries on public-RPC nonce races (`nonce too low`, `replacement transaction underpriced`) and waits for the nonce to settle between transactions.

Local simulation (no testnet): `anvil --port 18545 --chain-id 11155111 &` then `MODE=sim ./script/settlewatch.sh all`.
The sim mocks the Reactive system contract and plays the relayer in `script/sim_relay.py`; it proves the wiring, not the network.

## Limits (honest)
* One settlement per watcher; deploy another watcher for the next one.
* With `payer == address(0)` anyone can send dust to the escrow first and force an Exception. Pin the payer in real use.
* `windowBlocks` is in origin blocks (Sepolia ~12s). On Base Sepolia (200ms blocks) use a much larger window.
* Demo token has a public `mint`: testnet only.

## Demo video (captions only, local simulation)

`demo/settlewatch-demo-sim.mp4` (~1:47, under 3:00). Captions only, no voice or face. Every card is tagged as a local simulation (anvil + mocked Reactive system contract), not Lasna.
