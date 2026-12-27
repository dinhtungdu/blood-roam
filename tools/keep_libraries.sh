#!/usr/bin/env bash
# tools/keep_libraries.sh VERSION [COMMIT] keeps the libraries that plugins of a version of Roam's contract are built with, as they are in a commit.
# Do it when `VERSION` in roam/contract.blood grows: a plugin that comes from somewhere else can be made for any older version, and is built with those.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1 commit=${2:-HEAD}
[ "$(git show "$commit:roam/contract.blood" | sed -n 's/^pub const VERSION: u64 = //p')" = "$version" ] || { echo "$commit has another version" >&2; exit 1; }
mkdir -p libraries
git archive --format=tar "$commit" ai host roam | gzip -9n > "libraries/$version.tgz"
