#!/usr/bin/env bash
# NOT RUN. Publishes SettleWatch as a PUBLIC repo under the Snedz GitHub account. Run only after Snowden confirms.
# Pseudonym rule: this repo is Snedz, never 6ix9even. Review `git ls-files` first; no keys/outputs are tracked.
set -euo pipefail
cd "$(dirname "$0")/.."
OWNER="${GH_OWNER:-Snedz}"; REPO="${GH_REPO:-settlewatch}"
git ls-files | grep -E '(\.env|\.key|\.pem|sim-local)' && { echo "refusing: sensitive-looking file tracked" >&2; exit 1; } || true
gh auth status
gh repo create "$OWNER/$REPO" --public --source=. --remote=origin --description "SettleWatch: set-it-and-forget-it two-leg settlement matcher on Reactive Omni" --push
