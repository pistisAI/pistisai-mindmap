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

## Profiles — personal first, business as a mode

PistisAI is personal first and business when it is used for a business. The map therefore
draws **one profile per circumstance**, from the same schema, the same provenance rules and
the same lenses — never two products, never a second copy of the graph.

- `personal` — the default. Who the owner is, the people around them, money, health,
  legal matters, obligations, places, and work: employment history, applications, and
  what is open in the job market.
- `business` — the organisation under the owner: product state, clients and pipeline,
  pricing rules, grant or funding asks, and obligations owed to customers.

Both are **profiles of one person or one business**, not two registers. A fact belongs to
exactly one profile; if it serves both, it belongs where its source lives and the other
profile links to it.

**Contract for every renderer** (HTML and Dart alike):

- The source markdown tags a section with an HTML comment directly under its heading —
  `<!-- profile: personal -->` or `<!-- profile: business -->`. An untagged section is
  `personal`.
- `graph.json` carries `profile` on every section summary and on every node. A renderer
  filters by it and must never invent a third value.
- Switching profile switches which sections and lenses are shown; it does not rebuild the
  graph, and the version/signature does not change.
- Two profiles of the same circumstance must never disagree: one section, one place.
- The rendered switch is a filter, not a relabel: `?profile=business` deep-links to a profile
  and a claim from one profile must never surface under the other.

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

## People, one page each

People are read from the record, never typed into the app. A person exists when the record
introduces one at the head of a bullet — `**Name** — role` — either inside a people-shaped
section (`people`, `personnes`, `famille`, `family`) or with a role that says what they are
(mother, lawyer, intervenante, bookkeeper, owner, pastor, contact...). A bold span that is a
heading, an organisation, a place or a file is not a person. A quoted nickname on the same
bullet becomes an alias, and a first name counts only when exactly one person answers to it.

Every claim naming that person becomes a `mentions` edge, so their page is their role plus
every cited line about them, grouped by section. Confidence is `inferred`: a name read out of
prose is a reading, not a record. A person with no claims is not shown, and a claim naming
nobody stays on the map.

Corrections never happen in the view. The owner says what is wrong in conversation, and the
agent rewrites the document that owns the fact; the next build carries it.

## Markers the builder reads

Markers are comments in the record; they change how the map is drawn, never what it claims.

| marker | on | effect |
|---|---|---|
| `<!-- profile: business -->` | a section | the section belongs to that profile |
| `<!-- lens: budget -->` | a section | drawn by the budget tab, not as a map card |
| `<!-- as-of: 2026-12-08 -->` | a section | dates that section's claims; people's first/last mention come from it |
| `<!-- agent: Zoid -->` | anywhere once | names the reader who keeps parts of the record |
| `<!-- agent keeps: 9, 10 -->` | with the agent marker | those section numbers wear the keeper's edge |

Dates are never parsed out of prose. If the record does not say `as-of`, the claim has no date and
nothing is guessed.

## Build and release discipline

- The version in the UI is **generated**: `python3 tool/sync_version.py` writes
  `lib/src/build_info.dart` from `pubspec.yaml`, and `test/build_info_test.dart` fails when they
  disagree. Never type a version into a widget. After any version bump, run the script.
- The release workflow bumps `pubspec.yaml` and runs `sync_version.py` in the same commit. It
  pushes that commit itself, so a local `master` is behind after every release: `git pull --rebase`.
- Two numbers can look alike and mean different things: `graph.json.generated` is when the graph
  was built from the record (`map built HH:MM`), the pubspec version is the app (`vX.Y.Z+B` in the
  sidebar footer). Label them for what they are; never label a data timestamp "built".
- **Commit messages go in a file outside the repo** (`/tmp/msg.txt`, `git commit -F`). A message
  file written inside the tree gets staged by `git add -A` and ships. Never pass a multi-line
  message through a shell string: the `\n` ends up literal in public history.
- Verify a UI fix by looking at the render, not at a passing test: run `PORT=8xxx bash
  tool/screenshots.sh`, then read the region with vision. A widget test proves a widget exists;
  only the screenshot proves what the corner says.

## Two ways to read a lens

The Map and People lenses each carry a **Cards | Graph** switch. Cards are for reading one
section or one person; the graph is for seeing shape — sections sized by claim count and joined
where they cite the same document, people sized by how often the record names them and joined
where one claim named two of them. `?view=graph` deep-links into the drawing
(`?tab=people&view=graph` for the people graph).

A graph with no lines is a true answer, not a bug: it means the record never put those two
things in the same place. Never synthesise an edge to make the picture look busier.

The drawing is interactive: drag a node, scroll to zoom, hover to isolate its lines. **Clicking a node expands it** — a panel with the facts the record holds, what it is tied to, and the actions that make sense on it (open the page or section, copy a link). A click must not navigate on its own: expanding first is what lets a reader look before they jump. `?select=<id>` opens with a node already expanded.

