# Mindmap

**A clear view of everything your assistant knows about you or your business — on your own
machine.**

Your agent ends up holding a lot: statements, mail, appointments, contracts, the
half-finished things. Mindmap turns that into two screens you can actually read — a map of
your situation, and a budget you can check line by line — and keeps the document behind every
sentence one click away.

It is part of PistisAI and runs locally. Nothing is uploaded, there is no account, and there
is no telemetry.

## The map

Your situation as a page of cards: what is pressing right now, the people around you, what
binds you legally, money, work, health, what the agent can actually see, where you go, what is
open, and what is still unknown. Type in the filter to narrow it; click a card to read the
whole section.

The app has three tabs — **Map · People · Budget**. Everything else is answered where you are
already looking: clicking a node or a card opens the inspector, which holds what the record says
about it, what it is tied to ("who and what is involved"), and any proposed-but-unconfirmed
type with its evidence line. There is no separate queue to visit and no extra screen to switch to.

![The map](docs/map.png)

The same sections as a graph — nodes sized by how many claims they hold, joined where two
sections cite the same document:

![The map, as a graph](docs/map-graph.png)

The record in these images is an invented business — a small repair workshop, its crew, its
clients, its lease and sixteen months of transactions. No real person, business or account
appears here; `tool/make_demo_tx.py` regenerates the numbers deterministically.

## Personal and work, one record

Sections carry a profile. A record marks them with `<!-- profile: business -->` in its source
document; everything else is personal. The top bar switches between **Personal** and **Work**,
the sidebar and the cards follow, and a claim never appears on the wrong side. `?profile=business`
in the URL opens a profile directly — useful for a shared link or a bookmark.

## Drawing people like a map, not a list

The People page is built the way Hindsight draws its own graph, because that design is honest:
an entity carries a **count** and **two dates**, and an edge between two entities says only that
they appeared together, with the number of times and the claims that prove it.

- **Count and dates.** "named 12 times · last mentioned 2026-12-04" — both counted from the
  claims that name the person, never estimated.
- **Lines between people.** One claim naming two people becomes one weighted line, and the page
  shows the shared claims when you open it. Dashed: inferred from co-occurrence. The page says so
  in words, so nobody mistakes presence for a relationship. Eight people, four lines of two
  different weights, in the demo record:

  ![People as a graph](docs/people-graph.png)

  Clicking a node expands it: the facts, what it is tied to, and what you can do with it —
  *Open page*, *Copy link*. A node never navigates on a click of its own.
- **The keeper's line.** If the record declares `<!-- agent: Zoid -->` and
  `<!-- agent keeps: 9, 10 -->`, the app marks those sections with a thin gold edge and names the
  keeper in the sidebar. No marker, no keeper: the app does not assume who is holding the record.

**Two ways to read it.** Every lens with two honest readings has a **Cards | Graph** switch:

- **Map** — cards for reading a section; the graph draws sections as nodes sized by claim count,
  with a line wherever two sections cite the same document.
- **People** — cards for reading a person; the graph draws people as nodes sized by how often the
  record names them, with a line wherever one claim named two of them.

Both views are linkable: `?view=graph` opens straight into the drawing, and `?tab=people&view=graph`
into the people graph. Budget keeps its panels, which are already charts.

The drawing is interactive, and clicking a node **expands it** the way a graph should:

- **Click** a node to open its panel: the facts the record holds about it, what it is tied to,
  and what you can do with it — *Open page* / *Open section*, *Copy link*. A link can point at a
  selected node too: `?tab=people&view=graph&select=p0`.
- **Hover** isolates a node's lines; **drag** moves a node; **scroll** or the buttons at the
  bottom right zoom and reset.
- A force layout (repulsion, attraction along lines, gravity, cooling) decides where things sit,
  so joined nodes settle nearer each other and no node drifts off to a wall. It is deterministic:
  the same record always draws the same map.

The full design — including what is deliberately *not* drawn — is in
[`docs/DESIGN-cartography.md`](docs/DESIGN-cartography.md).

## People, one page each

![People as cards](docs/people.png)

The People tab lists everyone the record names at the head of a line — `**Name** — role` — and
gives each of them a page: their role as the record states it, then every claim that names them,
grouped by section and carrying its own source line. Nothing is typed into the app: the names come
from the record, and a person appears because the record introduced them. A person with no claims
is not shown, and a claim that names nobody stays on the map.

What the app may and may not write: it never edits the record. Quick corrections (recategorise or
rename a transaction, a sorting rule) are recorded as intent — the agent applies them to the
document that owns the fact, and the map follows on the next build.

## Read the record behind a sentence

Nothing on the map is a guess the app made on its own. Every line came from a document, and
every document name is a link: open the section, click the link, and the text of that
document is rendered inside the app. "Open original" takes you to the source itself.

![A section, every entry](docs/section.png)

![A document, inside the app](docs/source.png)

## The budget

The money side, from the statements the agent already holds: balance and the date it is true,
what came in and went out, how much was kept, spending by category, income against spending
month by month, who got paid, the largest expenses, then every transaction with a running
balance. Filter by period, month or category, or search a description.

![The budget](docs/budget.png)

Five hundred and twenty-one invented transactions: category bars, in/out by month, top payees,
largest expenses, the running balance, and — at the bottom — the statements the record makes
about money, each with the line it came from.

## Things have kinds, and kinds have provenance

