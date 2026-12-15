# Typed Entity & Link Schema — Design Roadmap

PistisAI mindmap moves from a **structural** graph (sections → claims → auto-detected
people) to a **typed** graph in which every entity carries a declared or confirmed type and
every relation either names a stated fact or is an honest co-occurrence. This roadmap is
concrete about file paths, field names, phase boundaries, and acceptance tests that can
actually fail.

## Fixed inputs (owner decisions — treated as law)

1. The entity/link **type system lives in PistisAI core**; the mindmap only reads it.
2. Types are **declared in the record where possible**; the agent may **propose** a type with
   evidence and the **owner confirms** it. Nothing is silently inferred.
3. The vocabulary is **small and closed, extendable by extension** — not a fork of the schema.
4. The first question the map answers is **"who and what is involved in a thing"**.
5. A type renders as **hue + shape + label together**, capped at **six visible types**.

Plus the honesty property borrowed from Hindsight: a co-occurrence edge only claims "mentioned
together N times", never a relationship.

## Scope note (assumption to verify)

Only this repo (`pistisai-mindmap`) is visible in this task; the PistisAI **core** repo is
not. Do not hard-code a cross-repo path. The integration boundary is a **single contract file**
in the record directory, produced by core, read by the local builder. The roadmap defines that
file's shape and who lands it; core's internals are out of scope here.

## Current state (concrete, so the diff is checkable)

**Builder — `tool/mindmap-graph.py`** emits `graph.json` beside the record:

- `sections[]` → `{n, title, count, profile, lens, sources[{label,url}]}`
- `nodes[]` → `{id, type, label, detail, source, as_of, depth, profile, confidence, aliases}`
  where `type ∈ {section, claim, person, agent}` — **structural only, no semantic type**.
- `edges[]` → `{from, type, to, confidence, weight, claims, last_cooccurred}` with
  `type ∈ {about, mentions, co_mentions, keeps}`, `confidence ∈ {stated, inferred}`.
- `people[]` (**a second copy of the person nodes**), `subject`, `agent`, `budget`, `meta`.
- Person detection (`people_from`) reads `**Name** — role` bullets in people-shaped sections or
  role-cue sections and assigns `type: person` **inferred** — this is today's silent inference.

**Renderer — `lib/main.dart`, `lib/src/cartography_3d.dart`:**

- `cartoKindColor(String kind)` (`cartography_3d.dart:42`) hard-codes three hues:
  `person`→`0xFFE8C36A`, `agent`→`0xFF4FD1C5`, else→`0xFF7FB0F0`. **Hue only; no shape, no
  label channel; unknown kinds silently fall through to blue.**
- Nodes are always `canvas.drawCircle(...)` (`cartography_3d.dart:512`) — shape is not
  implemented at all.
- Legend is positional: `legend: const [('person','person')]` (People) and
  `const [('section','section')]` (Map) — a per-view constant, not derived from types.
- `CartoNode.kind` currently holds a structural token, not a semantic type.
- **Cards|Graph switch is in two different places**: Map puts `viewChips(...)` in the LensBar
  (`main.dart:1032`), People puts it in the `_PeopleGraph` header (`main.dart:1244`). This is
  the exact UI inconsistency the owner flagged.
- `GraphData.load` filters nodes with hard-coded string equality
  (`n['type'] == 'claim'`, `.startsWith('${sid}i')`, `raw['type'] == 'co_mentions'`). These
  bind the renderer to today's structural strings.

## Target contract (the schema, exact field names)

### `types.json` — the core-owned vocabulary, landed in the record directory

