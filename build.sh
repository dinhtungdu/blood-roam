#!/usr/bin/env bash
# Builds Roam and its built-in plugins into bin/. Options such as --dev go to every build.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p bin/page bin/side
for p in agent plugin keys server; do blood build "$p.main" "$@" -o "bin/$p"; done
blood build launch.main "$@" -o bin/roam
# What Roam and its plugins promise to other plugins. A change needs a new version, and each version is kept in the source.
bin/plugin contract roam/contract roam
blood build codemode.sandbox.main "$@" -o bin/codemode
for d in plugins/*/page; do
  name=$(basename "$(dirname "$d")")
  blood build "${name//-/_}.page" "$@" --target wasm32-unknown-unknown --emit cdylib -o "bin/page/$name.wasm"
done
for f in bin/page/*.wasm; do
  # A plugin that is gone from the source goes last, so a running Roam never misses the others.
  [ -d "plugins/$(basename "$f" .wasm)/page" ] || rm "$f"
done
# All of them in one file, for the first visit of a browser. They have much code in common, so Brotli makes a quarter of it, with a window that is large enough. It is only there when this computer has it.
hard=11; [[ " $* " != *" --dev "* ]] || hard=9
{ sep=; printf '['; for f in bin/page/*.wasm; do printf '%s["%s",%d]' "$sep" "$(basename "$f" .wasm)" "$(wc -c < "$f")"; sep=,; done; printf ']\n'; cat bin/page/*.wasm; } > bin/page.new
gzip -9 -c bin/page.new > bin/page.pack.gz
if command -v brotli > /dev/null; then brotli -f -q "$hard" --lgwin=24 -o bin/page.pack.br bin/page.new; else rm -f bin/page.pack.br; fi
mv bin/page.new bin/page.pack
for d in plugins/*/server; do
  [ -d "$d" ] || continue
  name=$(basename "$(dirname "$d")")
  blood build "${name//-/_}.server.main" "$@" -o "bin/$name.new"
  "bin/$name.new" about > "bin/$name.about"
  bin/plugin contract "plugins/$name/contract" "bin/$name.about"
  mv "bin/$name.about" "bin/side/$name.about"
  mv "bin/$name.new" "bin/side/$name"
done
for f in bin/side/*.about; do
  [ -d "plugins/$(basename "$f" .about)/server" ] || rm -f "$f" "${f%.about}"
done
