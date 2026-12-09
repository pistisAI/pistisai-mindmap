---
name: pistisai-mindmap
description: "Use when building a live map of a person or business."
version: 0.1.0
author: PistisAI
license: MIT
metadata:
  pistisai:
    kind: extension
    surface: view
---

# PistisAI Mindmap

Mindmap is the view layer of PistisAI: a live graph of everything the agent knows about
one person or one business, rendered so the owner can read it themselves.

It is an extension, not core. The core keeps conversation, triage, bookkeeping export,
approvals, the audit trail and export/delete. Mindmap reads what the core and the
connectors already hold and draws it. A user who never installs it loses nothing.

## Non-negotiables

1. **A view, never the register.** Mindmap renders records that live elsewhere. The moment
the map is the place where truth lives, it rots: links outlive their documents, cards
keep claims nobody re-checked, and the owner is reading a fossil. Write back to the
document that owns the fact, never to a private copy of it.
2. **Every claim carries a source and a date.** An edge without `source` and `as_of` is a
rumour. Render date and source on the face of the node, not in a footnote.
3. **Nothing is invented.** A missing figure stays blank or marked unknown. A confident
number with no record behind it is the worst output this skill can produce.
4. **Stale is a state, not a style.** When a source is older than the thing it describes,
the view says so in the same line. Never let a link imply currency it does not have.
5. **Local-first.** The graph is built from files on the owner's machine and stays there.
No cloud round-trip to render, no telemetry.
6. **This skill ships public.** No names, addresses, account or chat identifiers, dates
from anybody's life, or client specifics in the text of the skill itself.

## The graph

Nodes are the things; edges are the claims.

Node types: `person`, `organisation`, `obligation`, `document`, `money_event`, `asset`,
`place`, `work`, `health`, `unknown`.

Edge types: `about` (document → person/org), `owes` (person → obligation),
`paid_by` (money_event → obligation), `signed_by` (document → person),
`supersedes` (document → document), `part_of` (person → organisation),
`located_at` (anything → place), `evidenced_by` (claim → document).

Every edge: `{from, type, to, source, as_of, confidence}` where `confidence` is
`document` (a record says it), `owner` (the person stated it) or `inferred`
(the agent concluded it and nobody confirmed). Those three are rendered differently.

## Lenses

The tabs are projections, not separate features:

- **Money** — money_event nodes, the edges between them, and balances as of the last record.
- **Obligations** — dated nodes with a state: done, due, missed. Sorted by consequence.
- **People** — person and organisation nodes with what binds them to the rest.
- **Documents** — record nodes; each is the source that other claims point at.
- **Unknowns** — the questions the graph cannot answer. First-class, not a footnote.

A view that only shows what is known teaches the owner to trust it too much. Show the holes.

## Pipeline

1. **Ingest** — statements, mail, calendar, documents, phone or device telemetry.
   Read-only. Never mutate a source while ingesting it.
2. **Normalise** — one record shape: date, amount, party, description, source path.
3. **Resolve** — the same person or company spelled three ways is one node with aliases.
4. **Attach provenance** — every fact records where it came from the moment it enters,
   not in a later pass.
5. **Render** — a single self-contained page per instance: lenses, filters, search.
6. **Serve** — local file serving; if it is exposed beyond the machine, put it on a private
   network with an authenticated front, never on the open internet.

## Refresh

A map that needs a human to rebuild it is a document, not a dashboard.

- Watch the inputs (source files and directories), and rebuild only the lens whose
  inputs changed; hash mtimes, not mtimes alone, so a touch does not redraw the world.
- Write a small `version.json` with a signature and build time per lens.
- The page polls that file and reloads only the changed lens, so filters and scroll survive.
- Keep a periodic backstop (a timer) in case a watch misses; path units are the primary
  trigger, the timer is the net.
- A failed rebuild is reported in `version.json`, never by silently serving the old page
  as if it were current.

## Renderer

Today: one HTML file per instance, no build step, no external CDN — tabs, filters, sortable
lists, a bar chart, and the version polling above.

Target: a Flutter view inside the PistisAI app, or a companion app shipped as an extension,
reading the same local graph. The renderer changes; the graph schema, the lenses and the
provenance rules do not. Keep HTML and Dart behind the same data contract, or the two
will drift and the map will disagree with itself.

## Pitfalls

- **Linking a document that was superseded.** The link is real, the content is stale, and
the reader cannot tell. Date every link and say what it no longer covers.
- **Summarising a source into the map and dropping the source.** The summary then becomes
the only copy, which is the register failure with extra steps.
- **Building the view before the data model.** Tabs first produces a different truth per tab.
  The graph comes first; the lenses are queries.
- **Confusing the owner's word with a document.** Both are evidence; render them differently
  and never downgrade a stated fact to "unverified" because no PDF exists.