Layout is force-directed (repulsion, attraction along lines, gravity, cooling), deterministic, so the same record always draws the same map. When tuning a layout, assert the invariants (spread, determinism, joined-closer-than-unjoined) rather than eyeballing a screenshot — a screenshot hides nodes pushed outside the frame, and a layout that piles every node on two corners still "renders".

## People, and the lines between them

A person is named by a `**Name** — role` bullet. Their *count* is how many claims name them,
and their two dates come from those claims' sections — the bullet that introduces them does not
count as a mention of them.

When one claim names two people, the builder adds one `co_mentions` edge for the pair, weighted
by how many claims named both, and it keeps the claim ids so the line can be checked. That is
Hindsight's `cooccurrence` under a name that says what it is: the record states they were
mentioned together, not what they are to each other. Never add a relation vocabulary
(`owes`, `works_with`) — the record does not state those, and inventing them makes the whole
map untrustworthy.

The agent's line is the same discipline: declared by `<!-- agent: … -->`, never inferred. No
marker, no keeper — the app must not assume whoever is reading is the one holding the record.

## Install

`python3 tool/install.py` copies this skill and the two builders into a harness
(`--harness-dir`, default `~/.hermes`) and creates the record directory. It never writes a
record: an empty map is the honest starting state. Existing files are kept unless `--force`.
The builder writes `graph.json` beside the record it read, so building a sample cannot
overwrite another instance's map.

## Pipeline

1. **Ingest** — statements, mail, calendar, documents, phone or device telemetry.
   Read-only. Never mutate a source while ingesting it.
2. **Normalise** — one record shape: date, amount, party, description, source path.
3. **Resolve** — the same person or company spelled three ways is one node with aliases.
4. **Attach provenance** — every fact records where it came from the moment it enters,
   not in a later pass.
5. **Render** — a single self-contained page per instance: lenses, filters, search.
6. **Serve** — the desktop app carries its own HTTP server for the web build, **off by default**.
   When the owner turns it on it binds the LAN interface and a chosen port, serves the same
   build the app runs, and stops when the app stops. Never the open internet, never a second
   copy of the data on a server somewhere.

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

## Renderer and distribution

Today: a Flutter app — one codebase for web, Linux, Windows, macOS, Android and iOS — reading
the local graph. Desktop is the primary target. Nobody is expected to have a Flutter SDK:
release builds come from GitHub Actions on tag, the way the main PistisAI app ships.

**The desktop app embeds the web build and serves it.** One toggle in settings starts an
HTTP server that publishes the Flutter web bundle to the local network, so the same map opens
on a phone or another machine without a second install and without a cloud account. That
toggle is **off by default**, states the exact `http://<lan-ip>:<port>` it is publishing, and
is the only thing in the app that opens a socket.

The HTML renderer is the fallback for environments with no build step, not the product.
Renderer changes; the graph schema, the lenses and the provenance rules do not. Keep the two
behind one data contract or they will disagree with each other.

**Demo data is a cold-start state, not a skin.** A build with no instance shows sample data,
labelled as sample. The moment the app is pointed at a real graph that real graph is what
renders — there is no build, flag or screenshot path that shows invented data in place of
the owner's record.

## Pitfalls

- **Linking a document that was superseded.** The link is real, the content is stale, and
the reader cannot tell. Date every link and say what it no longer covers.
- **Summarising a source into the map and dropping the source.** The summary then becomes
the only copy, which is the register failure with extra steps.
- **Building the view before the data model.** Tabs first produces a different truth per tab.
  The graph comes first; the lenses are queries.
- **A package that was never launched counts as broken.** An AppImage whose `AppRun` execs a
  name that does not exist in `usr/bin` (the artifact uses hyphens, the Flutter executable
  underscores) dies instantly with `No such file or directory`, and extraction alone still
  looks correct. Prove a package by starting it: `xvfb-run -a ./squashfs-root/AppRun` must
  survive the timeout, and `xprop -name <Title> WM_NAME` must find the window.
- **Confusing the owner's word with a document.** Both are evidence; render them differently
  and never downgrade a stated fact to "unverified" because no PDF exists.
- **A source that caches as empty and looks fine.** A fetcher missing a library, a scope or a
  parse step stores `chars: 0` and the view renders a blank page as if the document were empty.
  Check `chars` after every fetch and treat 0 as an error, not as content.
- **The package name leaking into the titlebar.** Flutter sets the window title, app label and
  bundle name per platform (`linux/runner/my_application.cc`, `web/manifest.json`,
  `AndroidManifest.xml`, `Info.plist`, `AppInfo.xcconfig`, `windows/runner/main.cpp`, `Runner.rc`).
  Set the display name everywhere the owner sees it, and verify with
  `xprop -name <Name> WM_NAME` on a virtual display rather than trusting the build.
