#!/usr/bin/env bash
# Builds Roam and its built-in plugins into bin/. Options such as --dev go to every build.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p bin/page
for p in agent plugin keys server; do blood build "$p.main" "$@" -o "bin/$p"; done
for d in plugins/*/page; do
  name=$(basename "$(dirname "$d")")
  blood build "$name.page" "$@" --target wasm32-unknown-unknown --emit cdylib -o "bin/page/$name.wasm"
done
for f in bin/page/*.wasm; do
  # A plugin that is gone from the source goes last, so a running Roam never misses the others.
  [ -d "plugins/$(basename "$f" .wasm)/page" ] || rm "$f"
done