A record is prose, but the things in it — a person, a lease, a van, a bank statement — are
entities. The app draws each one by **hue, shape and label together**, never by colour alone,
from a vocabulary of six kinds that lives in `types.json`:

| Kind | What it covers |
|---|---|
| Person | someone named in the record |
| Organisation | a company, an agency, a landlord |
| Obligation | a contract, a renewal, a lease, a notice period |
| Money | a bucket of money, an account, a recurring cost |
| Asset | something held — the van, the bench, or the paper that proves a thing |
| Place | an address, a unit, a site |

Two ways a thing gets its kind, and the map never confuses them:

- **Stated** — the record says so: `<!-- entity: lease-mill-street kind=obligation -->` under a
  bullet, or `<!-- type: money -->` under a heading, which makes the whole section an entity.
- **Proposed** — the builder noticed a `**Name** — role` bullet and suggests a kind, with the
  line it read. Proposed things draw with a dashed outline and a badge, and the badge is where
  you confirm or reject them: open the node or the card and the evidence line and the action are
  in the inspector beside it. Nothing is ever silently typed, and there is no separate review tab
  to check — an unconfirmed type is visible on the thing it belongs to.

A kind that is not in the resolved vocabulary **fails the build** and names the kind and the file.
That is deliberate: a grey fallback would quietly reinterpret something you declared.

The vocabulary resolves in one order — the record's own `types.json` if it has one, otherwise the
one shipped with the app — and every build stamps which file it read and its hash into
`graph.json`. So when a drawing changes, you can tell whether the record moved or the palette did.
A record that carries its own vocabulary keeps drawing the same way through an app upgrade, which
is what makes a map citable a year later.

## Where this is going

The entity model has its own plan and its own decisions: [`docs/ROADMAP-entities.md`](docs/ROADMAP-entities.md).
What is built, not planned:

| Phase | State | Shipped in |
|---|---|---|
| 1. Vocabulary that resolves (install default, record override, hash recorded) | built | `fafaa45` |
| 2. Typed entities with provenance — stated by marker, proposed with evidence | built | `652e108` |
| 3. Renderer reads kinds from the vocabulary, dashed proposals, inline confirmation | built | `652e108` |
| 4. Involvement inline — who and what is involved, in the node inspector | built | `b58af57` |
| 5. Hardening — schema version, `people[]` deleted, persons are entities | built | `dc92e02`, `d0d5244` |

Still open as issues: screenshots generated in CI, the Windows installer, and this README's own
honesty. Nothing in this file describes a view the app does not have.

## Honest by design

- **A view, never the register.** Mindmap draws what the records say; it never becomes the
  place where the truth lives.
- **No invented figures.** If a number is missing, the screen shows nothing rather than a
  plausible guess.
- **Stale is said out loud.** When a document is older than the thing it describes, the screen
  says so instead of implying it is current.
- **Yours only.** The files stay on your machine. The app reads them and draws them.

## First run sets up the skill

The app is the view; the skill is what keeps the record in step with the agent that maintains
it. On first launch the app asks three things about that skill — not about installing the app:

1. **Where the record lives** — the folder holding `record.md` and `graph.json`.
2. **Which harness keeps it** — the agent home with `skills/` and `scripts/`. The app carries
   the skill and the builders inside itself and writes them there.
3. **How it behaves** — build the map when the app opens, and whether to serve it on the local
   network (off by default).

It never writes a record: an empty folder is the honest starting state, and the demo data is
not someone's life. Answers are stored in `~/.config/pistisai-mindmap/setup.json`, outside the
record.

The same thing is available without the app:

```sh
python3 tool/install.py                      # into ~/.hermes (Hermes default)
python3 tool/install.py --harness-dir PATH   # any harness with skills/ and scripts/
python3 tool/install.py --dry-run            # say what would change
```

Then build the graph from your record and open the app at it:

```sh
python3 ~/.hermes/scripts/mindmap-graph.py --md path/to/record.md
PISTISAI_MINDMAP_DATA=~/.hermes/share/map pistisai-mindmap
```

The builder writes `graph.json` **beside the record it read**, so building a sample can never
overwrite another instance's map.

## Downloading

Every release is built by CI and published under
[Releases](https://github.com/pistisAI/pistisai-mindmap/releases): web (zip), Linux x64
(AppImage and a portable tarball), Windows x64 portable, macOS x64, Android APK and iOS
(unsigned), with `SHA256SUMS` beside them.

The desktop build looks for the record in this order: `PISTISAI_MINDMAP_DATA` if set, then a
`graph.json` in the folder it is started from, then the map the agent compiles on this machine
(`~/.hermes/share/map`). With none of those it says "No record yet" rather than inventing one.

Mindmap is in development, so expect rough edges.

Adding `?demo=1` to the address shows the invented record with a `demo data` chip beside the
title — the same data as the images above — so you can look around without any records of your
own. That is how these screenshots were taken.

## Share it on your network

The desktop app can serve itself, so a phone or another computer in the same room can read the
map in a browser. Open the network icon in the top bar, turn on **Serve on your network**, and
open the link it shows.

It is off by default. Only private addresses are answered, nothing can be written through it,
and the link carries a token that is regenerated every time you start it — turning it off, or
closing the app, ends the share immediately.

## Building from source

```bash
flutter pub get
flutter run -d chrome
```

Technical detail — the data contract, code layout, demo mode and the screenshot script — is in
[docs/DEVELOPING.md](docs/DEVELOPING.md).

## Licence

MIT. See [LICENSE](LICENSE).
