# DoraHacks submission pack — Reactive Omni Buildathon (SettleWatch)
Page: https://dorahacks.io/hackathon/reactive-omni-buildathon/detail  ·  closes **Sat Dec 5, 2026 3:00 PM ET** (20:00 UTC)
Status: DRAFT. Placeholders in [BRACKETS] are filled after the Lasna deploy / repo publish. Nothing submitted.

## Required by the organisers (blog, Dec 2)
- [ ] Public open-source repo (built during the event; ours: first commit Dec 1, 2026)
- [ ] Deployed contract addresses on Reactive mainnet or Lasna
- [ ] Tx hashes for the full loop: origin event -> reactive tx -> callback
- [ ] Demo video under 3 minutes (ours: ~1:50, captions only)
- Auto-check 1: repo public + built during event + working reactive contract. Auto-check 2: every address/hash verified on-chain (so NO simulator addresses may be submitted).

## Fields
**Track:** Set It and Forget It   (not entered: Every Second Counts, Reactive Meets AI; no AI component, so none claimed)
**Project name:** SettleWatch
**Tagline (one line):** A Reactive contract that watches a two-leg ERC-20 settlement and records Matched or Exception on its own, with no bot or cron.
**Category / tags:** DeFi, payments, automation, Reactive Network, Omni, Lasna
**Repo:** [https://github.com/Snedz/settlewatch]   (public, MIT, account Snedz)
**Demo video:** [unlisted video link, < 3 min]   local file: `video/settlewatch-demo-*.mp4`
**Networks:** Origin + destination: Ethereum Sepolia (11155111), callback proxy `0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4`. Reactive: Lasna (5318007).

**Deployed contracts (fill from `deployments/lasna-sepolia.json`):**
| Contract | Chain | Address |
|---|---|---|
| SettleWatchReactive | Reactive Lasna | [reactive] |
| SettlementRegistry | Ethereum Sepolia | [registry] |
| DemoToken (sUSD) / DemoEscrow | Ethereum Sepolia | [token] / [escrow] |

**Full-loop tx hashes:** leg 1 [leg1_tx] -> leg 2 [leg2_tx] -> reactive tx on Lasna [reactive react tx, from reactscan] -> callback [callback_tx] (registry event `SettlementMatched`).
Measured leg-2-to-callback time: [seconds] (not claimed as a latency benchmark; not an Every Second Counts entry).

## Description (paste)
**The problem.** Settlement is a two-step chore: someone pays an escrow, later the escrow pays the payee. A person or bot must check that the two amounts agree, that the legs happened in the right order and in time, then record the result. Miss it and money sits in limbo or a mismatch goes unnoticed.

**What SettleWatch does.** A Reactive contract subscribes to the ERC-20 `Transfer` logs of both legs on the origin chain: payer -> escrow, and escrow -> payee. When both have happened it decides on its own. Same amount, right order, inside a block window: it requests a callback, `settlementMatched`, on the destination chain. Anything else (different amount, too late, leg 2 before leg 1) requests `settlementException` with a reason code (1 amount, 2 late, 3 out of order). A bad match never auto-releases anything; it is flagged for a human. You deploy it once and forget it: no keeper, no server, no cron.

**Why Reactive matters here.** The watching and the deciding both happen on Reactive Omni. Without it you would run an off-chain indexer plus a funded bot. The destination registry accepts only callbacks that come through the Reactive callback proxy AND carry our reactive contract as the sender, so nobody can fake a verdict.

**Safety choices.** Leg 1 can be pinned to a payer so strangers cannot send dust to the escrow to poison the match. `react()` never reverts (reverts are still billed); noise, wrong chain or token, malformed data and duplicates are ignored. One watcher tracks one settlement, first legs win. The registry is one-shot.

**Quality.** 19 Foundry tests including a fuzz test of the match rule (matched iff equal amount, in order, within window). One-command deploy and demo script; a local simulator for dry runs. Built on `reactive-lib-omni` (pinned commit) with `requestCallbackV_1_0`.

**Honest limits.** One settlement per watcher. With `payer = 0x0` any payer is accepted (griefable). Demo token has a public mint: testnet only. Window is in origin blocks (Sepolia ~12 s).

**What's next.** Multi-settlement registry keyed by order id, timeout refunds via cron subscription, and a small status page that reads the registry events.

**Built during the event.** Contracts first committed Dec 1, 2026; ported to the Omni library, hardened and tested Dec 3 (within Nov 5 – Dec 5).

## Founder-only / external steps (see PROGRESS.md for the ordered list)
1. DoraHacks account + registration for the hackathon (sign-in is the founder's).
2. Fund a testnet deployer and give a key FILE path (never the key in chat).
3. Approve and run `script/push-public.sh` (makes the repo public under Snedz).
4. Upload the demo video (unlisted is enough) and paste the link.
5. Press Submit on DoraHacks.
