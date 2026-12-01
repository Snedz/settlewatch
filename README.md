# SettleWatch: set-it-and-forget-it two-leg settlement matcher on Reactive Network

Reactive Smart Contract (`SettleWatchReactive`) watches ERC-20 `Transfer` logs on an origin chain: leg 1 payer->escrow,
leg 2 escrow->payee. Same amount within a block window => callback `settlementMatched` on the destination chain
(`SettlementRegistry`). Wrong amount, late, or out-of-order leg => `settlementException` (hold). No keeper, no cron.
Dual-use: this is the on-chain twin of 67's TwoLeg settlement-match logic (paper-trade/bridge reconciliation).

## Tests (7 pass)
    forge install --no-git Reactive-Network/reactive-lib foundry-rs/forge-std && forge test

## Deploy to Lasna testnet (founder wallet; free faucet: send SepETH to the Reactive faucet, 100 REACT per SepETH)
Follow Reactive-Network/reactive-smart-contract-demos basic demo env vars (ORIGIN/DESTINATION/REACTIVE RPCs, callback proxy).
1. `forge create` a test ERC-20 (any OZ ERC20) on origin chain (Sepolia).
2. `forge create src/SettlementRegistry.sol:SettlementRegistry --value 0.02ether --constructor-args $CALLBACK_PROXY`
3. `forge create src/SettleWatchReactive.sol:SettleWatchReactive --rpc-url $REACTIVE_RPC --value 0.1ether --constructor-args $ORIGIN_CHAIN_ID $DEST_CHAIN_ID $TOKEN $REGISTRY $ESCROW $PAYEE 50`
4. `cast send` token transfers payer->escrow then escrow->payee; record tx hashes + the registry's `SettlementMatched` event for the submission.
Not done: deployment, tx hashes, demo video (need funded testnet wallet + Snowden yes for public repo).
