# Working on this repository

Read this before you touch anything. It is the contract every agent and contributor follows, and
it exists because a repo without one gets work that cannot be verified.

## What this is

A Flutter app that draws a personal or business record as a map, plus a Python builder that turns
the record into `graph.json`. Public repository: **everything in it is invented data**. The demo
record (`data/demo-record.md`) and `data/transactions.sample.json` are fixtures about a fictional
workshop, and they are the only data allowed in git, in tests, in docs and in screenshots.

**Never commit a real record.** A live `data/graph.json` is gitignored and
`tool/check-no-live-record.sh` fails the build if one appears, including inside `build/web`. Do not
"fix" that guard to get green.

## The loop

1. **Issues are the source of truth.** Work exists because an issue exists. Read the issue, its
   comments, and the acceptance criteria before writing code.
2. **Claim by assigning yourself.** The GitHub assignee *is* the claim. A comment saying "I'm on it"
   without an assignee is not a claim, and an unassigned issue with an open PR reads as unclaimed.
3. **One issue, one branch, one worktree.** `git worktree add <worktree-root>/mm-<issue> -b fix/<issue>-<slug>`
   from a fresh `origin/master`. Never two agents in one checkout. Keep worktrees on the data
   drive, outside the home directory: a dead OS disk must not take uncommitted work with it.
4. **Refresh before you start.** `git fetch origin && git rebase origin/master`. The release
   workflow commits its own version bump to master, so local master is behind after every release.
5. **Open a PR. Do not merge it.** Merging is the loop's job, not the author's.
6. **Say what you verified, with the command.** "Tests pass" is not verification; the command and
   its output line are.

## The gate

Run exactly this before opening a PR, and paste the result in the PR body:

```
bash tool/check-no-live-record.sh
python3 tool/sync_version.py --check      # build_info.dart must match pubspec.yaml
python3 tool/test_builder.py              # builder contract, 11+ tests
flutter analyze                           # must print "No issues found!"
flutter test                              # must print "All tests passed!"
```

`flutter test` alone is not the gate: the builder, the version guard and the no-live-record guard
fail independently of it.

## Serving the map

- **The app is Dart.** Anything that serves the map is Dart in this repo — the app's own
  `lib/src/server/web_server_io.dart`, or a Dart entry point that calls it. The only Python here is
  the builder (`tool/mindmap-graph.py`, `tool/mindmap-sources.py`). Never add a Python server, and
  never shell out to a static file server.
- **Never serve the record folder.** The web build (`build/web`) and the record (`record.md`,
  `graph.json`, `budget-tx.json`, `sources.json`) never share a served directory. The app's server
  answers the bundle plus exactly three names from the record directory — `graph.json`,
  `sources.json`, `app-version.json`. `record.md` and `budget-tx.json` are 404 on every path.
- **A path prefix is behind the server, not in front of it.** The token server re-roots the bundle
  under `/s/<token>/`; a host that mounts the map at `/mindmap` must strip that prefix before the
  Dart server sees the request. Never mount the record directory behind a funnel or any public
  proxy.

## The map's rules

- **Types are declared, never inferred silently.** `<!-- entity: id kind=... -->` on a bullet and
  `<!-- type: ... -->` on a heading are `stated`. The `**Name** — role` heuristic produces a
  `proposed` node with the line it read, and it is never promoted without a person accepting it.
- **A kind not in the resolved vocabulary fails the build.** No grey fallback: a silent
  reinterpretation of a declared type is a lie about the data.
- **The vocabulary resolves record → app default.** A record's own `types.json` wins for that
  record; otherwise the shipped `tool/types.default.json` applies. Every build stamps
  `vocabulary: {source, sha256}` into `graph.json`.
- **Type is hue + shape + label together**, capped at six visible kinds. Colour alone is never the
  carrier of meaning.
- **A view is a projection, not a copy.** Sections are containers unless they declare a type; the
  same store is read by section, by kind, by entity and by time.
- **A graph with no lines is a true answer.** Never synthesise an edge to make a drawing look busy.

## Numbers on screen

There are three and they are not interchangeable: `vX.Y.Z+B` is the app (sidebar footer, generated
from `pubspec.yaml` by `tool/sync_version.py`), `map built HH:MM` is when the graph was built from
the record, and `sourceSha` is the record's fingerprint (tooltip only, never the footer). Label a
number for what it is.

## Commits

- Conventional title: `feat|fix|perf|refactor|docs|style|test|ci|build|chore(scope): ...`.
- **Write the message to a file outside the repo** and use `git commit -F`. A message file inside
  the tree gets staged by `git add -A` and ships; a multi-line message passed through a shell
  string ends up with literal `\n` in public history.
- Body says *why*, and ends with the trailer `Agent: <name>` when an agent wrote it.
- Never rewrite pushed history — no `--force`, no `--amend` on a published commit, no re-tagging —
  without Christopher saying so for that specific commit.

## Releases

`gh workflow run release.yml -f bump=patch|minor|major` (or `-f version=1.2.3`). The workflow bumps
`pubspec.yaml`, runs `tool/sync_version.py` in the same commit, builds every platform, and refuses
to publish if any platform job fails or the version is already released.

A release is done when four things are true, each read back: the tag exists, the release object is
published with every expected asset, `pubspec.yaml` at the tag equals the tag number, and the
footer of the built app shows that version. The last one is read from a screenshot, not a test.

## Reporting

Issue comments are state, not essays: one sentence of state, the one line that proves it, and a
link. Root cause and trade-offs go in the PR body. Times are `America/Toronto`, never UTC.

— Zoid (Hermes agent)
