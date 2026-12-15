---
name: pistisai-mindmap
description: "Use when building a live map of a person or business."
version: 0.4.0
author: PistisAI
license: MIT
metadata:
  pistisai:
    kind: extension
    surface: view
---

# PistisAI Mindmap

Mindmap is the view layer: a live graph of what the agent knows about one person or one
business, rendered so the owner can read it themselves. It is an extension, not core — the
core keeps conversation, triage, approvals and the audit trail; the map reads and draws.

## Non-negotiables

1. **A view, never the register.** The record markdown owns the fact; the map draws it.
   Corrections happen by rewriting the record, never by writing into the app.
2. **Every claim carries a source and a date.** An edge without `source`/`as_of` is a rumour.
   Dates are never parsed out of prose: no `as-of` marker, no date, nothing guessed.
3. **Nothing is invented.** A missing figure stays blank or unknown. A heuristic match is
   `proposed` until the owner decides it.
4. **Measured beats remembered.** A build, a test count, a release asset: read it back before
   claiming it. "I fixed it" is only true when the render or the artifact shows it.
5. **Local-first.** Built from files on the owner's machine, drawn on it. No telemetry.
6. **This skill ships public.** No names, addresses, identifiers or dates from anybody's life.

## What is on screen

Three tabs, all queries over one `graph.json`:

| tab | shows |
|---|---|
| **Map** | sections as cards, or `Cards · Graph` switch to the force drawing; selecting a node opens `NodeInspector` |
| **People** | one page per person: role, every cited line about them, who they are named beside |
| **Budget** | money events and payees, from the money section and `--tx` |

There is no **Untyped** tab and no **Involves** tab. Both questions belong to the thing already
on screen, so they live inline:

- **Untyped / proposed confirmations** — a node the record has not typed draws with a dashed
  outline and a `proposed` badge; its evidence line and the confirm/reject action sit in
  `NodeInspector` on the 3D graph, and on the section or person card. Confirmations still land
  in `decisions.json` (below); the app never writes the record.
- **"Who and what is involved"** — the same `NodeInspector`: every entity one hop from the
  selected thing, grouped by relation, with weight and the claim that proves it. The graph and
  the cards answer it in place; a separate lens was a second screen for what selection already
  says.

`?tab=people&view=graph&select=<id>` deep-links; `?demo=1` draws the invented sample and
`?still=1` stops the drawing so a screenshot is reproducible.

## Markers the builder reads

Markers are comments in the record. They change how a line is drawn, never what it claims.

| marker | where | effect |
|---|---|---|
| `<!-- profile: personal\|business -->` | under a section heading | the section belongs to that profile |
| `<!-- lens: map\|budget\|people -->` | under a section heading | which tab owns the section (a money-titled section is `budget` without it) |
| `<!-- as-of: YYYY-MM-DD -->` | under a section heading | dates that section's claims; inherited by its items |
| `<!-- type: money -->` | under a section heading | the **section itself** is an entity of that kind |
| `<!-- entity: lease-mill kind=obligation role=evidence -->` | anywhere in a section | one concept inside the section; `kind` is an entity-type id, `role` matters for assets (`durable`\|`evidence`) |
| `<!-- agent: Zoid -->` | once, near the top | names the reader who keeps parts of the record |
| `<!-- agent keeps: 9, 10 -->` | with the agent marker | those section numbers wear the keeper's edge |

A `kind` that is not in the vocabulary aborts the build naming file and line
(`odd.md:2: kind 'sprocket' is not in the vocabulary`) — no half-built graph is written.

People are read, never typed in: a bullet opening `**Name** — role`, inside a people-shaped
section or with a role cue (mother, lawyer, intervenant, bookkeeper, owner, contact).
A quoted nickname on the same bullet becomes an alias; a first name counts only when exactly
one person answers to it. Every claim naming them becomes a `mentions` edge; when one claim
names two people the builder adds one `co_mentions` edge — the record said they were
mentioned together, not what they are to each other. No relation vocabulary is invented.

## Ids and decisions

**Ids are identity, not position.** A person's id is `person:<slug of name>`; a marked entity's
id is the id in its marker. Never key anything to a line number — an edit above shifts it.
Decisions written before this rule (`p<line>`) are still honoured.

The app writes what the owner decided to **`decisions.json`, beside the record**:

