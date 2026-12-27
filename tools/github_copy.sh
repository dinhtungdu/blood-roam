#!/usr/bin/env bash
# github_copy.sh FROM TO: copies the private repo's main branch to TO, a new folder, so it can go to GitHub.
# It puts the public email on the owner's commits and writes SHA-256 commit IDs, which the repo on GitHub uses.
# The same history gives the same IDs, so a push after it only adds commits.
set -euo pipefail
from=$(cd "$1" && pwd) to=$2
[ ! -e "$to" ] || { echo "$to is already there" >&2; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
git clone -q --no-local --single-branch --branch main "$from" "$work/copy"
FILTER_BRANCH_SQUELCH_WARNING=1 git -C "$work/copy" filter-branch -f --env-filter '
case $GIT_AUTHOR_EMAIL in amp@ampcode.com) ;; *) export GIT_AUTHOR_EMAIL=dinhtungdu@gmail.com ;; esac
case $GIT_COMMITTER_EMAIL in amp@ampcode.com) ;; *) export GIT_COMMITTER_EMAIL=dinhtungdu@gmail.com ;; esac' -- main > /dev/null
git init -q --object-format=sha256 -b main "$to"
git -C "$work/copy" fast-export --reencode=no main | git -C "$to" fast-import --quiet
git -C "$to" reset -q --hard main
git -C "$to" remote add origin https://github.com/dinhtungdu/blood-roam.git