```json
{
  "schema": "pistisai.types/1",
  "max_visible_entity_types": 6,
  "entity_types": [
    {"type": "person",       "label": "Person",       "hue": 45,  "shape": "circle"},
    {"type": "organisation", "label": "Organisation", "hue": 205, "shape": "diamond"},
    {"type": "obligation",   "label": "Obligation",   "hue": 352, "shape": "hexagon"},
    {"type": "money",        "label": "Money",        "hue": 120, "shape": "square"},
    {"type": "asset",        "label": "Asset",        "hue": 272, "shape": "triangle"},
    {"type": "place",        "label": "Place",        "hue": 25,  "shape": "pentagon"}
  ],
  "relation_types": [
    {"type": "owes",         "label": "owes",        "style": "solid", "reverse": "owed by"},
    {"type": "paid_by",      "label": "paid by",     "style": "solid"},
    {"type": "part_of",      "label": "part of",     "style": "solid"},
    {"type": "located_at",   "label": "located at",  "style": "solid"},
    {"type": "evidenced_by", "label": "evidenced by","style": "solid"},
    {"type": "signed_by",    "label": "signed by",   "style": "solid"}
  ],
  "cooccurrence": {"type": "co_mentions", "label": "mentioned with", "style": "dashed"}
}
```

- `hue` (degrees) and `shape` ride with the type **in core**, so the colour/shape mapping is
  data, not a renderer constant. Six `entity_types` is the closed core; core may register more
  but `max_visible_entity_types` = 6 is a hard contract, not a renderer hint.
- `cooccurrence` is deliberately **not** a `relation_type`: it is the one honest, inferred link.

### Record markers — extend the existing comment-marker set in `tool/mindmap-graph.py`

| marker | on | effect |
|---|---|---|
| `<!-- type: organisation -->` | directly under a `## ` heading | the section's subject entity is `organisation`, `kind_confidence: "stated"` |
| `<!-- type: person -->` | trailing an item line | the entity that line introduces is `person`, `kind_confidence: "stated"` |
| `<!-- relates: owes §4 -->` | under a heading or item | a typed `owes` edge from this entity to §4's entity, `confidence: "stated"` |

`profile:`, `lens:`, `as-of:`, `agent:`, `agent keeps:` are unchanged.

### `proposals.json` — the agent's propose→confirm channel (record directory)

```json
{"proposals": [
  {"entity_ref": "p3", "entity": "Yves Bergeron", "type": "person",
   "evidence": "record.md:34", "by": "Zoid", "at": "2026-12-10T00:00:00-05:00",
   "state": "pending"}
]}
```

`state ∈ {pending, accepted, rejected}`. `accepted` folds into the next build as
`kind_confidence: "confirmed"`; `pending` emits `"proposed"`; `rejected` emits nothing.

### `graph.json` v1 additions (non-breaking)

- Top level: `"vocabulary"` = the **resolved** registry embedded by the builder
  (`entity_types`, `relation_types`, `cooccurrence`, `max_visible_entity_types`, plus
  `source: "types.json"` and `sha256` of the file actually read). The app reads one file, so
  there is no second fetch and no second drift point.
- Every node gains `"kind"` (an `entity_types.type` id, or `null`) and `"kind_confidence"`
  (`"stated" | "proposed" | "confirmed"` — absent when kind is null).
- `edges[]` may carry typed relations: `"type": <relation_id>`, `"confidence":
  "stated" | "confirmed"`, and **required** `"source": "file:line"`. A relation edge with no
  source line, or with `confidence: "inferred"`, is a build error.
- Confidence enum extends to `stated | proposed | confirmed | inferred`; `inferred` remains
  legal **only** for `co_mentions` (and the existing `mentions`/person-detection edges).

## Owner decisions that changed the roadmap (2026-12-10)

**1. Sections are hybrid: container by default, entity when declared.**
An `entity` is one concept. It may be marked inside a section (`<!-- entity: lease -->`) or a
section may itself be an entity (`<!-- type: obligation -->` under the heading). A record with
zero marked entities still renders typed — its sections carry the kinds; a record with entities
renders with precision. `section_of` is an ordinary relation, not a parent pointer. The records
become **projections over one store** — by section, by kind, by entity, by time — so different
views sort the same truth instead of copying it. Consequence for phase 4: `people[]` is a second
copy of person nodes and must be deleted in the same release that stops reading it; persons are
entities with `kind: person`, nothing more.