```json
{"decisions": [{"id": "person:pavel-roy", "kind": "person",
                "decision": "rejected", "at": "2026-12-10T20:41:00-05:00"}]}
```

- `decision` is `confirmed` or `rejected`; anything else is ignored.
- Consequences, on the **next build**: `confirmed` folds in as `stated` (with `kind` if the
  decision names one); `rejected` drops the proposal and the person, and it is never
  re-proposed.
- A missing file means nothing was decided. A malformed one is a build error, not a default:
  silently re-proposing what the owner rejected is worse than stopping.
- `PISTISAI_MINDMAP_DECISIONS` points the builder at a different decision file.

## Money — a grant, never a method

The map can show money. The owner decides **whether** it does; how the data is obtained is
the agent's business, and it may change without asking again. `setup.json` therefore carries
one switch, `bank`:

- `off` (default) — nothing is collected, read or drawn; the Budget tab says no bank is
  connected and draws no number. A `$0.00` balance is a lie: it is a figure nobody measured.
- `on` — the agent supplies a ledger; the app reads it. The app holds no bank credentials and
  does not care which hand produced the file.

Anything else — a typo, an old value, a method name — reads as `off`. An unclear answer is not
permission.

**The ledger contract.** One shape, whatever writes it: `Date, Description, Sub-description,
Type of Transaction, Amount, Balance`.

| column | rule |
|---|---|
| `Date` | `YYYY-MM-DD`, the **posted** date, never the date the owner thinks they sent it |
| `Description` | merchant or counterparty as the bank writes it |
| `Sub-description` | optional detail line |
| `Type of Transaction` | `Credit` or `Debit` |
| `Amount` | signed; negative is money out |
| `Balance` | the running balance **after** that row |

**When there is no money data, ask — do not assume.** The app draws an empty Budget tab and
says no bank is connected; the agent's next move is one question to the owner: *do you want money
in the map, and how should I get it?* Then it helps, rather than leaving them to figure it out.
Off is the default until they answer, and an unanswered question is not a yes.

**Two-factor authentication decides the route.** An aggregator (Plaid, Teller, GoCardless) on a
bank that pushes 2FA to a phone often cannot complete a fresh link unattended, and re-linking is
the failure people give up on. For such a bank the durable routes are:

1. a **signed-in browser session** kept warm on the owner's own machine — one approval by the
   owner, the device remembered, then reads only; the agent re-signs when the bank logs it out and
   says so plainly, and never retries an auth submit;
2. a **statement export** the owner downloads once a month (or on demand) — crude, and impossible
   to break.

Name that trade-off when asking. Do not promise an aggregator the bank's 2FA will refuse.

**Who fills it** — all legitimate, all invisible to the app:

| route | what it needs |
|---|---|
| statement export the owner drops in the record folder | nothing but the file |
| a signed-in browser session scraped by the agent | a session; re-sign when the bank logs it out and say so |
| an aggregator (Plaid, Teller, GoCardless) | a provider account; **credentials live in the harness or the OS keyring, never in this app** |
| a hand-kept file | the owner's word, marked as `owner` confidence |

No collector ships with this skill: a collector is bank-specific (an endpoint, an account key,
a signed-in browser), so publishing one would publish somebody's account details. Write the
adapter in the harness and let it produce the ledger.

Rules that keep money honest:

- A money row is `document` confidence when a record produced it, `owner` when the person said
  it, and dated by its own date. `source` names the file or adapter that produced it.
- The balance is the auditable fact. Where the signed amount and the balance delta disagree
  (reversals, refunds), the delta wins and the discrepancy is reported, not smoothed over.
- Never invent an amount, a payee or a running balance. A missing figure stays blank.
- Collect as often as the bank posts — card transactions appear within minutes, so a daily
  sweep is blind for most of the day. Rebuild once per change, not on a fixed redraw.
- A collection that stops must say so. A stale ledger presented as a balance is the worst
  output this skill can produce: the report line carries the date of the last row.

## Where the files live

- Record: markdown, typically `record.md`, with `transactions.json` optional beside it.
- `graph.json` is written **beside the record it was read from** — building a fixture cannot
  overwrite another instance's map.
- The app finds a map in this order: `PISTISAI_MINDMAP_DATA` → the working directory →
  `~/.hermes/share/map/`. It never substitutes the sample for a real record; a record it
  cannot read says so instead of pretending the folder is empty.
