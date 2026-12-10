#!/usr/bin/env python3
"""Compare a fresh render to the committed screenshots.

Byte identity is what the capture aims for, but headless Chromium's text
rasterizer is not quite that: on roughly one run in six, glyph edges land a
level brighter and the file differs while the frame does not. So the check is
done at a quarter scale, where box-averaging removes that jitter and a changed
word, a moved card or a different colour all survive loudly.

Measured on the screen that flaked: two rasterizer variants of the same frame
are identical after the 4x box downscale (max channel delta 0), while blanking
one line of card text still shows a delta of 152. The bar is 8.

    python3 tool/screenshots_compare.py docs /tmp/shots
"""

import sys
from pathlib import Path

SCALE = 4
MAX_DELTA = 8  # per-channel difference allowed on the downscaled image


def load(path):
    from PIL import Image

    return Image.open(path).convert("RGB")


def downscale(img):
    from PIL import Image

    return img.resize((img.width // SCALE, img.height // SCALE), Image.BOX)


def compare(reference, fresh):
    if reference.read_bytes() == fresh.read_bytes():
        return True, "identical"
    a, b = load(reference), load(fresh)
    if a.size != b.size:
        return False, f"size {a.size} on disk vs {b.size} fresh"
    import numpy as np

    A = np.asarray(downscale(a), dtype=np.int16)
    B = np.asarray(downscale(b), dtype=np.int16)
    delta = np.abs(A - B).max(axis=2)
    worst = int(delta.max())
    if worst <= MAX_DELTA:
        share = float((delta > 0).mean())
        return True, ("same frame (worst cell differs by "
                      f"{worst}/255 over {share:.1%} of a 4x-downscaled grid)")
    y, x = np.unravel_index(int(delta.argmax()), delta.shape)
    return False, ("a cell differs by %d/255 near (%d,%d) in the full image"
                   % (worst, x * SCALE, y * SCALE))


def main(argv):
    if len(argv) != 3:
        print("usage: tool/screenshots_compare.py <committed dir> <fresh dir>", file=sys.stderr)
        return 2
    reference_dir, fresh_dir = Path(argv[1]), Path(argv[2])
    references = sorted(reference_dir.glob("*.png"))
    if not references:
        print(f"no committed screenshots in {reference_dir}", file=sys.stderr)
        return 1
    drift = 0
    for ref in references:
        fresh = fresh_dir / ref.name
        if not fresh.exists():
            print(f"drift: {ref} has no fresh render at {fresh}", file=sys.stderr)
            drift = 1
            continue
        try:
            ok, why = compare(ref, fresh)
        except ImportError:
            ok, why = ref.read_bytes() == fresh.read_bytes(), "bytes"
        if ok:
            print(f"ok: {ref.name} - {why}")
        else:
            print(f"drift: {ref} differs from the fresh render at {fresh} - {why}", file=sys.stderr)
            drift = 1
    committed = {p.name for p in references}
    for extra in sorted(fresh_dir.glob("*.png")):
        if extra.name not in committed:
            print(f"drift: {extra} was rendered but is not committed in {reference_dir}", file=sys.stderr)
            drift = 1
    if drift:
        print("re-run tool/screenshots.sh and commit the images", file=sys.stderr)
        return 1
    print(f"screenshots match: {len(references)} images")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
