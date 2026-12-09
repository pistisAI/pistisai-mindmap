#!/usr/bin/env python3
"""make_icons.py — render the Mindmap app icon for every platform from one master.

The mark is the same one the app draws in its own top bar: a gold tile carrying a
small dark graph. One master is drawn at 4x and downsampled, so every size is the
same picture rather than a different one.

    python3 tool/make_icons.py            # write all icon slots
    python3 tool/make_icons.py --preview  # also write preview/master.png + preview/small.png

Requires Pillow. Run from the repository root.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

from PIL import Image, ImageDraw

RESAMPLE = getattr(Image, "Resampling", Image).LANCZOS  # Pillow >= 9 name, old alias after

ROOT = Path(__file__).resolve().parent.parent
SS = 4                      # supersampling factor
GOLD = (255, 215, 0)        # T.gold
GOLD_DEEP = (212, 160, 23)  # T.goldDeep
INK = (20, 22, 28)          # the dark the app uses for its bar logo

# Unit coordinates: a centre node with satellites, the way the map reads.
# one hub, three satellites at even 120-degree spacing, nudged down for optical centring
NODES = [(0.50, 0.56, 0.090), (0.50, 0.28, 0.062), (0.7425, 0.70, 0.062), (0.2575, 0.70, 0.062)]
EDGES = [(0, 1), (0, 2), (0, 3)]  # three spokes: the closing edge clogged at 16 px


def master(size: int, rounded: bool, spokes: bool = True) -> Image.Image:
    """One square master. `rounded` bakes macOS-style corners into the tile."""
    s = size * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    radius = int(s * (0.225 if rounded else 0.0))
    # a soft vertical gradient on the tile so it has depth at large sizes
    tile = Image.new("RGBA", (s, s), GOLD + (255,))
    grad = ImageDraw.Draw(tile)
    for y in range(s):
        t = y / max(1, s - 1)
        col = tuple(int(GOLD[i] + (GOLD_DEEP[i] - GOLD[i]) * t) for i in range(3))
        grad.line([(0, y), (s, y)], fill=col + (255,))
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, s - 1, s - 1], radius=radius, fill=255)
    img.paste(tile, (0, 0), mask)

    # edges first, so the nodes sit on top of them. Below ~48 px the spokes are
    # thinner than a pixel and melt into the dots, so small sizes drop them and
    # keep the same cluster: still recognisably the same mark, still legible.
    for a, b in (EDGES if spokes else []):
        ax, ay = NODES[a][0] * s, NODES[a][1] * s
        bx, by = NODES[b][0] * s, NODES[b][1] * s
        d.line([(ax, ay), (bx, by)], fill=INK + (255,), width=max(2, int(s * 0.042)))

    for cx, cy, r in NODES:
        x, y, rr = cx * s, cy * s, r * s
        d.ellipse([x - rr, y - rr, x + rr, y + rr], fill=INK + (255,))

    return img.resize((size, size), RESAMPLE)


def save(img: Image.Image, path: Path, size: int | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    (img.resize((size, size), RESAMPLE) if size else img).save(path, "PNG", optimize=True)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", action="store_true", help="also write preview images")
    args = ap.parse_args()

    square = master(1024, rounded=False)          # iOS, Android, web, Windows
    rounded = master(1024, rounded=True)          # macOS bakes its own corners
    small = master(1024, rounded=False, spokes=False)   # 16-48 px: dots without spokes

    # web
    for size in (192, 512):
        save(square, ROOT / f"web/icons/Icon-{size}.png", size)
        save(square, ROOT / f"web/icons/Icon-maskable-{size}.png", size)
    save(small, ROOT / "web/favicon.png", 32)

    # android legacy launcher densities
    for density, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        # 48 px is the one that lands on a launcher at phone scale
        save(small if px <= 48 else square, ROOT / f"android/app/src/main/res/mipmap-{density}/ic_launcher.png", px)

    # iOS: sizes come from the asset catalogue so the two never disagree
    ios_dir = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    for im in json.loads((ios_dir / "Contents.json").read_text())["images"]:
        if not im.get("filename"):
            continue
        w = float(im["size"].split("x")[0]) * float(im["scale"].rstrip("x"))
        save(square, ios_dir / im["filename"], int(round(w)))

    # macOS: rounded tile, sizes from its own catalogue
    mac_dir = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for im in json.loads((mac_dir / "Contents.json").read_text())["images"]:
        if not im.get("filename"):
            continue
        w = float(im["size"].split("x")[0]) * float(im["scale"].rstrip("x"))
        save(rounded, mac_dir / im["filename"], int(round(w)))

    # windows: one multi-resolution .ico
    ico = ROOT / "windows/runner/resources/app_icon.ico"
    ico.parent.mkdir(parents=True, exist_ok=True)
    ico_sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    frames = [small if w <= 48 else rounded for w, _h in ico_sizes]
    frames[0].save(ico, format="ICO", sizes=ico_sizes, append_images=frames[1:])

    if args.preview:
        save(square, ROOT / "preview/master.png", 1024)
        small = Image.new("RGBA", (160, 40), (24, 26, 32, 255))
        x = 8
        for px in (16, 32, 48, 64):
            small.paste(square.resize((px, px), RESAMPLE), (x, (40 - px) // 2), square.resize((px, px), RESAMPLE))
            x += px + 8
        save(small, ROOT / "preview/small.png")

    print("icons written for web, android, ios, macos, windows")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
