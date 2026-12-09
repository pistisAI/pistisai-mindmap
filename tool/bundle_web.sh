#!/usr/bin/env bash
# Build the web bundle and place it beside the desktop binary as `webapp/`, which
# is where the in-app server looks for it.
#
#   tool/bundle_web.sh                 # build web, copy to build/linux/.../bundle
#   tool/bundle_web.sh build/web       # copy an existing build
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="${FLUTTER_BIN:-$HOME/.hermes/tools/flutter/bin}:$PATH"

SRC="${1:-build/web}"
if [ ! -f "$SRC/index.html" ]; then
  echo "building web into $SRC"
  flutter build web --release --base-href /
fi

copy_to() {
  [ -d "$1" ] || return 0
  rm -rf "$1/webapp"
  cp -r "$SRC" "$1/webapp"
  echo "webapp -> $1/webapp"
}

copy_to build/linux/x64/release/bundle
copy_to build/windows/x64/runner/Release
copy_to build/macos/Build/Products/Release/*.app/Contents/MacOS
