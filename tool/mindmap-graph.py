#!/usr/bin/env python3
"""mindmap-graph.py — export the map as a graph for the Flutter view.

Reads the map markdown and emits the node/edge shape the Mindmap skill specifies:
sections and their items are nodes, each carrying the section it belongs to and the
line of the source file it came from, so the UI can always show provenance.

Two things are derived here rather than typed by the owner (the view is read-only;
corrections happen by talking to the agent, which rewrites the record):

* **Lens** — a section whose title names money (Money, Finances, Budget) is owned by
  the budget tab. `<!-- lens: ... -->` still overrides it for odd cases.
* **People** — a bullet that opens with a bold name and then a role ("**Name** — role")
  is a person node. Every claim naming them becomes a `mentions` edge, so each person
  has their own page built from cited claims. Anything derived this way is
  `confidence: inferred`: a name read out of prose is a reading, not a record.

Writes: docs/personal/graph.json
"""
import argparse
import datetime as dt
import hashlib
import json
import os
import re
import unicodedata
from typing import Iterable

def record_dir() -> str:
    """Where the record lives. Same default the app uses, so the two agree."""
    env = os.environ.get("PISTISAI_MINDMAP_DATA")
    if env:
        return env
    return os.path.join(os.path.expanduser("~"), ".hermes", "share", "map")


def paths() -> tuple[str, str, str | None]:
    d = record_dir()
    md = os.environ.get("PISTISAI_MINDMAP_RECORD") or os.path.join(d, "record.md")
    tx = os.environ.get("PISTISAI_MINDMAP_BUDGET") or os.path.join(d, "budget-tx.json")
    out = os.environ.get("PISTISAI_MINDMAP_GRAPH")     # None: beside the record
    return md, tx, out


def decisions_path(md_path: str) -> str | None:
    """Where the decision file lives for this record.

    `PISTISAI_MINDMAP_DECISIONS` overrides for tests and the demo regenerate;
    otherwise it sits beside the record, the same place the app will write one.
    """
    override = os.environ.get("PISTISAI_MINDMAP_DECISIONS")
    if override:
        return override
    return os.path.join(os.path.dirname(os.path.abspath(md_path)), "decisions.json")


