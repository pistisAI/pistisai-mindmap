# Cartography — people, and the line between the agent and things

The map began as a list of sections with claims hanging off them. That is a *tree*, and a tree
can say "this claim sits in §4" but not "these two people keep appearing in the same sentence"
or "this is the part of the record the agent is the one holding". This note designs those two
things by borrowing the way Hindsight already draws its own graph.

## What Hindsight actually does

Read from a live bank (`/v1/default/banks/zoid/entities/graph`, 195 nodes, 634 edges), not from
a description of it:

```json
node: {"id": "…", "label": "Christopher", "mentionCount": 87, "color": "#42a5f5"}
edge: {"source": "…", "target": "…", "linkType": "cooccurrence",
       "weight": 11, "color": "#ffd700", "lineStyle": "solid",
       "lastCooccurred": "2026-12-14T07:30:01.25+00:00"}
```

and each entity page carries

```json
{"canonical_name": "Christopher", "mention_count": 87,
 "first_seen": "2026-12-09T05:00:00.01+00:00", "last_seen": "2026-12-14T07:30:01.25+00:00",
 "observations": [{"text": "…", "proof_count": 1, "occurred_start": null, …}]}
```

Three decisions in that design are worth stealing:

1. **One edge type, and it is honest.** Every edge in the bank is `cooccurrence`. It does not
   claim "mother of" or "lawyer for"; it claims "these two were mentioned in the same memory,
   N times". A wrong *relation* is a lie; a wrong *co-occurrence* is only weak.
2. **Weight is a count, not an opinion.** `weight: 11` means eleven shared memories. Nothing
   ranks by a model's impression of importance.
3. **Time travels with the edge.** `lastCooccurred` is what lets the drawing fade: a line that
   has not been touched in months looks different from one touched yesterday.

## What the map has today

```text
section ──contains──▶ claim ──mentions──▶ person
```

`people_from()` in `tool/mindmap-graph.py` reads a person only from a `**Name** — role` bullet
in a people-shaped section (or a role cue like "lawyer"), then scans claims for the name and
its aliases. Those `mentions` edges are directionally one-way and unweighted, and there is no
edge between two people at all. In the app, `Person` holds `claimIds` and `sectionIds`; the
People page renders the claims as a list.

So the People page today answers *what is said about this person* and nothing about *where the
person sits*.

## The design being proposed

### 1. Nodes carry a count and two dates

| field | from | why |
|---|---|---|
| `label` | the `**Name**` bullet | the record's own words |
| `role` | the text after the em dash | never inferred |
| `mentions` | claims naming them (aliases included) | the same job as `mentionCount` |
| `first_seen` / `last_seen` | min / max `as_of` across those claims | `null` when the record dates nothing |
| `profile` | inherited from its section | keeps personal and business apart |

Size on screen = `sqrt(mentions)`, so a person named forty times does not dwarf one named three.

### 2. Edges between people: co-mention, weighted

For every claim naming two or more people, add one edge per pair:

```json
{"from": "p2", "to": "p5", "type": "co_mentions", "weight": 3,
 "last_cooccurred": "2026-12-04", "confidence": "inferred"}
```

This is Hindsight's `cooccurrence` under a name that says what it is. It is `inferred` in the
same sense the existing `mentions` edges are: the record states the two names in one line; it
does not state what they are to each other. The People page lists a person's neighbours ranked
by weight and opens the shared claims on click — the same "why" that makes Hindsight's graph
checkable.

Deliberately *not* included: a relation vocabulary (`works_with`, `owes`). The record never
states those as relations; guessing them would be the kind of invention that makes the whole
map untrustworthy.

### 3. The agent's line

The record is written for a reader who maintains it. Today that reader is invisible: the app
shows sections and people, and nothing about who is holding which part.

Declared, never inferred — two markers, optional:

```markdown
<!-- agent: Zoid -->
<!-- agent keeps: 9, 10, 12 -->
```

`agent` names the node; `keeps` lists section numbers. The builder emits

```text
agent ──keeps──▶ section        (solid: the record says so)
```

No marker, no node. The map must not assume that whoever is reading is the one keeping it, and
it must not infer "the agent probably watches health" from anything.

When present, the app draws the agent's sections with a second, thinner ring in the sidebar and
on the section cards, and the agent's page lists what it keeps, each row pointing at the source
line that says so.

### 4. Line styles are the legend

Borrowed from `lineStyle` and `color` in the bank:

| style | means |
|---|---|
| solid | stated in the record — containment, the agent's `keeps` |
| dashed | inferred from co-occurrence — `mentions`, `co_mentions` |
| faint | `last_seen` older than 90 days, or no date at all |
| gold | the subject's own anchor edge |

Colour never carries meaning alone; the style and the label do, so the map survives a reader who
cannot tell gold from grey.

### 5. The subject's anchor

Hindsight's graph is Christopher-shaped: 87 mentions against 38 for the next entity. The map's
equivalent is `meta.title` / `meta.subject` — whose record this is — with one `concerns` edge to
each section. It gives every layout a centre to draw around, and it makes the omission visible:
a record with no subject is a document, not a map of someone.

## The People page, concretely

```text
┌ Zoid Maltek — kept by the agent            
│ Kim Lavoie · lawyer            named 12 times · last 2026-12-04 · §3 §12
│ …
│ shares claims with
│   Ex-spouse        3 claims   → opens them
│   Marilyn          1 claim
│ claims naming Kim (12)
│   · …
```

Every number on that page is a count of lines in the record. If a number is wrong, the record is
wrong and the agent is told — which is the loop the whole app exists to serve.

## What stays out

- No relation inference from proximity: two names in one paragraph is not a marriage.
- No roles from co-occurrence; only from the `— role` bullet.
- No people the record does not introduce. An empty person list is a true answer.
- No personal data in the repository, tests or screenshots: the sample record is invented.

## Build order

1. `mentions`, `first_seen`/`last_seen`, and `co_mentions` edges in the builder. ← one PR
2. Neighbours and counts on the People page.
3. `agent` + `keeps` markers, the agent page, the second ring in the sidebar.
4. Fading by `last_seen`, and the legend on the map itself.