**2. Documents are assets with a role, not a seventh kind.**
`asset` carries `role: durable | evidence`. The lease PDF, a bank statement and an insurance
certificate are assets of role `evidence`; the van and the bench are `durable`. What makes them
useful is the relation, not the kind: `evidenced_by` points an obligation at a document, which
is what answers "which obligations have nothing behind them". A seventh kind earns its slot only
if documents need their own retention lifecycle or series identity (hundreds of monthly
statements as one thing); until then the role filter does the job in one line.

**3. Relation verbs start at three.** `owes`, `part_of`, `evidenced_by`, plus the dashed
`co_mentions` that claims nothing. `paid_by`, `located_at`, `signed_by` are added when a record
asks for them, through the same registry — not guessed in advance.

**4. The vocabulary resolves install-default, then per-record override (decision 3).**
`types.json` ships with the install (`~/.config/pistisai-mindmap/types.json`, or the seed bundled
with the app). A record directory may carry its own `types.json`, and when it does, it wins for
that record only. The builder records `vocabulary: {source, sha256}` in `graph.json`, so a
mismatch between two drawings of the same record is traceable to the file that was read.

Rules that make the precedence real rather than documented:
- A marker whose kind is not in the resolved vocabulary is a **build error**, never a silent
  grey fallback.
- A record with an override keeps working after a core upgrade, even if core renames or drops a
  kind — that is why the override exists.
- A record without an override follows core, so a new default arrival is not a per-record chore.
- The hash is what makes "the map changed" answerable: data unchanged + hash changed = the
  palette moved, not the record.

**5. Proposals run every build and on request (decision 4).**
Every build computes proposals — an entity without a declared kind, with its line as evidence —
and writes them into `graph.json` as `kind_confidence: "proposed"`. Nothing is auto-accepted. An
explicit run (`mindmap-graph.py --propose`) produces the same list on demand, so a person can ask
"what does this record leave untyped" without rebuilding. Only an accepted proposal becomes
`confirmed`; a rejected one is remembered and never re-proposed, matching the human-rejection
rule used for memory. Views ignore proposals; the confirmation is inline, not a tab: the
`proposed` badge and its evidence line ride on the node itself, and `NodeInspector` (on the 3D
graph) and the section/person card carry the confirm/reject action. There is no **Untyped**
review screen — an unconfirmed type is visible on the thing it belongs to, which is the only
place the owner would look for it. Bounded by design: the map stays honest, and the queue never
becomes a second inbox.

**Phase-list deltas:** phase 1 gains entity markers (`entity:`, `type:` on a heading) and the
`role` field on assets; phase 2's six-type legend keeps `asset` as one entry whether the node is
a van or a lease, with the role shown in the inspector rather than by a seventh colour;
phase 3's involvement answer queries relations rather than reading a prebuilt structure, and is
rendered in `NodeInspector` rather than as a tab.

## Phases

### Phase 0 — Vocabulary contract and seed (core + builder)

- Ship `tool/types.default.json` as the seed (a copy of the contract above). This is what a
  fresh install uses until core lands a real `types.json`.
- `tool/mindmap-graph.py`: resolve `PISTISAI_MINDMAP_TYPES` → `types.json` → seed, hash the
  file read, embed the result in `graph.json["vocabulary"]`.
- **Exit:** `graph.json` always carries a non-empty `vocabulary`; `vocabulary.sha256` matches
  the file that was read.
- **Failing tests** (`tool/test_builder.py`): (a) no `types.json` present → seed is used,
  `vocabulary.entity_types` has length 6; (b) a `types.json` with 8 entity types still yields
  `max_visible_entity_types == 6` and the builder refuses to embed more than 6 *visible*
  (`entity_types` embedded may exceed 6, but the renderer-side cap field is 6); (c) tampering
  `types.json` changes `vocabulary.sha256` and the builder reports a regeneration, it does not
  silently re-use a stale hash.

### Phase 1 — Typed entities with provenance (`tool/mindmap-graph.py`)

- Parse the new `type:` and `relates:` markers; emit `kind` + `kind_confidence: "stated"`.
- Convert `people_from`'s person detection into a **proposer**: a detected
  `**Name** — role` entity emits `kind: "person"`, `kind_confidence: "proposed"`, and appends a
  `pending` entry (with `evidence` = its line ref, `by` = the declared agent or empty) to
  `proposals.json`. Never `stated`.
