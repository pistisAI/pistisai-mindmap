#!/usr/bin/env bash
# The live record is personal data and must never leave this machine inside the
# repository or a build. Two things are checked, both general:
#   1. data/graph.json (the live record) is not tracked by git.
#   2. Nothing but *.sample.json files sit in the bundled data directory.
#
# Usage: tool/check-no-live-record.sh [build-assets-dir ...]
# With no arguments it checks git only; pass build output dirs to check bundles.
#
# The repository is resolved from this script's own location, never from the
# caller's working directory — otherwise it audits whatever repo you happen to be
# standing in and returns a clean bill of health for the wrong tree.
set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
status=0

if git -C "$root" ls-files --error-unmatch data/graph.json >/dev/null 2>&1; then
  echo "::error::data/graph.json is tracked — the live record must stay untracked"
  status=1
fi
if git -C "$root" grep -q -I "data/graph.json" -- .gitignore >/dev/null 2>&1; then
  echo "ok: .gitignore excludes the live record"
else
  echo "::error::.gitignore no longer excludes data/graph.json"
  status=1
fi

for dir in "$@"; do
  [ -d "$dir" ] || continue
  bad=$(find "$dir" -type f ! -name '*.sample.json' | head -5)
  if [ -n "$bad" ]; then
    echo "::error::non-sample data in the bundle ($dir):"
    echo "$bad"
    status=1
  else
    echo "ok: $dir holds only sample records"
  fi
done

exit "$status"
