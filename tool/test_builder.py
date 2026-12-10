#!/usr/bin/env python3
"""Tests for the builder, on an invented record.

Run: python3 tool/test_builder.py
No real record is read, and nothing is written outside a temp directory.
"""
import json
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
BUILDER = os.path.join(HERE, "mindmap-graph.py")

RECORD = """# Test Record — invented

<!-- agent: Warden -->
<!-- agent keeps: 1, 3 -->

## 1. The people
<!-- as-of: 2026-12-08 -->

- **Nadia Okonkwo** — bookkeeper
- **Pavel Roy** — landlord

## 2. Money
<!-- as-of: 2026-12-01 -->

- Two invoices are unpaid; Nadia Okonkwo flagged them for the week.
- Pavel Roy sent a rent notice.

## 3. Open questions
<!-- as-of: 2026-11-20 -->

- Nadia Okonkwo and Pavel Roy will meet about the rent on Friday.
"""


class BuilderTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="mindmap-builder-")
        self.md = os.path.join(self.dir, "record.md")
        with open(self.md, "w", encoding="utf-8") as fh:
            fh.write(RECORD)
        out = subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                             capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            self.g = json.load(fh)

    def person(self, name):
        return next(p for p in self.g["people"] if p["name"] == name)

    def test_builds_beside_the_record(self):
        self.assertEqual(self.g["source"], "record.md")
        self.assertTrue(os.path.exists(os.path.join(self.dir, "graph.json")))

    def test_people_carry_a_count_and_two_dates(self):
        nadia = self.person("Nadia Okonkwo")
        self.assertEqual(nadia["mentions"], 2)
        # dates come from mentions, not from the bullet that introduces her: the
        # people section lists her, it does not say anything about her
        self.assertEqual(nadia["first_seen"], "2026-11-20")
        self.assertEqual(nadia["last_seen"], "2026-12-01")
        pavel = self.person("Pavel Roy")
        self.assertEqual(pavel["mentions"], 2)
        self.assertEqual(pavel["role"], "landlord")

    def test_two_names_in_one_claim_make_a_weighted_edge(self):
        pairs = [e for e in self.g["edges"] if e["type"] == "co_mentions"]
        self.assertEqual(len(pairs), 1)
        edge = pairs[0]
        self.assertEqual(edge["weight"], 1)
        self.assertEqual(edge["confidence"], "inferred")
        self.assertEqual(len(edge["claims"]), 1)
        self.assertEqual(edge["last_cooccurred"], "2026-11-20")

    def test_a_claim_naming_one_person_makes_no_pair(self):
        claims = [e for e in self.g["edges"] if e["type"] == "co_mentions"]
        ids = {c for e in claims for c in e["claims"]}
        money_claims = {n["id"] for n in self.g["nodes"]
                        if n["type"] == "claim" and n["source"].startswith("record.md:1") and
                        ("invoices" in n["detail"] or "rent notice" in n["detail"])}
        self.assertTrue(money_claims)
        self.assertFalse(ids & money_claims)

    def test_the_agent_is_declared_not_assumed(self):
        self.assertEqual(self.g["agent"]["name"], "Warden")
        keeps = [e for e in self.g["edges"] if e["type"] == "keeps"]
        self.assertEqual(len(keeps), 2)
        self.assertTrue(all(e["from"] == "a0" and e["confidence"] == "stated" for e in keeps))
        sec_ids = {n["id"] for n in self.g["nodes"] if n["type"] == "section"}
        self.assertTrue({e["to"] for e in keeps} <= sec_ids)
        self.assertEqual(self.g["agent"]["keeps"], ["1", "3"])
        node = next(n for n in self.g["nodes"] if n["id"] == "a0")
        self.assertEqual(node["type"], "agent")

    def test_no_agent_marker_means_no_agent(self):
        plain = os.path.join(self.dir, "plain.md")
        with open(plain, "w", encoding="utf-8") as fh:
            fh.write("## 1. One\n\n- A single claim.\n")
        out = subprocess.run([sys.executable, BUILDER, "--md", plain],
                             capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        self.assertIsNone(g["agent"])
        self.assertFalse([e for e in g["edges"] if e["type"] == "keeps"])

    def test_a_record_without_its_own_vocabulary_uses_the_shipped_default(self):
        vocab = self.g["vocabulary"]
        self.assertEqual(vocab["schema"], "pistisai.types/1")
        self.assertEqual(len(vocab["entity_types"]), 6)
        self.assertEqual(vocab["max_visible_entity_types"], 6)
        self.assertEqual([r["type"] for r in vocab["relation_types"]],
                         ["owes", "part_of", "evidenced_by"])
        self.assertEqual(vocab["cooccurrence"]["style"], "dashed")
        self.assertTrue(vocab["sha256"], "the file read must be identified by its hash")

    def test_a_record_may_carry_its_own_vocabulary_and_it_wins(self):
        import json as _json
        own = {"schema": "pistisai.types/1", "max_visible_entity_types": 6,
               "entity_types": self.g["vocabulary"]["entity_types"] + [
                   {"type": "licence", "label": "Licence", "hue": 300, "shape": "octagon"}],
               "relation_types": self.g["vocabulary"]["relation_types"],
               "cooccurrence": self.g["vocabulary"]["cooccurrence"], "asset_roles": ["durable", "evidence"]}
        path = os.path.join(self.dir, "types.json")
        with open(path, "w", encoding="utf-8") as fh:
            _json.dump(own, fh)
        subprocess.run([sys.executable, BUILDER, "--md", self.md], capture_output=True, text=True)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = _json.load(fh)
        kinds = [e["type"] for e in g["vocabulary"]["entity_types"]]
        self.assertIn("licence", kinds)
        self.assertTrue(g["vocabulary"]["source"].endswith("types.json"))
        self.assertNotEqual(g["vocabulary"]["sha256"], self.g["vocabulary"]["sha256"])

    def test_sources_name_the_record_that_was_read(self):
        for n in self.g["nodes"]:
            self.assertNotIn("christopher", (n.get("source") or "").lower())
            self.assertIn("record.md", n["source"])

    def build(self, text, name="record.md"):
        path = os.path.join(self.dir, name)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        out = subprocess.run([sys.executable, BUILDER, "--md", path, "--tx", ""],
                             capture_output=True, text=True)
        return out, path

    def test_a_marker_produces_a_stated_entity_with_kind_and_section_of(self):
        text = "# Marked — invented\n\n## 1. Things\n<!-- type: money -->\n\n" \
               "- The lease, renewed yearly. <!-- entity: lease-mill kind=obligation -->\n"
        out, path = self.build(text)
        self.assertEqual(out.returncode, 0, out.stderr)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        sec = next(n for n in g["nodes"] if n["id"] == "s0")
        self.assertEqual(sec["type"], "section")
        self.assertEqual(sec["kind"], "money")
        self.assertEqual(sec["kind_confidence"], "stated")
        ent = next(n for n in g["nodes"] if n["id"] == "lease-mill")
        self.assertEqual(ent["type"], "entity")
        self.assertEqual(ent["kind"], "obligation")
        self.assertEqual(ent["kind_confidence"], "stated")
        self.assertNotIn("role", ent, "role is asset-only; an obligation carries none")
        links = [e for e in g["edges"] if e["type"] == "section_of" and e["from"] == "lease-mill"]
        self.assertEqual(len(links), 1)
        self.assertEqual(links[0]["to"], "s0")
        self.assertEqual(links[0]["confidence"], "stated")

    def test_an_asset_marker_carries_its_role(self):
        text = "## 1. Things\n\n<!-- entity: lease-pdf kind=asset role=evidence -->\n"
        out, _ = self.build(text)
        self.assertEqual(out.returncode, 0, out.stderr)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        ent = next(n for n in g["nodes"] if n["id"] == "lease-pdf")
        self.assertEqual(ent["kind"], "asset")
        self.assertEqual(ent["role"], "evidence")

    def test_a_heuristic_match_is_proposed_never_stated(self):
        nadia = next(n for n in self.g["nodes"] if n["id"] == "p0")
        self.assertEqual(nadia["kind"], "person")
        self.assertEqual(nadia["kind_confidence"], "proposed")
        self.assertNotIn("confidence", nadia, "silent 'inferred' is gone")
        proposal = next(p for p in self.g["proposals"] if p["id"] == "p0")
        self.assertEqual(proposal["status"], "proposed")
        self.assertEqual(proposal["kind"], "person")
        self.assertTrue(proposal["evidence"].startswith("record.md:"))

    def test_propose_prints_without_writing(self):
        d = os.path.join(self.dir, "propose")
        os.makedirs(d, exist_ok=True)
        path = os.path.join(d, "record.md")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(RECORD)
        out = subprocess.run([sys.executable, BUILDER, "--md", path, "--propose"],
                             capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("Nadia Okonkwo", out.stdout)
        self.assertIn("proposed", out.stdout)
        self.assertFalse(os.path.exists(os.path.join(d, "graph.json")),
                         "--propose must print, not write")

    def test_an_unknown_kind_fails_the_build_naming_kind_and_file(self):
        d = os.path.join(self.dir, "badkind")
        os.makedirs(d, exist_ok=True)
        path = os.path.join(d, "odd.md")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("## 1. Things\n<!-- type: sprocket -->\n\n- a line\n")
        out = subprocess.run([sys.executable, BUILDER, "--md", path],
                             capture_output=True, text=True)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("sprocket", out.stderr)
        self.assertIn("odd.md", out.stderr)
        self.assertFalse(os.path.exists(os.path.join(d, "graph.json")))

    def test_every_marker_kind_must_be_known(self):
        d = os.path.join(self.dir, "badkind2")
        os.makedirs(d, exist_ok=True)
        path = os.path.join(d, "odd2.md")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("## 1. Things\n\n<!-- entity: widget kind=gadget -->\n")
        out = subprocess.run([sys.executable, BUILDER, "--md", path],
                             capture_output=True, text=True)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("gadget", out.stderr)
        self.assertIn("odd2.md", out.stderr)

    def test_every_build_writes_a_graph_schema(self):
        # Phase 4 — the loader refuses a graph whose `schema` it does not know.
        # Without this stamp a newer builder and an older app would silently disagree.
        self.assertEqual(self.g["schema"], "pistisai.graph/1")

    def test_unknown_kind_quotes_the_exact_message(self):
        # `file:line: kind 'x' is not in the vocabulary` — the file and the
        # line, not just the kind. A one-line fix must not become a search.
        d = os.path.join(self.dir, "msgloc")
        os.makedirs(d, exist_ok=True)
        path = os.path.join(d, "loc.md")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("## 1. Things\n<!-- type: sprocket -->\n\n- a line\n")
        out = subprocess.run([sys.executable, BUILDER, "--md", path],
                             capture_output=True, text=True)
        self.assertNotEqual(out.returncode, 0)
        # The first comment is on line 2 of the record; the kind is sprocket.
        self.assertIn("loc.md:2: kind 'sprocket' is not in the vocabulary", out.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
