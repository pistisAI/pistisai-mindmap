#!/usr/bin/env python3
"""Capture one screen, once it has stopped moving.

`chrome --screenshot` fires at a moment it does not control, and this app draws
a force layout and fades content in, so the same URL produced different frames
on different runs. This driver attaches to Chrome over the DevTools Protocol,
waits for the load event, then keeps asking for a frame until two consecutive
frames are identical — the moment the screen has settled — and writes that one.

    python3 tool/capture.py <url> <out.png> [height]

Requires: a chromium/chrome binary, python `websockets`.
"""

import asyncio
import base64
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from pathlib import Path

import websockets

WIDTH = 1500
SETTLE_ROUNDS = 3      # consecutive identical frames needed
SETTLE_INTERVAL = 0.4  # seconds between frames
SETTLE_TIMEOUT = 60.0  # give up waiting for a still frame after this


def chrome_path():
    for name in ("chromium", "google-chrome-stable", "google-chrome"):
        found = shutil.which(os.environ.get("CHROME") or name)
        if found:
            return found
    raise SystemExit("no chromium/chrome found")


def launch(profile_dir, log_path):
    port = 9222
    log = open(log_path, "wb")
    proc = subprocess.Popen(
        [
            chrome_path(),
            "--headless=new",
            "--disable-gpu",
            "--no-sandbox",
            "--hide-scrollbars",
            # A CI runner boots a bare profile: first-run and background traffic
            # can hold the debugging port shut for longer than a warm desktop.
            "--no-first-run",
            "--no-default-browser-check",
            "--disable-dev-shm-usage",
            "--disable-extensions",
            "--disable-background-networking",
            "--force-device-scale-factor=1",
            "--disable-lcd-text",
            "--force-color-profile=srgb",
            "--force-prefers-reduced-motion",
            "--deterministic-mode",
            f"--user-data-dir={profile_dir}",
            f"--remote-debugging-port={port}",
            "about:blank",
        ],
        stdout=subprocess.DEVNULL,
        stderr=log,
    )
    for _ in range(300):  # up to 30s: cold profiles are slow, CI ones slower
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/json/version", timeout=1):
                return proc, port
        except Exception:
            time.sleep(0.1)
    proc.kill()
    log.close()
    tail = ""
    try:
        tail = Path(log_path).read_text(errors="replace").strip()[-600:]
    except OSError:
        pass
    raise SystemExit(f"chrome did not open a debugging port\n{tail}")


async def cdp(ws, msg_id, method, params=None):
    await ws.send(json.dumps({"id": msg_id, "method": method, "params": params or {}}))
    while True:
        reply = json.loads(await ws.recv())
        if reply.get("id") == msg_id:
            if "error" in reply:
                raise RuntimeError(f"{method}: {reply['error']}")
            return reply.get("result", {})


async def capture(url, out_path, height):
    new_tab = urllib.request.Request(
        f"http://127.0.0.1:{PORT}/json/new?{urllib.parse.quote(url, safe=':/?&=#')}",
        method="PUT",
    )
    with urllib.request.urlopen(new_tab, timeout=5) as r:
        target = json.loads(r.read())
    ws_url = target["webSocketDebuggerUrl"]
    async with websockets.connect(ws_url, max_size=64 * 1024 * 1024) as ws:
        await cdp(ws, 1, "Page.enable")
        await cdp(ws, 2, "Emulation.setDeviceMetricsOverride",
                  {"width": WIDTH, "height": height, "deviceScaleFactor": 1, "mobile": False})
        await cdp(ws, 3, "Page.navigate", {"url": url})
        deadline = time.time() + SETTLE_TIMEOUT
        previous, still = None, 0
        i = 10
        while time.time() < deadline:
            await asyncio.sleep(SETTLE_INTERVAL)
            i += 1
            shot = await cdp(ws, i, "Page.captureScreenshot", {"format": "png"})
            data = shot["data"]
            if data == previous:
                still += 1
                if still >= SETTLE_ROUNDS:
                    Path(out_path).write_bytes(base64.b64decode(data))
                    return
            else:
                still = 0
                previous = data
        raise SystemExit(f"the screen never settled: {url}")


def main(argv):
    if len(argv) not in (3, 4):
        raise SystemExit(__doc__.strip().splitlines()[-1])
    url, out_path = argv[1], argv[2]
    height = int(argv[3]) if len(argv) == 4 else 950
    global PORT
    with tempfile.TemporaryDirectory() as profile:
        proc, PORT = launch(profile, f"{profile}.chrome.log")
        try:
            asyncio.run(capture(url, out_path, height))
        finally:
            proc.kill()
    print(f"wrote {out_path}")


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    main(sys.argv)
