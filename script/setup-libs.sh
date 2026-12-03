#!/usr/bin/env bash
# Fetch the two dependencies into lib/ (pinned). Needs git + network.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p lib
[ -d lib/forge-std ] || git clone --depth 1 https://github.com/foundry-rs/forge-std lib/forge-std
if [ ! -d lib/reactive-lib-omni/src ]; then
  T="$(mktemp -d)"; git clone https://github.com/Reactive-Network/reactive-lib-omni "$T/r"
  git -C "$T/r" checkout 3ade0dcf1d27e67e5783ef807e73a1b9e0c0cce8
  mkdir -p lib/reactive-lib-omni && cp -r "$T/r/src" lib/reactive-lib-omni/ && rm -rf "$T"
fi
echo "libs ready"
