#!/usr/bin/env bash
# Capture the README screenshots from the invented record.
#
# Every URL carries ?demo=1, so the capture never reads a host's graph.json:
# the images show data/graph.sample.json and data/sources.sample.json only.
#
#   tool/screenshots.sh            # build + capture docs/*.png
#   PORT=8125 tool/screenshots.sh
#
# Requires: flutter, python3, chromium (or google-chrome-stable).
set -euo pipefail
cd "$(dirname "$0")/.."

PORT="${PORT:-8124}"
FLUTTER="${FLUTTER:-flutter}"
CHROME="${CHROME:-$(command -v chromium || command -v google-chrome-stable || command -v google-chrome)}"
[ -n "$CHROME" ] || { echo "no chromium/chrome found" >&2; exit 1; }

"$FLUTTER" build web --release --base-href /

python3 -m http.server "$PORT" --bind 127.0.0.1 --directory build/web >/dev/null 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT

for _ in $(seq 1 50); do
  curl -fsS "http://127.0.0.1:$PORT/" >/dev/null 2>&1 && break
  sleep 0.2
done

mkdir -p docs
BASE="http://127.0.0.1:$PORT/?demo=1"
SOURCE=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("https://example.com/demo/operations-notes", safe=""))')

shot() { # <file> <url> [height]
  "$CHROME" --headless=new --disable-gpu --no-sandbox --hide-scrollbars \
    --window-size=1500,${3:-950} --virtual-time-budget=22000 \
    --screenshot="docs/$1" "$2" 2>/dev/null
  echo "wrote docs/$1"
}

# the map, both ways: cards for reading a section, the graph for seeing their shape
shot map.png "$BASE"
shot map-graph.png "$BASE&view=graph"
# people: cards, then the graph with one node expanded — the panel and its actions
shot people.png "$BASE&tab=people"
shot people-graph.png "$BASE&tab=people&view=graph&select=p0"
shot section.png "$BASE&section=1" 560
shot budget.png "$BASE&tab=budget" 1150
shot source.png "$BASE&section=1&source=$SOURCE"
