#!/usr/bin/env python3
"""install.py — put the Mindmap skill and its builder into an agent harness.

The app is the view; the skill is what lets an agent keep the record in step. This
installs both halves where a harness looks for them:

    python3 tool/install.py                       # into ~/.hermes (Hermes default)
    python3 tool/install.py --harness-dir ~/.config/other-agent
    python3 tool/install.py --dry-run             # say what would change

It copies, in this order:
    <root>/skills/pistisai/pistisai-mindmap/SKILL.md
    <root>/scripts/mindmap-graph.py
    <root>/scripts/mindmap-sources.py
and creates <root>/share/map for the record. It never writes a record: an empty
map is the honest starting state, and the demo data is not someone's life.

Existing files are left alone unless --force is given, so a re-run cannot quietly
overwrite a skill the owner has edited.
"""
from __future__ import annotations

import argparse
import os
import shutil
import stat
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKILL_SRC = ROOT / "skill/pistisai-mindmap/SKILL.md"
SCRIPTS = ["mindmap-graph.py", "mindmap-sources.py"]
# The builder resolves its vocabulary beside itself, so the shipped default has
# to travel with it: an installed builder without it dies on
# "no vocabulary: types.json missing and tool/types.default.json absent".
VOCABULARY = "types.default.json"
# No bank collector ships with this skill. A collector is bank-specific — an
# endpoint, an account key, a signed-in browser — and putting one here would
# publish somebody's account details and promise an integration this project
# does not maintain. The skill defines the file contract instead; the adapter
# lives in the owner's own harness.


def resolve_root(explicit: str | None) -> Path:
    if explicit:
        return Path(explicit).expanduser().resolve()
    env = os.environ.get("HERMES_HOME")
    return Path(env).expanduser() if env else Path.home() / ".hermes"


def plan(root: Path) -> list[tuple[Path, Path]]:
    pairs = [(SKILL_SRC, root / "skills/pistisai/pistisai-mindmap/SKILL.md")]
    for name in SCRIPTS:
        pairs.append((ROOT / "tool" / name, root / "scripts" / name))
    pairs.append((ROOT / "tool" / VOCABULARY, root / "scripts" / VOCABULARY))
    return pairs


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Install the Mindmap skill into a harness")
    ap.add_argument("--harness-dir", help="directory holding skills/ and scripts/ (default: ~/.hermes)")
    ap.add_argument("--force", action="store_true", help="overwrite files that already exist")
    ap.add_argument("--dry-run", action="store_true", help="print the plan, change nothing")
    args = ap.parse_args(argv)

    root = resolve_root(args.harness_dir)
    if not root.exists():
        print(f"error: {root} does not exist — point --harness-dir at the harness home", file=sys.stderr)
        return 2

    installed, skipped = [], []
    for src, dst in plan(root):
        if not src.exists():
            print(f"error: missing source file {src}", file=sys.stderr)
            return 2
        if dst.exists() and not args.force:
            skipped.append(dst)
            continue
        if not args.dry_run:
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            if dst.suffix == ".py":
                dst.chmod(dst.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
        installed.append(dst)

    record = root / "share" / "map"
    if not args.dry_run:
        record.mkdir(parents=True, exist_ok=True)

    verb = "would install" if args.dry_run else "installed"
    for p in installed:
        print(f"{verb}: {p}")
    for p in skipped:
        print(f"kept existing (use --force to replace): {p}")
    print(f"record directory: {record}{'' if args.dry_run else ' (empty: no invented data)'}")
    print()
    print("next:")
    print("  1. write the record as markdown, then:")
    print(f"     python3 {root}/scripts/mindmap-graph.py --md <record.md>")
    print("  2. open the app pointed at it:  PISTISAI_MINDMAP_DATA=" + str(record) + " pistisai-mindmap")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