- Fold `accepted` proposals to `confirmed`; leave `people[]` intact (renderer still reads it)
  so the demo and existing tests do not break mid-flight.
- **Exit:** no code path assigns a semantic `kind` without either a `type:` marker or a
  proposal. `proposals.json` is written only when there is something to propose.
- **Failing tests**: (a) `<!-- type: organisation -->` under §3 produces every §3 entity node
  with `kind == "organisation"` and `kind_confidence == "stated"`; (b) an introduced person
  with no marker yields `kind == "person"` and `kind_confidence == "proposed"`, and
  `proposals.json` holds exactly one `pending` item for that name with the correct `evidence`
  line; (c) marking that item `accepted` and rebuilding yields `kind_confidence == "confirmed"`;
  (d) **negative**: a claim that only *mentions* a name (never introduced) does not gain a
  typed entity node — grep the output for any `kind` value that did not come from a marker or
  proposal.

### Phase 2 — Renderer: hue + shape + label, six cap, confidence badge, unified switch

- New `lib/src/type_registry.dart`: parse `graph.json["vocabulary"]` into a lookup
  `TypeVisual lookType(String kind)` → `{color, shape, label}`; unknown kind returns an
  explicit `untyped` visual, not a silent blue.
- `lib/src/cartography_3d.dart`: replace `cartoKindColor` with the registry lookup; add
  `_drawShape(...)` for circle/diamond/square/triangle/pentagon/hexagon (a `Path`, mirroring
  the current `drawCircle`); draw **shape outline in the type's hue** and keep the label pill.
- Legend: derive from the distinct `kind`s present in the current view, capped at
  `max_visible_entity_types`; a 7th+ distinct type collapses to a grey `other` entry that still
  shows its **label** text.
- `lib/main.dart`: `CartoNode.kind` = semantic type id, add `CartoNode.confidence`; show a
  `stated`/`proposed`/`confirmed` badge (and `untyped`) in `_NodeInspector` and the hover card.
- Unify the Cards|Graph switch: extract `viewChips` into one `ViewSwitcher` component and put
  it in the **same LensBar slot** for Map and People. The involvement answer has no switcher of
  its own — it is a section of `NodeInspector`.
