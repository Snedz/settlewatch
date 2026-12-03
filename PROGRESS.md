# PROGRESS — SettleWatch (Reactive Omni Buildathon, closes Sat Dec 5 3:00 PM ET; target submit-ready Fri Dec 4 3 PM ET)
Spec-lock: SPEC_LOCK.md (Snowden yes relayed 2026-12-03 6:07 PM ET).

## Done (Dec 3, ~6:10–6:30 PM ET)
- R2 (research + port): found current entries and the Reactive demos use `reactive-lib-omni` (system `requestCallbackV_1_0`, `onlySystem`, callback sender immutable in registry); the R1 code used the deprecated old lib (`vm` flag, `Callback` event, `rvmIdOnly`). Ported both contracts; deploy order now reactive -> registry -> setDestination -> watch.
- R2: payer pin (stops dust-griefing), reason codes (1 amount, 2 late, 3 out of order), events (LegObserved/Resolved), `coverDebt`, `resend()` for a lost callback, never-revert `react()`.
- R3 (free-lane fresh-context review, opencode iceman-free): 8 findings; accepted: escrow==payee (+payer==payee) constructor guard, `resend()`, drop opaque `opCode` check (we don't depend on its semantics), payee-as-payer not leg 1, time-based script timeout. Declined: #5/#8 (data-length/topic0 guards are sufficient; subscriptions are exact-topic).
- Tests: 24 forge tests pass (incl. fuzz of match rule). Build output in /tmp/cxt/out.
- Scripts: script/settlewatch.sh (preflight|fund-lasna|deploy|demo|all; MODE=live|sim), script/sim_relay.py, script/setup-libs.sh, script/push-public.sh (NOT RUN).
- Local simulation run end-to-end (anvil + mocked system contract): Matched path and Exception path both verified on-chain in the sim.
- Demo video (captions only): video/settlewatch-demo-sim.mp4 (~1:47), regenerate with live data via `python3 video/make_video.py OUT.mp4 --live deployments/lasna-sepolia.json`.
- Submission pack: SUBMISSION.md (fields + description + placeholders).

## NOT done / waiting on founder
1. Lasna deploy: needs funded testnet deployer KEY FILE path (>= 0.12 Sepolia ETH). No wallet created; no key present anywhere for this project.
2. Public repo push under Snedz: ready as `./script/push-public.sh` (gh is logged in as Snedz). Needs explicit go.
3. DoraHacks hackathon registration + submit (founder login). Video upload (unlisted link).
4. After deploy: rerun video with --live, fill SUBMISSION.md placeholders (addresses, tx hashes, reactscan react tx).

## Risks
- Live Lasna behaviour (gas, receipts, callback delivery) is untested; only the sim ran. If `forge create` on Lasna errors on gas/receipt, run `foundryup` (organisers' tip) and retry.
- `deployments/sim-local.json` addresses are simulator-only: never submit them.