- A record with **no** `schema` key is a legacy record and loads. A schema that is present and
  unknown is refused by name — that is a claim this build cannot honour.

## First run — the conversation, not an empty map

Setup ends with a message the owner sends the agent. When that message arrives the agent does
not wait to be asked for data, and does not build first. The order is `personal-records-analysis`'s:
inventory, then the human record, then one question at a time.

1. **Inventory the primary sources and their newest dates first** — Hindsight pages and memories,
   `MEMORY.md`/`USER.md`, the document tree, mail, and the ledger **if money is on**. Record each
   source's newest row or document date: a draft built on two-month-old statements says so, and a
   digest of earlier summaries is not a primary source.
2. **Lead with the human record** — family, health, obligations and work come first. Money is one
   column of that picture, not the headline; bring the ledger in only where money is on and it
   changes what the owner can actually do next.
3. **Draft in the record's shape**: the person, the people around them, what binds them (family,
   health, legal, money, work), what the agent can see, and what is still **unknown**.
4. **Every line carries its source and date.** Anything that came from memory alone, or was
   inferred, is `proposed` — never `stated`. The owner's confirmation, recorded in
   `decisions.json`, is what makes it stated.
5. **Ask one thing at a time**: what is wrong, what is missing, what should not be there. Wait for
   the answer before the next question.
6. **Write answers back into the record**, then build:
   `python3 <harness>/scripts/mindmap-graph.py --md <recordDir>/record.md`.
7. **Say what money is.** If the owner turned money off, draw no money and do not ask for bank
   access; if on, read the ledger and state the date of its last row.
8. **Do not invent**: no figure without a source, no date parsed from prose, a missing value blank.

**When the wizard re-runs after an upgrade** (`setupVersion != appVersion` in `setup.json`), it is
a review of what changed, not a fresh first run: compare the draft against the record and review
only what the **new version added** — new source, new entity, newly proposed kind. Confirmed
facts are not re-asked and not overwritten; a correction the owner made outranks the newer
draft, and a re-proposal of something rejected stays rejected.

A first draft an owner can read in two minutes and correct is the goal; a complete-looking map
built from guesses is the failure this whole skill exists to prevent.

## Commands

```bash
python3 tool/mindmap-graph.py --md data/record.md --tx data/transactions.json   # build
python3 tool/mindmap-graph.py --md data/record.md --propose                     # queue only, writes nothing
python3 tool/test_builder.py                                                    # builder tests
python3 tool/install.py --harness-dir ~/.hermes                                 # install skill + builders
python3 tool/sync_version.py                                                    # after any version bump
PORT=8xxx bash tool/screenshots.sh                                              # render the docs shots
```

## Build and release discipline

- The version in the UI is generated: `sync_version.py` writes `lib/src/build_info.dart` from
  `pubspec.yaml`; never type a version into a widget.
- A release bumps `pubspec.yaml`, regenerates the screenshots in the same commit and pushes
  that commit itself — a local `master` is behind afterwards (`git pull --rebase`).
- Two timestamps look alike and are not: `graph.json.generated` is when the map was built from
  the record; the sidebar footer is the app version. Label each for what it is.
- Commit messages go in a file **outside** the repo (`git commit -F /tmp/msg.txt`). In-tree
  files get staged by `git add -A`; a shell string leaves literal `\n` in public history.
- A UI fix is proved by the render, not by a green test: capture, then read the region. A
  widget test proves a widget exists; only the picture proves what it says.

## Pitfalls

- **Keying anything to a line number.** It moves. Name-derived ids, or an id the marker states.
- **A rejection that comes back.** It only stays gone if the builder reads `decisions.json`;
  check the rebuild, not the app's toast.
- **A package that was never launched counts as broken.** An AppImage whose `AppRun` execs a
  name that does not exist dies instantly; extraction still looks correct. Prove a package by
  starting it (`xvfb-run -a ./squashfs-root/AppRun`) and finding the window.
- **A screenshot that "renders".** A layout that piles every node in one corner still renders.
  Assert the invariants (spread, determinism, joined-closer-than-unjoined).
- **A source that caches empty and looks fine.** Check the character count after every fetch;
  zero is an error, not content.
- **The package name in the titlebar.** Flutter sets it per platform; set the display name
  everywhere the owner sees it and verify with `xprop -name <Name> WM_NAME`.
