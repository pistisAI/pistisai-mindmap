#!/usr/bin/env python3
"""Capture one screen, once it has stopped moving.

`chrome --screenshot` fires at a moment it does not control, and this app draws a
force layout and fades content in, so the same URL produced different frames on
different runs. This driver attaches to Chrome over the DevTools Protocol as a
flattened session on a page target it creates itself, waits for the page to load,
then keeps asking for a frame until two consecutive frames are identical — the
moment the screen has settled — and writes that one.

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
import urllib.request
from pathlib import Path

import websockets

WIDTH = 1500
SETTLE_ROUNDS = 3      # consecutive identical frames needed
SETTLE_INTERVAL = 0.4  # seconds between frames
SETTLE_TIMEOUT = 90.0  # give up waiting for a still frame after this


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
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/json/version", timeout=1) as r:
                return proc, port, json.loads(r.read())["webSocketDebuggerUrl"]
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


class Session:
    """A flattened DevTools session on one page target."""

    def __init__(self, ws):
        self.ws = ws
        self.id = 0

    async def call(self, method, params=None, session=None):
        self.id += 1
        msg = {"id": self.id, "method": method, "params": params or {}}
        if session:
            msg["sessionId"] = session
        await self.ws.send(json.dumps(msg))
        while True:
            reply = json.loads(await self.ws.recv())
            if reply.get("id") != self.id:
                continue
            if "error" in reply:
                raise RuntimeError(f"{method}: {reply['error']}")
            return reply.get("result", {})


async def capture(browser_ws, url, out_path, height):
    async with websockets.connect(browser_ws, max_size=64 * 1024 * 1024) as ws:
        cdp = Session(ws)
        target = await cdp.call("Target.createTarget", {"url": "about:blank"})
        attached = await cdp.call(
            "Target.attachToTarget", {"targetId": target["targetId"], "flatten": True}
        )
        session = attached["sessionId"]
        await cdp.call("Page.enable", session=session)
        await cdp.call(
            "Emulation.setDeviceMetricsOverride",
            {"width": WIDTH, "height": height, "deviceScaleFactor": 1, "mobile": False},
            session=session,
        )
        await cdp.call("Page.navigate", {"url": url}, session=session)

        deadline = time.time() + SETTLE_TIMEOUT
        previous, still = None, 0
        while time.time() < deadline:
            await asyncio.sleep(SETTLE_INTERVAL)
            shot = await cdp.call(
                "Page.captureScreenshot", {"format": "png"}, session=session
            )
            data = shot["data"]
            if data == previous:
                still += 1
                if still >= SETTLE_ROUNDS:
                    Path(out_path).write_bytes(base64.b64decode(data))
                    await cdp.call("Target.closeTarget", {"targetId": target["targetId"]})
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
    with tempfile.TemporaryDirectory() as profile:
        proc, port, browser_ws = launch(profile, f"{profile}.chrome.log")
        try:
            asyncio.run(capture(browser_ws, url, out_path, height))
        finally:
            proc.kill()
    print(f"wrote {out_path}")


if __name__ == "__main__":
    main(sys.argv)
