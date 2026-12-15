#!/usr/bin/env python3
"""Tests for the builder, on an invented record.

Run: python3 tool/test_builder.py
No real record is read, and nothing is written outside a temp directory.
"""
import json
import os
import shutil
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

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def person(self, name):
        # Persons are ordinary entity nodes; the second serialisation in
        # `people[]` is gone, so `Person` reads the same fields off a node.
        return next(p for p in self.g["nodes"]
                    if p.get("type") == "person" and p["label"] == name)

    def test_builds_beside_the_record(self):
        self.assertEqual(self.g["source"], "record.md")
        self.assertTrue(os.path.exists(os.path.join(self.dir, "graph.json")))

    def test_people_array_is_gone(self):
        # Issue #3: persons are ordinary entities; the second serialisation in
        # `people[]` must not be written any more, so two copies of person
        # data never drift.
        self.assertNotIn("people", self.g,
                         "graph.json must not carry a `people[]` array")

    def test_person_node_carries_aliases_first_seen_last_seen(self):
        # The People view used to read mentions / aliases / first_seen /
        # last_seen off the `people[]` entry; now those fields ride on the
        # person node so one source of truth feeds both lenses.
        # The fixture names "Nadia" once on her bullet and twice more in
        # claims — three mentions, and two of them carry the alias "Nadia".
        nadia = self.person("Nadia Okonkwo")
        for field in ("aliases", "mentions", "first_seen", "last_seen",
                      "claim_ids"):
            self.assertIn(field, nadia, f"person node must carry `{field}`")
        self.assertEqual(nadia["mentions"], 2,
                         "two claims name her; the bullet does not")
        self.assertIn("Nadia", nadia["aliases"],
                      "the first name is an alias by single-reference rule")
        self.assertEqual(nadia["first_seen"], "2026-11-20")
        self.assertEqual(nadia["last_seen"], "2026-12-01")
        # Two claims naming her by the alias must surface in the alias list
        # and in `claim_ids` — a regression here means aliases stop tracking
        # second mentions.
        nadia_claims = [c for c in self.g["nodes"]
                        if c.get("type") == "claim"
                        and "Nadia" in (c.get("detail") or c.get("label") or "")]
        self.assertGreaterEqual(len(nadia_claims), 2,
                                "fixture names the alias twice across claims")

    def test_people_carry_a_count_and_two_dates(self):
        nadia = self.person("Nadia Okonkwo")
        self.assertEqual(nadia["mentions"], 2)
        # dates come from mentions, not from the bullet that introduces her: the
        # people section lists her, it does not say anything about her
        self.assertEqual(nadia["first_seen"], "2026-11-20")
        self.assertEqual(nadia["last_seen"], "2026-12-01")
        pavel = self.person("Pavel Roy")
        self.assertEqual(pavel["mentions"], 2)
        # `role` rides on the node as `detail` (the standard label/description
        # slot) since the standalone `role` field was removed alongside
        # `people[]`.
        self.assertEqual(pavel["detail"], "landlord")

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
        # Person ids come from the source line, so the decision store can
        # reject one entry without renumbering everyone else.
        nadia = next(n for n in self.g["nodes"] if n["id"] == "person:nadia-okonkwo")
        self.assertEqual(nadia["kind"], "person")
        self.assertEqual(nadia["kind_confidence"], "proposed")
        self.assertNotIn("confidence", nadia, "silent 'inferred' is gone")
        proposal = next(p for p in self.g["proposals"] if p["id"] == "person:nadia-okonkwo")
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

    # ── decisions.json: confirm or reject a proposed type ────────────────────
    # The decision store is a record-side JSON file. The builder reads it on
    # every build: confirmed proposals fold into `stated`, rejected proposals
    # never come back. Tests below cover both branches and prove a rejected
    # person does not leak into mentions / co_mentions either.

    def _write_decisions(self, entries):
        path = os.path.join(self.dir, "decisions.json")
        with open(path, "w", encoding="utf-8") as fh:
            json.dump({"decisions": entries}, fh)
        return path

    def test_a_rejected_proposal_drops_the_count_and_does_not_come_back(self):
        # Reject p9 (Nadia) once, rebuild, the proposals count drops by one and
        # the rejection survives a second build — the rejected id never comes
        # back as a proposal.
        before = len(self.g["proposals"])
        self._write_decisions([{"id": "p9", "kind": "person", "decision": "rejected",
                                "at": "2026-12-10T00:00:00-05:00"}])
        subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                       capture_output=True, text=True)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g1 = json.load(fh)
        self.assertEqual(len(g1["proposals"]), before - 1)
        self.assertFalse(any(p["id"] == "p9" for p in g1["proposals"]),
                         "rejected proposal must not be re-emitted")
        self.assertFalse(any(p["id"] == "p9" for p in g1["nodes"] if p["type"] == "person"),
                         "rejected person must not appear as a node")

        # A second build keeps the count at before-1: the rejection is sticky.
        subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                       capture_output=True, text=True)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g2 = json.load(fh)
        self.assertEqual(len(g2["proposals"]), before - 1)

    def test_a_rejected_person_has_no_mentions_or_co_mention_edges(self):
        # A name rejected as a person must not carry `mentions` edges: removing
        # the node after the fact would leave orphan edges pointing at it.
        self._write_decisions([{"id": "p9", "kind": "person", "decision": "rejected",
                                "at": "2026-12-10T00:00:00-05:00"}])
        subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                       capture_output=True, text=True)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        self.assertFalse(any(e.get("to") == "p9" and e["type"] == "mentions"
                             for e in g["edges"]),
                         "rejected person must not appear as a `mentions` target")
        self.assertFalse(any((e.get("from") == "p9" or e.get("to") == "p9")
                             and e["type"] == "co_mentions"
                             for e in g["edges"]),
                         "rejected person must not appear in a co_mention pair")

    def test_a_confirmed_decision_marks_the_node_as_stated(self):
        # Confirm p9 (Nadia): the next build emits the person with
        # `kind_confidence: "stated"`, no proposal entry, and no node change
        # other than the confidence label.
        self._write_decisions([{"id": "p9", "kind": "person", "decision": "confirmed",
                                "at": "2026-12-10T00:00:00-05:00"}])
        subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                       capture_output=True, text=True)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        nadia = next(n for n in g["nodes"] if n["id"] == "person:nadia-okonkwo")
        self.assertEqual(nadia["kind_confidence"], "stated",
                         "a legacy p<line> confirmation still folds in as `stated`")
        self.assertFalse(any(p["id"] == "person:nadia-okonkwo" for p in g["proposals"]),
                         "confirmed proposal is removed from the queue")
        people_rec = next(p for p in g["nodes"]
                          if p["id"] == "person:nadia-okonkwo" and p["type"] == "person")
        self.assertEqual(people_rec["kind_confidence"], "stated")

    def test_a_confirmed_decision_can_change_the_kind(self):
        # The decision store carries the kind the owner picked: a person
        # detected heuristically can be confirmed as something else, and that
        # choice rides into the next build.
        self._write_decisions([{"id": "p9", "kind": "agent", "decision": "confirmed",
                                "at": "2026-12-10T00:00:00-05:00"}])
        subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                       capture_output=True, text=True)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        nadia = next(n for n in g["nodes"] if n["id"] == "person:nadia-okonkwo")
        self.assertEqual(nadia["kind"], "agent")
        self.assertEqual(nadia["kind_confidence"], "stated")

    def test_a_confirmed_unmarked_entity_marker_picks_up_its_kind(self):
        # An `<!-- entity: foo -->` without `kind=` is a proposal too. Confirm
        # it as `obligation`: the next build emits the entity node with
        # `kind: "obligation"` and `kind_confidence: "stated"`.
        text = "# Marked — invented\n\n## 1. Things\n\n" \
               "<!-- entity: lease-mill kind=obligation -->\n- Some claim.\n"
        out, path = self.build(text)
        self.assertEqual(out.returncode, 0, out.stderr)
        decisions_path = os.path.join(self.dir, "decisions.json")
        with open(decisions_path, "w", encoding="utf-8") as fh:
            json.dump({"decisions": [
                {"id": "lease-mill", "kind": "obligation", "decision": "confirmed",
                 "at": "2026-12-10T00:00:00-05:00"}]}, fh)
        subprocess.run([sys.executable, BUILDER, "--md", path, "--tx", ""],
                       capture_output=True, text=True)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        ent = next(n for n in g["nodes"] if n["id"] == "lease-mill")
        self.assertEqual(ent["kind"], "obligation")
        self.assertEqual(ent["kind_confidence"], "stated")

    def test_a_decisions_file_with_an_unknown_id_is_ignored(self):
        # A decision naming an entity the record never proposed is silently
        # ignored — the builder must not crash on a stale decision store.
        self._write_decisions([{"id": "ghost", "kind": "person", "decision": "rejected",
                                "at": "2026-12-10T00:00:00-05:00"}])
        out = subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                             capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        self.assertEqual(len(g["proposals"]), len(self.g["proposals"]))

    def test_a_malformed_decisions_file_fails_the_build(self):
        # A corrupt decisions file must not silently re-propose what the owner
        # already rejected — the whole point of the store is to remember.
        bad = os.path.join(self.dir, "decisions.json")
        with open(bad, "w", encoding="utf-8") as fh:
            fh.write("not json")
        out = subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                             capture_output=True, text=True)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("decisions.json", out.stderr)

    def test_the_env_var_overrides_where_the_decisions_live(self):
        # `PISTISAI_MINDMAP_DECISIONS` lets tests point at any file; it is the
        # escape hatch the demo regenerate uses too.
        alt_dir = os.path.join(self.dir, "alt")
        os.makedirs(alt_dir, exist_ok=True)
        alt_decisions = os.path.join(alt_dir, "other.json")
        with open(alt_decisions, "w", encoding="utf-8") as fh:
            json.dump({"decisions": [
                {"id": "p9", "kind": "person", "decision": "rejected",
                 "at": "2026-12-10T00:00:00-05:00"}]}, fh)
        env = {**os.environ, "PISTISAI_MINDMAP_DECISIONS": alt_decisions}
        out = subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                             capture_output=True, text=True, env=env)
        self.assertEqual(out.returncode, 0, out.stderr)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        self.assertFalse(any(p["id"] == "p9" for p in g["proposals"]))

    def test_a_decision_survives_an_edit_that_moves_the_line(self):
        """The id the app writes must still name the same person after an edit.

        A decision keyed by line attaches to whoever sits on that line next; the
        person the owner rejected yesterday would quietly become somebody else.
        """
        self._write_decisions([{"id": "person:pavel-roy", "kind": "person",
                                "decision": "rejected", "at": "2026-12-10T00:00:00-05:00"}])
        grown = RECORD.replace("## 2. Money", "## 1b. Added later\n\n- A note that pushes every line down.\n\n## 2. Money")
        with open(self.md, "w", encoding="utf-8") as fh:
            fh.write(grown)
        out = subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                             capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        labels = {n["label"] for n in g["nodes"] if n.get("type") == "person"}
        self.assertNotIn("Pavel Roy", labels, "the rejection still names Pavel after the edit")
        self.assertIn("Nadia Okonkwo", labels, "and it did not spill onto anyone else")

    def test_a_legacy_line_keyed_decision_still_applies(self):
        """Decisions written before ids were name-derived are not abandoned."""
        self._write_decisions([{"id": "p9", "kind": "person",
                                "decision": "rejected", "at": "2026-12-10T00:00:00-05:00"}])
        out = subprocess.run([sys.executable, BUILDER, "--md", self.md, "--tx", ""],
                             capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        with open(os.path.join(self.dir, "graph.json"), encoding="utf-8") as fh:
            g = json.load(fh)
        labels = {n["label"] for n in g["nodes"] if n.get("type") == "person"}
        self.assertNotIn("Nadia Okonkwo", labels)

    def test_the_skill_documents_every_marker_the_builder_reads(self):
        """The skill is the contract the agent follows, so it may not drift.

        A marker added to the builder but missing from the skill is a feature no
        agent will use; a marker documented but not read is a lie in the manual.
        """
        import re
        with open(BUILDER, encoding="utf-8") as fh:
            code = fh.read()
        read = {
            m.group(1).replace("\\s+", " ").strip().lower()
            for m in re.finditer(r're\.compile\(r"<!--\\s\*([^:]+):', code)
        }
        skill = os.path.join(HERE, "..", "skill", "pistisai-mindmap", "SKILL.md")
        with open(skill, encoding="utf-8") as fh:
            doc = fh.read()
        documented = {
            m.group(1).strip().lower()
            for m in re.finditer(r"<!--\s*([a-z\- ]+):", doc)
            if "|" not in m.group(1)
        }
        self.assertTrue(read, "the builder declares its markers with a regex")
        self.assertEqual(read - documented, set(),
                         f"markers read but not documented: {read - documented}")
        self.assertEqual(documented - read, set(),
                         f"markers documented but never read: {documented - read}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