def load_decisions(md_path: str) -> dict[str, dict]:
    """Read the decision file once, key by entity id.

    A missing file is the common case for a fresh record; absent decisions mean
    every proposal stays proposed. An unreadable or malformed file is a build
    error: a corrupt decision store would silently re-propose what the owner
    already rejected.
    """
    path = decisions_path(md_path)
    if not path or not os.path.exists(path):
        return {}
    try:
        raw = json.load(open(path, encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise SystemExit(f"{path}: decisions file is unreadable: {exc}")
    decisions = raw.get("decisions") if isinstance(raw, dict) else None
    if not isinstance(decisions, list):
        raise SystemExit(f"{path}: 'decisions' must be a list")
    out: dict[str, dict] = {}
    for entry in decisions:
        if not isinstance(entry, dict):
            continue
        eid = entry.get("id")
        state = entry.get("decision")
        if not eid or state not in {"confirmed", "rejected"}:
            continue
        out[eid] = {"kind": entry.get("kind"), "decision": state,
                    "at": entry.get("at")}
    return out


def index_entities_by_id(sections: list[dict]) -> dict[str, dict]:
    """Map entity-marker ids to their marker record (with line and section).

    Lets us look up an entity from its proposal id when the decision file names
    it; the builder does not emit entity records elsewhere with their id.
    """
    out: dict[str, dict] = {}
    for sec in sections:
        for e in sec.get("entities", []):
            out[e["id"]] = {**e, "_section": sec}
    return out

BOLD = re.compile(r"\*\*(.+?)\*\*")
LINK = re.compile(r"\[([^\]]+)\]\(([^)]+)\)")
PROFILE = re.compile(r"<!--\s*profile:\s*(personal|business)\s*-->", re.I)
LENS = re.compile(r"<!--\s*lens:\s*(map|budget|people)\s*-->", re.I)
# The reader who maintains the record, declared rather than assumed.
AGENT = re.compile(r"<!--\s*agent:\s*([^\n>]+?)-->", re.I)
AGENT_KEEPS = re.compile(r"<!--\s*agent\s+keeps:\s*([^\n>]+?)-->", re.I)
# `<!-- as-of: 2026-12-08 -->` dates a section; claims inherit it. No prose dates parsed.
AS_OF = re.compile(r"<!--\s*as-of:\s*(\d{4}-\d{2}-\d{2})\s*-->", re.I)
# `<!-- type: money -->` directly under a heading makes the section itself an entity.
TYPE_HEADING = re.compile(r"<!--\s*type:\s*([a-z0-9_]+)\s*-->", re.I)
# `<!-- entity: lease-mill-street kind=obligation role=evidence -->` names one concept
# inside a section. `kind` is an entity_types.type id; `role` is meaningful for assets.
ENTITY = re.compile(r"<!--\s*entity:\s*([^\s>]+)([^>]*?)-->", re.I)
ATTR = re.compile(r"([a-z_]+)=([^\s>]+)", re.I)


def humanize(slug):
    """`lease-mill-street` -> `Lease Mill Street`: a slug is an id, not a label."""
    return " ".join(w.capitalize() for w in slug.split("-"))

# A section whose title is about money belongs to the budget tab.
MONEY_TITLE = re.compile(r"^(?:\d+[A-Z]?\.\s*)?(?:money|finances?|budget|argent|comptes?)\b", re.I)

LEAD = re.compile(r"^-\s+\*\*(.+?)\*\*")
# Bold spans that are never a person: headings, files, addresses, rules.
NOT_A_PERSON = re.compile(
    r"\b(file|files|home|garage|rue|avenue|av\.|chemin|address|rule|règle|sources?|"
    r"group|peers|family|not his|facture|invoice|compte|balance|total|revenue)\b", re.I)
ORG_WORD = re.compile(
    r"\b(inc|ltée|ltee|solutions?|services?|carrosserie|groupe|centre|banque|bank|"
    r"caisse|hydro|saq|dpj|ciusss|cssrs|omh|tribunal|cour|minist[eè]re|ville|mrc|"
    r"coop|assurances?|avocates?|notaire|clinique)\b", re.I)
PARTICLES = {"de", "du", "des", "von", "van", "le", "la", "d'", "st.", "sainte", "saint"}
ROLE_CUT = re.compile(r"\s(?:[—–]|-\s)\s")
# A bold name only becomes a person when the record frames them as one: the bullet
# sits in a people-shaped section, or the role says what they are to him.
PEOPLE_SECTION = re.compile(r"\b(people|personnes|famille|family)\b", re.I)
ROLE_CUE = re.compile(
    r"^[^A-Za-zÀ-ÿ]{0,4}(?:his|her|the|their|a|an|my|son|sa|le|la|les|des)?\s*"
    r"(famille|fianc|mother|father|m[èe]re|p[èe]re|daughter|son\b|fils|fille|"
    r"brother|sister|fr[èe]re|s[œoe]ur|avocat|lawyer|notaire|psycholog|psychiatr|"
    r"pastor|pasteur|intervenant|caseworker|travailleu|co-?founder|founder|owner|"
    r"propri[ée]taire|landlord|locateur|employer|employeur|ami\b|friend|voisin|"
    r"neighbour|coll[èe]gue|stagiaire|m[ée]decin|doctor|dentiste|pharmacien|agent|"
    r"repr[ée]sentant|directeur|directrice|g[ée]rant|manager|coordonnateur|"
    r"professeur|teacher|inspecteur|contact)", re.I)


def plain(s):
    s = LINK.sub(lambda m: m.group(1), s)
    s = BOLD.sub(lambda m: m.group(1), s)
    s = re.sub(r"`([^`]+)`", r"\1", s)
    s = re.sub(r"(?<![\w*])\*([^*\n]+?)\*(?![\w*])", r"\1", s)
    return s.strip()


def looks_like_person(span):
    """A name is 1–6 capitalised tokens, no digits, no role or address in it."""
    t = span.strip().strip("*").strip()
    if not t or "—" in t or ":" in t or t.endswith("."):
        return False
    if any(ch.isdigit() for ch in t):
        return False
    if NOT_A_PERSON.search(t) or ORG_WORD.search(t):
        return False
    tokens = [w for w in re.split(r"[\s]+", t) if w]
    if not 1 <= len(tokens) <= 6:
        return False
    for w in tokens:
        core = w.strip(".,;()\"'")
        if not core:
            return False
        if core.lower() in PARTICLES or core.lower().startswith("d'"):
            continue
        if core in {"Me", "M.", "Dr", "Dre", "Mme", "Mr"}:
            continue
        if not core[0].isupper():
            return False
    return True


def clean_name(span):
    """`Alice Maltais, b. 2011-08-29` -> Alice Maltais; keep a quoted nickname as alias."""
    t = span.strip()
    aliases = []
    for q in re.findall(r"[\"“”']([^\"“”']{2,24})[\"“”']", t):
        if q.strip() and q.strip() not in aliases:
            aliases.append(q.strip())
    t = re.sub(r"[\"“”'].*?[\"“”']", "", t)
    t = re.split(r",\s*b\.|\s+b\.\s|,\s*\d", t)[0]
    t = re.sub(r"\b(Me|M\.|Dr|Dre|Mme|Mr)\s+", "", t).strip(" ,;:.")
    return t.strip(), aliases


def parse(path, confirmed_ids=None):
    """Read the record, split it into sections, emit a node per section and per item.

    [confirmed_ids] (id -> decision) lets an unmarked entity marker pick up a
    kind the owner accepted; the parser only consults it for entities, not for
    people, because people go through `people_from` separately.
    """
    confirmed_ids = confirmed_ids or {}
    lines = open(path, encoding="utf-8").read().splitlines()
    meta, sections, cur = {}, [], None
    for i, raw in enumerate(lines, start=1):
        s = raw.strip()
        if not s:
            continue
        m = PROFILE.match(s)
        if m and cur is not None:
            cur["profile"] = m.group(1).lower()
            continue
        lm = LENS.match(s)
        if lm and cur is not None:
            cur["lens"] = lm.group(1).lower()
            continue
        am = AS_OF.match(s)
        if am and cur is not None:
            cur["as_of"] = am.group(1)
            continue
        tm = TYPE_HEADING.match(s)
        if tm and cur is not None:
            cur["kind"] = tm.group(1).lower()
            cur["kind_confidence"] = "stated"
            cur["kind_line"] = i
            continue
        if s.startswith("## "):
            title = re.sub(r"^##\s*", "", s)
            n = title.split(".")[0].strip()
            cur = {"id": f"s{len(sections)}", "n": n, "title": title, "items": [],
                   "line": i, "profile": "personal", "lens": "map", "as_of": None}
            if MONEY_TITLE.match(title):
                cur["lens"] = "budget"
            sections.append(cur)
            continue
        if s.startswith("# "):
            meta["title"] = s[2:].strip()
            continue
        if cur is None:
            for k in ("Purpose", "Rule", "Copies", "Rebuilt"):
                if s.startswith(f"**{k}:**"):
                    meta[k.lower()] = plain(s.split(":", 1)[1])
            continue
        em = ENTITY.search(s)
        if em:
            attrs = dict(ATTR.findall(em.group(2)))
            cur.setdefault("entities", []).append({
                "id": em.group(1),
                "kind": attrs.get("kind"),
                "role": attrs.get("role"),
                "line": i,
                "profile": cur.get("profile", "personal"),
            })
            # the marker rides a claim line or stands alone; the claim (if any)
            # is what is left once the marker is stripped.
            s = ENTITY.sub("", s).strip()
            if not s:
                continue
        if s.startswith("**Sources:**"):
            cur["sources"] = [{"label": m.group(1), "url": m.group(2)} for m in LINK.finditer(s)]
            continue
        if s.startswith("|") or set(s) <= {"-", "|", ":"}:
            continue
        depth = 1 if raw.startswith("  ") else 0
        lead = LEAD.match(s)
        item = {"text": plain(s.lstrip("-• ")), "line": i, "depth": depth}
        if lead and not depth:
            name, aliases = clean_name(lead.group(1))
            if looks_like_person(name):
                item["person"] = {"name": name, "aliases": aliases}
                rest = s[lead.end():].strip()
                role = re.sub(r"^[\s,;:—–-]+", "", rest)
                role = re.sub(r"^\(\d+\)\s*[—–-]?\s*", "", role)   # "Alice Maltais (14) — ..."
                role = re.split(r"(?<=[.!?;])\s+|[—–]", role)[0]      # first clause, not the whole line
                role = plain(role).strip(" .;:,")
                item["role"] = role[:220]
                item["person_line"] = i
                item["person_profile"] = cur.get("profile", "personal")
        cur["items"].append(item)

    nodes, edges = [], []
    for sec in sections:
        sec_node = {"id": sec["id"], "type": "section", "label": sec["title"],
                    "source": f"{os.path.basename(path)}:{sec['line']}", "as_of": sec.get("as_of"),
                    "profile": sec.get("profile", "personal")}
        if sec.get("kind"):
            # `<!-- type: ... -->` under the heading made this section itself an entity.
            sec_node["kind"] = sec["kind"]
            sec_node["kind_confidence"] = sec.get("kind_confidence", "stated")
        nodes.append(sec_node)
        for j, it in enumerate(sec["items"]):
            nid = f"{sec['id']}i{j}"
            nodes.append({"id": nid, "type": "claim", "label": it["text"][:160],
                          "detail": it["text"], "source": f"{os.path.basename(path)}:{it['line']}",
                          "as_of": sec.get("as_of"), "depth": it["depth"],
                          "profile": sec.get("profile", "personal")})
            edges.append({"from": nid, "type": "about", "to": sec["id"], "source": f"line {it['line']}"})
        for e in sec.get("entities", []):
            decision = confirmed_ids.get(e["id"])
            node = {"id": e["id"], "type": "entity", "label": humanize(e["id"]),
                    "source": f"{os.path.basename(path)}:{e['line']}", "as_of": sec.get("as_of"),
                    "profile": e.get("profile") or sec.get("profile", "personal"),
                    "section": sec["id"]}
            if e.get("kind"):
                node["kind"] = e["kind"]
                node["kind_confidence"] = "stated"
            elif decision:
                # An unmarked entity the owner accepted picks up a kind now.
                node["kind"] = decision.get("kind") or node["label"].lower().replace(" ", "_")
                node["kind_confidence"] = "stated"
            if (node.get("kind") == "asset" and e.get("role")):
                node["role"] = e["role"]
            nodes.append(node)
            edges.append({"from": e["id"], "type": "section_of", "to": sec["id"],
                          "source": f"{os.path.basename(path)}:{e['line']}", "confidence": "stated"})
    return meta, sections, nodes, edges


def person_id(name: str) -> str:
    """A person's id is their name, normalised — not the line they sit on.

    The app writes what the owner decided into decisions.json, keyed by id. A
    line number is not an identity: inserting one bullet above a person renaming
    them in the owner's eyes, so a decision made yesterday would silently attach
    to somebody else today. The name is the identity the record actually gives.
    """
    slug = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
    slug = re.sub(r"[^a-z0-9]+", "-", slug.lower()).strip("-")
    return f"person:{slug or 'unnamed'}"


def people_from(sections, nodes, edges, rejected_ids=None):
    """People are read from the record; aliases come from the head of their own bullet.

    Person ids are derived from the line they were introduced on, never from
    document order: a later decision store keys every entry by id, and removing
    a rejected person must not shift the ids of everyone else. A rejected id in
    [rejected_ids] is dropped here so it never gains a `mentions` or
    `co_mentions` edge in the first place — those edges are not retconned out.
    """
    rejected_ids = set(rejected_ids or ())
    found, order = {}, []
    for sec in sections:
        people_section = bool(PEOPLE_SECTION.search(sec["title"]))
        for it in sec["items"]:
            p = it.get("person")
            if not p:
                continue
            if not (people_section or ROLE_CUE.match((it.get("role") or "").strip())):
                continue
            key = p["name"].lower()
            cand_id = person_id(p["name"])
            # A decision written before ids became name-derived is keyed p<line>:
            # it still speaks for the person on that line.
            if cand_id in rejected_ids or f"p{it['person_line']}" in rejected_ids:
                # The proposal that pointed at this person was rejected: skip
                # them entirely so a stale `mentions` edge never lands.
                continue
            if key in found:
                for a in p["aliases"]:
                    if a not in found[key]["aliases"]:
                        found[key]["aliases"].append(a)
                continue
            rec = {"id": cand_id, "name": p["name"], "aliases": list(p["aliases"]),
                   "role": it.get("role", ""), "profile": it.get("person_profile", "personal"),
                   "line": it["person_line"], "claim_ids": [], "sections": []}
            found[key] = rec
            order.append(rec)

    # A first name is an alias only when exactly one person answers to it.
    first = {}
    for rec in order:
        tok = rec["name"].split()[0]
        first.setdefault(tok.lower(), []).append(rec)
    for tok, recs in first.items():
        if len(recs) == 1 and len(tok) > 2:
            alias = recs[0]["name"].split()[0]
            if alias not in recs[0]["aliases"] and alias != recs[0]["name"]:
                recs[0]["aliases"].append(alias)

    by_id = {n["id"]: n for n in nodes}
    for rec in order:
        names = sorted({rec["name"], *rec["aliases"]}, key=len, reverse=True)
        pat = re.compile(r"(?<![\w-])(" + "|".join(re.escape(n) for n in names) + r")(?![\w-])", re.I)
        owned, mentioned = [], []
        for nid, node in by_id.items():
            if node["type"] != "claim":
                continue
            # the bullet that introduces a person is what their page is made of
            if (node.get("source") or "").endswith(f":{rec['line']}"):
                owned.append(nid)
                continue
            if pat.search(node.get("detail") or node["label"]):
                mentioned.append(nid)
                edges.append({"from": nid, "type": "mentions", "to": rec["id"],
                              "source": node["source"], "confidence": "inferred"})
        # A person's page holds the claims ABOUT them. Being named inside somebody
        # else's claim is a mention, not their content: a line saying "cash from
        # helping JS" belongs to the owner's money, never to JS's page.
        rec["claim_ids"] = owned
        rec["mention_ids"] = mentioned
        for nid in rec["claim_ids"]:
            sec_id = by_id[nid]["id"].split("i")[0]
            if sec_id not in rec["sections"]:
                rec["sections"].append(sec_id)
        # a count and two dates, the way an entity carries mention_count and first/last seen
        rec["mentions"] = len(mentioned)
        stamps = sorted(by_id[nid].get("as_of") for nid in mentioned if by_id[nid].get("as_of"))
        rec["first_seen"] = stamps[0] if stamps else None
        rec["last_seen"] = stamps[-1] if stamps else None

    # Two people named in one claim were named together: weight is how many times,
    # and the claim ids are the "why", so the line can be checked instead of trusted.
    pair_claims = {}
    for rec in order:
        for nid in rec["claim_ids"] + rec.get("mention_ids", []):
            pair_claims.setdefault(nid, []).append(rec["id"])
    pairs = {}
    for nid, ids in pair_claims.items():
        if len(ids) < 2:
            continue
        for i in range(len(ids)):
            for j in range(i + 1, len(ids)):
                key = tuple(sorted((ids[i], ids[j])))
                entry = pairs.setdefault(key, {"claims": [], "stamps": []})
                entry["claims"].append(nid)
                stamp = by_id[nid].get("as_of")
                if stamp:
                    entry["stamps"].append(stamp)
    for (a, b), entry in sorted(pairs.items()):
        edges.append({"from": a, "to": b, "type": "co_mentions", "weight": len(entry["claims"]),
                      "claims": entry["claims"],
                      "last_cooccurred": max(entry["stamps"]) if entry["stamps"] else None,
                      "confidence": "inferred"})
    return order


SUBJECT = re.compile(r"^#\s+(.+?)\s+[—–-]\s+", re.M)


def subject_from(md_text, nodes):
    """Whose record this is.

    The title carries it (`# Dana Whitlock — working mindmap`). The subject is a node in
    the map like anyone else: without it the People page lists everyone the record talks
    about except the person it is about, which is the one thing a reader looks for first.
    """
    m = SUBJECT.search(md_text)
    if not m:
        return None
    name = m.group(1).strip()
    if not name:
        return None
    first = name.split()[0]
    hits = 0
    for n in nodes:
        if n["type"] != "claim":
            continue
        text = (n.get("detail") or n["label"] or "")
        if re.search(r"(?<![\w-])" + re.escape(first) + r"(?![\w-])", text, re.I):
            hits += 1
    return {"id": "me", "name": name, "mentions": hits}


def agent_from(md_text, md_path, sections, nodes, edges):
    """The agent's line is declared in the record, never inferred from it.

    `<!-- agent: Zoid -->` names the reader who maintains the record; `<!-- agent keeps: 9, 10 -->`
    says which sections are theirs to hold. Without the first marker there is no node, because
    assuming the reader is the keeper would be a guess about someone's arrangements.
    """
    m = AGENT.search(md_text)
    if not m:
        return None
    keeps_n = []
    keeps_prose = AGENT_KEEPS.search(md_text)
    if keeps_prose:
        for tok in keeps_prose.group(1).split(","):
            tok = tok.strip().lstrip("§#")
            if tok and tok not in keeps_n:
                keeps_n.append(tok)
    by_number = {sec["n"]: sec["id"] for sec in sections}
    for n in keeps_n:
        sid = by_number.get(n)
        if sid:
            edges.append({"from": "a0", "type": "keeps", "to": sid, "confidence": "stated"})
    rec = {"id": "a0", "name": m.group(1).strip(), "keeps": keeps_n}
    nodes.append({"id": "a0", "type": "agent", "label": rec["name"], "detail": rec["name"],
                  "source": os.path.basename(md_path), "as_of": None, "depth": 0})
    return rec


def resolve_vocabulary(md_path):
    """The type registry: env, then the record's own file, then the shipped default.

    A record that carries its own vocabulary keeps drawing the same way after the app
    changes; one that does not follows the app. The file actually read is recorded with
    its hash, so a drawing that changed can be traced to the palette or to the data.
    """
    here = os.path.dirname(os.path.abspath(__file__))
    candidates = [
        os.environ.get("PISTISAI_MINDMAP_TYPES"),
        os.path.join(os.path.dirname(os.path.abspath(md_path)), "types.json"),
        os.path.join(here, "types.default.json"),
    ]
    for path in candidates:
        if path and os.path.exists(path):
            raw = open(path, encoding="utf-8").read()
            return json.loads(raw), {"source": os.path.relpath(path, os.getcwd()) if path.startswith(os.getcwd()) else path,
                                     "sha256": hashlib.sha256(raw.encode()).hexdigest()[:16]}
    raise SystemExit("no vocabulary: types.json missing and tool/types.default.json absent")


def validate_kinds(sections, vocabulary, md_path):
    """A declared kind must be in the resolved vocabulary, or the build stops.

    A silent grey fallback would put a lie on the map — the owner typing a new kind
    must be told, not shown a dot the palette does not explain. The error names the
    file and the line so a one-line fix is not a search.
    """
    known = {e["type"] for e in vocabulary.get("entity_types", [])}
    file = os.path.basename(md_path)
    for sec in sections:
        # A `<!-- type: ... -->` under a heading carries its own line; the
        # section's own line is the heading, which would point at the wrong
        # place in the error.
        if sec.get("kind"):
            declared = [(sec.get("kind"), sec.get("kind_line") or sec.get("line"))]
        else:
            declared = []
        declared += [(e.get("kind"), e.get("line")) for e in sec.get("entities", [])]
        for kind, line in declared:
            if kind and kind not in known:
                raise SystemExit(
                    f"{file}:{line}: kind {kind!r} is not in the vocabulary"
                )


def proposals_from(sections, people, md_path, decisions=None):
    """Every build computes what the record left untyped, with its evidence line.

    Nothing is auto-accepted: a heuristic match (`**Name** — role`) and an entity
    marker without a `kind` both end up here as `proposed`, and only the owner
    confirms them. A confirmed or rejected decision removes the proposal from
    the queue: confirmed because it has folded into the next build as `stated`;
    rejected because the heuristic was wrong and the name does not belong.
    """
    decisions = decisions or {}
    out = []
    for rec in people:
        legacy = f"p{rec['line']}"
        decided = decisions.get(rec["id"], {}).get("decision") or \
            decisions.get(legacy, {}).get("decision")
        if decided in ("confirmed", "rejected"):
            continue
        out.append({"id": rec["id"], "kind": "person", "label": rec["name"],
                    "evidence": f"{os.path.basename(md_path)}:{rec['line']}",
                    "status": "proposed"})
    for sec in sections:
        for e in sec.get("entities", []):
            if e.get("kind"):
                continue
            if decisions.get(e["id"], {}).get("decision") in ("confirmed", "rejected"):
                continue
            out.append({"id": e["id"], "kind": None, "label": humanize(e["id"]),
                        "evidence": f"{os.path.basename(md_path)}:{e['line']}",
                        "status": "proposed"})
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description="Build graph.json from the mindmap record")
    default_md, default_tx, default_out = paths()
    ap.add_argument("--md", default=default_md, help="the record (markdown)")
    ap.add_argument("--tx", default=default_tx, help="transactions JSON, optional")
    ap.add_argument("--out", default=default_out, help="where to write graph.json (default: beside --md)")
    ap.add_argument("--propose", action="store_true",
                    help="print the untyped proposals for --md and write nothing")
    args = ap.parse_args(argv)

    md_path, tx_path = args.md, args.tx
    # Graph goes beside the record it was read from, never into some other
    # instance's directory: building a fixture must not overwrite a real map.
    out_path = args.out or os.path.join(os.path.dirname(os.path.abspath(md_path)), "graph.json")
    md = open(md_path, encoding="utf-8").read()
    decisions = load_decisions(md_path)
    rejected_ids = {eid for eid, d in decisions.items() if d["decision"] == "rejected"}
    confirmed_ids = {eid: d for eid, d in decisions.items() if d["decision"] == "confirmed"}
    meta, sections, nodes, edges = parse(md_path, confirmed_ids=confirmed_ids)
    vocabulary, vocab_meta = resolve_vocabulary(md_path)
    vocabulary = {**vocabulary, **vocab_meta}
    validate_kinds(sections, vocabulary, md_path)
    people = people_from(sections, nodes, edges, rejected_ids=rejected_ids)
    agent = agent_from(md, md_path, sections, nodes, edges)
    subject = subject_from(md, nodes)
    proposals = proposals_from(sections, people, md_path, decisions=decisions)
    if args.propose:
        print(json.dumps(proposals, indent=2, ensure_ascii=False))
        return
    for rec in people:
        # A confirmed proposal folds into the next build as `stated`: the
        # heuristic read a person, the owner accepted it, and from now on
        # nothing about that node is open. Persons are ordinary entities with
        # `type: "person"`; every field the People page used to read off
        # `people[]` rides on the node so there is one source of truth.
        decision = confirmed_ids.get(rec["id"]) or confirmed_ids.get(f"p{rec['line']}")
        confidence = "stated" if decision else "proposed"
        kind = decision["kind"] if decision and decision.get("kind") else "person"
        nodes.append({
            "id": rec["id"], "type": "person", "label": rec["name"],
            "kind": kind, "kind_confidence": confidence,
            # `detail` doubles as `role`: the People view reads role off the
            # node, and `detail` is the standard label/description slot.
            "detail": rec["role"],
            "source": f"{os.path.basename(md_path)}:{rec['line']}",
            "as_of": None, "profile": rec["profile"],
            "aliases": rec["aliases"],
            "line": rec["line"],
            "claim_ids": rec["claim_ids"],
            "sections": rec["sections"],
            "mentions": rec.get("mentions", len(rec["claim_ids"])),
            "first_seen": rec.get("first_seen"),
            "last_seen": rec.get("last_seen"),
        })
    tx = {}
    if tx_path and os.path.exists(tx_path):
        tx = json.load(open(tx_path, encoding="utf-8"))
    payload = {
        "schema": "pistisai.graph/1",
        "generated": dt.datetime.now().astimezone().isoformat(timespec="seconds"),
        "source": os.path.basename(md_path),
        "source_sha256": hashlib.sha256(md.encode()).hexdigest()[:16],
        "meta": meta,
        "sections": [{"n": s["n"], "title": s["title"], "count": len(s["items"]),
                      "profile": s.get("profile", "personal"),
                      "lens": s.get("lens", "map"),
                      "sources": s.get("sources", [])} for s in sections],
        "vocabulary": vocabulary,
        "subject": subject,
        "agent": agent,
        "proposals": proposals,
        "nodes": nodes,
        "edges": edges,
        "budget": {k: tx.get(k) for k in ("first", "last", "count", "tx")} if tx else None,
    }
    os.makedirs(os.path.dirname(out_path) or ".", exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))
    print(f"wrote {out_path} · {len(nodes)} nodes · {len(edges)} edges · {len(sections)} sections · "
          f"{len(people)} people · {len(proposals)} proposals · {os.path.getsize(out_path)//1024} KB")


if __name__ == "__main__":
    main()
