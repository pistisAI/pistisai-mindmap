#!/usr/bin/env python3
"""Pull the text of every source a Mindmap section points at, so the app can render
the source itself instead of sending the reader to a tab.

Why this exists: private Notion pages send `X-Frame-Options: DENY` / a frame-ancestors
CSP, so an <iframe> in the app would be an empty box. The content has to be fetched
server-side and shipped as data. That also keeps NOTION_API_KEY and the Google token
out of anything the browser downloads.

Output: ~/.hermes/share/map/sources.json
  {"fetched": iso8601, "items": {url: {"kind", "title", "text", "chars", "error"}}}

Run: python3 ~/.hermes/scripts/mindmap-sources.py [--graph PATH] [--out PATH]
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

HOME = Path.home()
GRAPH = HOME / ".hermes/share/map/graph.json"
OUT = HOME / ".hermes/share/map/sources.json"
ENV = HOME / ".hermes/.env"

MAX_BLOCKS = 600
MAX_CHARS = 24000


def load_env() -> dict[str, str]:
    vals: dict[str, str] = {}
    if ENV.exists():
        for line in ENV.read_text(errors="ignore").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            vals[k.strip()] = v.strip().strip("'\"")
    return vals


ENVV = load_env()


# ── notion ────────────────────────────────────────────────────────────────
def notion_get(path: str) -> dict:
    token = ENVV.get("NOTION_API_KEY") or os.environ.get("NOTION_API_KEY", "")
    if not token:
        raise RuntimeError("NOTION_API_KEY not found")
    req = urllib.request.Request(
        "https://api.notion.com/v1/" + path,
        headers={
            "Authorization": f"Bearer {token}",
            "Notion-Version": "2022-06-28",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def rt(block: dict) -> str:
    """Plain text of a richtext array."""
    return "".join(
        t.get("plain_text", "")
        for t in block.get("rich_text", []) or []
    )


def notion_text(block_id: str, depth: int = 0, budget: list[int] | None = None) -> list[str]:
    """Flatten a Notion page into readable lines."""
    budget = budget or [MAX_BLOCKS]
    out: list[str] = []
    cursor = None
    while budget[0] > 0:
        q = f"blocks/{block_id}/children?page_size=100"
        if cursor:
            q += f"&start_cursor={cursor}"
        try:
            data = notion_get(q)
        except urllib.error.HTTPError as e:
            out.append(f"[notion error {e.code}]")
            break
        for b in data.get("results", []):
            budget[0] -= 1
            if budget[0] <= 0:
                break
            t = b.get("type", "")
            payload = b.get(t, {}) or {}
            txt = rt(payload)
            indent = "  " * depth
            if t == "child_page":
                out.append(f"\n{indent}# {payload.get('title', '')}")
            elif t in ("heading_1", "heading_2", "heading_3"):
                out.append(f"\n{indent}{'#' * int(t[-1])} {txt}")
            elif t == "bulleted_list_item":
                out.append(f"{indent}- {txt}")
            elif t == "numbered_list_item":
                out.append(f"{indent}1. {txt}")
            elif t == "to_do":
                box = "[x]" if payload.get("checked") else "[ ]"
                out.append(f"{indent}{box} {txt}")
            elif t in ("quote", "callout", "paragraph"):
                if txt.strip():
                    out.append(f"{indent}{txt}")
            elif t == "code":
                out.append(f"{indent}```{payload.get('language', '')}")
                out.append(txt)
                out.append(f"{indent}```")
            elif t == "divider":
                out.append("---")
            elif t == "table_row":
                cells = [rt({"rich_text": c}) for c in payload.get("cells", [])]
                out.append("| " + " | ".join(cells) + " |")
            elif t == "image":
                out.append(f"{indent}[image] {payload.get('external', {}).get('url', '')}")
            if b.get("has_children") and depth < 3 and t not in ("child_page",):
                out.extend(notion_text(b["id"], depth + 1, budget))
        if not data.get("has_more"):
            break
        cursor = data.get("next_cursor")
        if not cursor:
            break
    return out


def notion_id(url: str) -> str | None:
    m = re.search(r"([0-9a-f]{32})", url.replace("-", ""))
    if m:
        raw = m.group(1)
        return f"{raw[:8]}-{raw[8:12]}-{raw[12:16]}-{raw[16:20]}-{raw[20:]}"
    return None


def fetch_notion(url: str) -> dict:
    pid = notion_id(url)
    if not pid:
        return {"kind": "notion", "title": "", "text": "", "chars": 0, "error": "no page id in url"}
    try:
        page = notion_get(f"pages/{pid}")
    except urllib.error.HTTPError as e:
        return {"kind": "notion", "title": "", "text": "", "chars": 0,
                "error": f"page fetch {e.code}"}
    title = ""
    for prop in (page.get("properties") or {}).values():
        if prop.get("type") == "title":
            title = "".join(t.get("plain_text", "") for t in prop.get("title", []))
            break
    lines = notion_text(pid)
    text = "\n".join(lines).strip()
    return {"kind": "notion", "title": title or "(untitled)", "text": text[:MAX_CHARS],
            "chars": len(text), "error": None}


# ── google docs ───────────────────────────────────────────────────────────
# Plain REST instead of googleapiclient: the library only exists inside one of
# Hermes's virtualenvs, so running this with the system python cached every Google
# document as 0 chars with "No module named 'google'". urllib + the stored OAuth
# token has no such dependency.
TOKEN_PATH = HOME / ".hermes/google_token.json"


def google_token() -> str:
    import urllib.parse

    if not TOKEN_PATH.exists():
        raise RuntimeError("no google token")
    tok = json.loads(TOKEN_PATH.read_text())
    expiry = tok.get("expiry")
    fresh = False
    if expiry:
        try:
            exp = datetime.fromisoformat(expiry.replace("Z", "+00:00"))
            fresh = exp - datetime.now(timezone.utc) > timedelta(minutes=2)
        except ValueError:
            fresh = False
    if not fresh and tok.get("refresh_token"):
        body = urllib.parse.urlencode({
            "client_id": tok["client_id"],
            "client_secret": tok["client_secret"],
            "refresh_token": tok["refresh_token"],
            "grant_type": "refresh_token",
        }).encode()
        req = urllib.request.Request(
            tok.get("token_uri", "https://oauth2.googleapis.com/token"),
            data=body, headers={"Content-Type": "application/x-www-form-urlencoded"})
        with urllib.request.urlopen(req, timeout=30) as r:
            got = json.load(r)
        tok["token"] = got["access_token"]
        tok["expiry"] = (datetime.now(timezone.utc)
                         + timedelta(seconds=int(got.get("expires_in", 3600)))
                         ).isoformat().replace("+00:00", "Z")
        TOKEN_PATH.write_text(json.dumps(tok, indent=2))
    return tok["token"]


def gdocs_get(did: str) -> dict:
    req = urllib.request.Request(
        f"https://docs.googleapis.com/v1/documents/{did}",
        headers={"Authorization": f"Bearer {google_token()}"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def doc_text(doc: dict) -> str:
    lines: list[str] = []

    def walk(content, depth=0):
        for el in content:
            p = el.get("paragraph")
            if p:
                txt = "".join(
                    r.get("textRun", {}).get("content", "")
                    for r in p.get("elements", [])
                )
                if txt.strip():
                    lines.append("  " * depth + txt.rstrip("\n"))
            t = el.get("table")
            if t:
                for row in t.get("tableRows", []):
                    cells = []
                    for c in row.get("tableCells", []):
                        cells.append("".join(
                            r.get("textRun", {}).get("content", "")
                            for cc in c.get("content", [])
                            for r in cc.get("paragraph", {}).get("elements", [])
                        ).strip())
                    lines.append("| " + " | ".join(cells) + " |")
            if el.get("tableOfContents"):
                continue

    body = doc.get("body", {})
    walk(body.get("content", []))
    return "\n".join(lines).strip()


def doc_id(url: str) -> str | None:
    m = re.search(r"/document/d/([A-Za-z0-9_-]{20,})", url)
    return m.group(1) if m else None


def fetch_doc(url: str, service=None) -> dict:
    did = doc_id(url)
    if not did:
        return {"kind": "doc", "title": "", "text": "", "chars": 0, "error": "no doc id in url"}
    try:
        doc = gdocs_get(did)
    except Exception as e:  # noqa: BLE001 - surface the reason, never invent content
        return {"kind": "doc", "title": "", "text": "", "chars": 0,
                "error": f"{type(e).__name__}: {str(e)[:120]}"}
    text = doc_text(doc)
    return {"kind": "doc", "title": doc.get("title", "(untitled)"), "text": text[:MAX_CHARS],
            "chars": len(text), "error": None}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--graph", default=str(GRAPH))
    ap.add_argument("--out", default=str(OUT))
    ap.add_argument("--only", default="", help="fetch a single url (debug)")
    args = ap.parse_args()

    graph = json.loads(Path(args.graph).read_text())
    urls: list[str] = []
    if args.only:
        urls = [args.only]
    else:
        for sec in graph.get("sections", []):
            for src in sec.get("sources", []) or []:
                u = (src or {}).get("url") or ""
                if u and u not in urls:
                    urls.append(u)

    service = None
    items: dict[str, dict] = {}
    for u in urls:
        try:
            if "notion." in u:
                items[u] = fetch_notion(u)
            elif "docs.google.com" in u:
                items[u] = fetch_doc(u)
            else:
                items[u] = {"kind": "other", "title": u, "text": "", "chars": 0,
                            "error": "unsupported source type"}
        except Exception as e:  # noqa: BLE001
            items[u] = {"kind": "?", "title": "", "text": "", "chars": 0,
                        "error": f"{type(e).__name__}: {str(e)[:120]}"}
        it = items[u]
        flag = "ok " if not it["error"] else "ERR"
        print(f"{flag} {it['chars']:>6} chars  {it['title'][:52]:54} {u[:70]}")

    payload = {
        "fetched": datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds"),
        "items": items,
    }
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, ensure_ascii=False, indent=1))
    okn = sum(1 for v in items.values() if not v["error"])
    print(f"\n{okn}/{len(items)} sources fetched · {out} · {out.stat().st_size} B")
    return 0 if okn else 1


if __name__ == "__main__":
    sys.exit(main())