- **Failing tests** (`test/`): (a) a view with six distinct entity types shows exactly six
  legend entries and six distinct shapes; (b) seven distinct types → six + a labelled `other`;
  (c) `lookType('organisation').shape == diamond` and ≠ `lookType('person').shape` — shape is
  the registry's, not hard-coded; (d) colour and shape are never the only channel: for each
  visible type the label string appears in the legend or inspector; (e) a `proposed` node
  renders the `proposed` badge, a `null`-kind node renders `untyped`, never a guessed colour;
  (f) the `ViewSwitcher` widget is found at the same screen role in Map and People, and
  `NodeInspector` is the one place the involvement answer and the confirm/reject action live
  (drives the owner's "why is it in a different place" fix).

### Phase 3 — Involvement inline (the "who and what" question) + honest relations

- Inside `NodeInspector` (projection, not a second data copy and not a tab): given the selected
  `subject`, draw every entity one hop away through **all** edge types, nodes coloured/shaped by
  `kind`, lines styled by `relation_types[].style` / `cooccurrence.style`, sized by count,
  click-to-expand reusing the same inspector. This is the direct answer to "who and what is
  involved in this thing", and it is computed in the renderer from `nodes[]` + `edges[]` — **no
  new builder structure** (a builder-emitted copy would be a third source of truth). The cards
  show the same list on the section/person card, so the answer is where the thing is.
- Emit typed relations from `relates:` markers and accepted proposals; `owes`/`paid_by`/etc.
  carry `confidence: stated|confirmed` and a required `source`.
- **Failing tests**: (a) `<!-- relates: owes §4 -->` yields exactly one `owes` edge
  `confidence == "stated"` with a non-empty `source`; (b) the involvement projection for the
  demo subject lists the same members as a manual traversal of `nodes`+`edges` (no missing,
  no phantom); (c) a relation edge hand-edited to `confidence: "inferred"` is rejected by the
  builder; (d) `co_mentions` edges are drawn dashed while `stated` relations are solid, and an
  inspector row shows the relation label (`owes`) plus its source line; (e) no route/tab named
  `untyped` or `involves` exists — the two questions are reachable only by selecting a node or card.

### Phase 4 — Hardening, schema guard, provenance of the derived artifact

- Add a `schema` version string to `graph.json`; the renderer warns loudly on unknown
  `kind`/`kind_confidence`/relation `type` values instead of defaulting to blue.
- Collapse the `people[]` ↔ `nodes[type:person]` duplication: renderer reads persons from
  `nodes[]` once `kind_confidence` is carried there; delete `people[]` in the same release that
  stops reading it (never run both).
- Regenerate `data/graph.sample.json` and the demo via `tool/make_demo_tx.py` so the sample
  carries `vocabulary` and `kind_confidence`; screenshots stay reproducible.
- **Backup note (adjacent, not this repo's job):** `graph.json` and `sources.json` are derived
  and re-buildable; the files that must be backed up are `record.md`, `proposals.json`, and
  `types.json`. The Hindsight memory-bank DB backup requested cross-channel lives in the
  Hindsight stack, not in `pistisai-mindmap`.
- **Failing tests**: (a) build from `data/demo-record.md` produces a graph with zero unknown
  kinds and zero unknown confidence values; (b) every `owes`/`paid_by`/`part_of`/`located_at`/
  `evidenced_by`/`signed_by` edge has both a `source` and `confidence ∈ {stated, confirmed}`;
  (c) `flake`/`dart test` stays green (regression: `cartography_test.dart`,
  `carto_probe_test.dart` use `kind: 'person'` and must still resolve to a person visual).

## Acceptance-test catalog (the ones that bite)

| test | file | fails today? | because |
|---|---|---|---|
| seed emits 6 entity types | `tool/test_builder.py` | yes | no `vocabulary` exists |
| `type:` marker → `kind_confidence: stated` | same | yes | marker not parsed |
| person detection → `proposed`, not `stated` | same | yes | currently `inferred` silently |
| proposal accept → `confirmed` | same | yes | no proposal channel |
| relation edge without source rejected | same | yes | no relation parsing |
| six shapes drawn, six-cap legend | `test/` Dart | yes | circles only, 3 hues |
| `lookType()` shape from registry | `test/` Dart | yes | `cartoKindColor` hard-coded |
| confidence badge + `untyped` | `test/` Dart | yes | no badge |
| `ViewSwitcher` single placement | `test/` Dart | yes | two placements today |
| involvement = manual traversal | `test/` Dart | yes | no inspector projection |
| sample build has zero unknown kinds | `tool/test_builder.py` | yes | no kinds at all |

## Traps (the short list; full one-liners in the response `risks` field)

1. **Do not repurpose `node.type`.** The Dart parser compares `n['type'] == 'claim'` and
   `.startsWith('${sid}i')`; changing `type`'s meaning breaks loading. Add `kind` alongside.
2. **`people[]` is already a second copy of the person nodes.** Adding `entities[]` as a third
   before deleting `people[]` guarantees drift. Collapse in one release.
3. **Person auto-detection is the exact silent inference decision #2 forbids.** It must become
   a `proposed` type with evidence, or the demo/test baseline (and the map's honesty) regresses.
4. **Hue-only colour is inaccessible and low-contrast at depth.** Shape and label must land in
   the same phase as colour, or colourblind readers lose the type entirely.
5. **The six-type cap must be enforced at the registry, not the painter.** If core ships more
   than six *visible* types and the renderer collapses the surplus, distinct types silently
   merge into `other` and the map lies.

Everything else — the labels, the confidence badge, the inline involvement answer — follows from
these five; if any one of the five is skipped, "no silent inference" (decisions #2/#4) has a hole
in it.
