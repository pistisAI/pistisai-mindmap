#!/usr/bin/env bash
# Capture the README screenshots from the invented record.
#
# Every URL carries ?demo=1, so the capture never reads a host's graph.json:
# the images show data/graph.sample.json and data/sources.sample.json only.
#
#   tool/screenshots.sh              # build + capture docs/*.png
#   PORT=8125 tool/screenshots.sh
#   OUT=/tmp/shots tool/screenshots.sh   # capture somewhere else
#   OUT=/tmp/shots tool/screenshots.sh --check
#                                    # capture, then fail naming both paths if
#                                    # a fresh render differs from docs/*.png
#                                    # (CI runs this; it is the drift check)
#
# The capture is deterministic: `&still=1` stops the graph's slow rotation, and
# tool/capture.py waits until two consecutive frames are identical before it
# writes the file. Measured: three consecutive captures of the graph view are
# byte-identical, and four of the people view.
#
# Requires: flutter, python3, chromium (or google-chrome-stable).
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${OUT:-docs}"
CHECK=0
for arg in "$@"; do [ "$arg" = "--check" ] && CHECK=1; done
PORT="${PORT:-8124}"
FLUTTER="${FLUTTER:-flutter}"
# capture.py drives Chrome over the DevTools Protocol and waits for the frame to
# stop changing; `chrome --screenshot` fires at a moment it does not control, and
# the graph view rotates and fades in, so the file it wrote varied run to run.

"$FLUTTER" build web --release --base-href /

python3 -m http.server "$PORT" --bind 127.0.0.1 --directory build/web >/dev/null 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT

for _ in $(seq 1 50); do
  curl -fsS "http://127.0.0.1:$PORT/" >/dev/null 2>&1 && break
  sleep 0.2
done

mkdir -p "$OUT"
BASE="http://127.0.0.1:$PORT/?demo=1&still=1"
SOURCE=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("https://example.com/demo/operations-notes", safe=""))')

shot() { # <file> <url> [height]
  python3 tool/capture.py "$2" "$OUT/$1" "${3:-950}" >/dev/null
  echo "wrote $OUT/$1"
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

if [ "$CHECK" = 1 ]; then
  python3 tool/screenshots_compare.py docs "$OUT"
fi
