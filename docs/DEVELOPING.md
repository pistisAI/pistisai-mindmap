# Developing Mindmap

The user-facing overview is in [README.md](README.md). This file is the technical part.

## Run and check

```bash
flutter pub get
flutter run -d chrome      # web
flutter run -d linux       # desktop
flutter test               # 6 behaviour tests
flutter analyze
```

The web build that the host serves:

```bash
flutter build web --release --base-href /
dart run tool/serve_web.dart --web build/web --data ~/.hermes/share/map
```

Never point a static file server at the record folder. The app's Dart server answers the bundle
from `--web` and, from `--data`, only `graph.json`, `sources.json` and `app-version.json`;
`record.md` and `budget-tx.json` are 404 on every path. The web root and the record folder are
never the same directory — `LocalWebServer.start` refuses that.

## Demo mode

`/?demo=1` (and `/?demo=1&tab=budget`) loads `data/graph.sample.json` and
`data/sources.sample.json` from the bundled assets and never requests the host's `graph.json`.
The bar shows a `demo data` chip. Without the flag the app reads `graph.json` next to
`index.html`; when that file is missing it shows "No record yet" and offers the demo — it never
substitutes the invented record for the owner's, so a fresh install cannot be mistaken for real
records.

Screenshots are captured from the demo record only:

```bash
tool/screenshots.sh     # web build -> build/web -> docs/*.png at 1500x950
```

The script serves `build/web` on `127.0.0.1:8124` (`PORT` overrides), and every URL it opens
carries `?demo=1`, so a host's live `graph.json` cannot leak into an image. Requires `flutter`,
`python3` and `chromium` (or Chrome).

## Data contract

The UI reads three files that sit next to `index.html`. They are written by the host, never by
the app.

| File | Key fields | Purpose |
|---|---|---|
| `graph.json` | `sections[]`, `nodes[]`, `budget.tx[]` | sections and their claim nodes; transactions |
| `sources.json` | `items[url].text` | fetched document text for each cited source |
| `app-version.json` | `views.map.data_sig`, `views.budget.data_sig` | signature the page polls every 30 s |

A claim node:

```json
{
  "id": "s9i0",
  "type": "claim",
  "detail": "The lease runs to 2027-03-31 with 60 days notice.",
  "source": "record.md:162",
  "depth": 0
}
```

`source` is carried in the data and deliberately not rendered in the interface.

`graph.json` and `sources.json` are not in this repository. They contain personal data, so the
repository holds the app and an invented sample only. `.gitignore` excludes `/data/graph.json`.

## Code layout

```
lib/main.dart          theme tokens, map lens, section page, source page, budget lens
lib/src/fetch*.dart    fetch text (web / io)
lib/src/open*.dart     open a URL in the system browser
lib/src/url*.dart      keep the address bar in sync with the current page
data/graph.sample.json demo record, loaded only with ?demo=1
test/widget_test.dart  behaviour tests
tool/screenshots.sh    demo screenshots for the README
```

## The local server

`lib/src/server/web_server_io.dart` runs an `HttpServer` inside the desktop app (the web target
resolves a stub). Off by default: `settings()` returns `enabled: false` on a fresh install, and
the dialog writes the choice to `<config>/pistisai-mindmap/server.json`.

- **Off by default; remembered once chosen.** Started from the network icon in the bar; the
  `LAN` chip shows while it is serving.
- **Token path.** Every request must arrive under `/s/<token>/`; the token is minted per start
  with `Random.secure()`, so an old link dies when the app restarts.
- **Bundle re-rooting.** The web build is made for `/`, so `index.html` is rewritten on the way
  out: `<base href="/s/<token>/">` and absolute `href`/`src` get the prefix. Relative paths keep
  working through the base href.
- **Sections.** Each one carries `n`, `title`, `profile` (`personal` or `business`, taken from
  `<!-- profile: ... -->` markers in the source document), `lens` (`map` by default, or `budget`
  from `<!-- lens: budget -->`) and `sources`. Sections owned by the budget lens are not drawn as
  map cards: the budget tab renders their claims itself, with the line each one came from.
- **Data.** `graph.json` and `sources.json` come from `recordDirectory()`
  (`lib/src/record_path_io.dart`): `PISTISAI_MINDMAP_DATA`, else the working directory when it
  holds a `graph.json`, else `~/.hermes/share/map` — the map the agent compiles. With none of
- **Icons.** One master is drawn by `tool/make_icons.py` and every platform slot is
  generated from it (web, Android densities, iOS catalogue, macOS catalogue, Windows
  `.ico` with sizes 16–256). Sizes at or below 48 px use a simplified mark — dots without
  spokes — because below that the spokes are thinner than a pixel and merge into the dots.
- **Install.** `tool/install.py` copies the skill and the two builders into a harness
  (`--harness-dir`, default `~/.hermes`) and creates the record directory, never a record.
- **Never the live record.** `data/graph.json` stays untracked and unbundled. `tool/check-no-live-record.sh`
  fails a build when the record is tracked or when anything but `*.sample.json` lands in the bundled
  data directory, and a test asserts the same about `pubspec.yaml`.
  those the app shows the empty state. `app-version.json` is generated per request so a client
  can poll it.
- **Read-only and private-only.** GET/HEAD only; loopback, RFC1918, link-local and IPv6 ULA
  source addresses are answered, everything else gets 403; paths are refused outside the web
  root, including encoded traversal.
- **Web root.** `PISTISAI_MINDMAP_WEB`, then `webapp/` beside the executable, then `webapp/` or
  `build/web/` in the working directory. `tool/bundle_web.sh` builds the web bundle and copies it
  into the desktop builds; the release workflow does the same before packaging.

`test/web_server_test.dart` covers the token gate, traversal refusal, read-only method handling,
address filtering and the re-rooted index.

## Why sources are fetched, not embedded

An `<iframe>` of a private Notion page renders blank: Notion sends `X-Frame-Options: DENY` and a
`frame-ancestors` CSP. The Notion token and Google credentials also must not reach a browser. So
the document text is fetched server-side into `sources.json` and rendered as a page in the app.

## CI

`.github/workflows/build.yml` builds web, Linux, Windows, macOS, Android and iOS on every push
to master and every PR, and runs `flutter analyze` + `flutter test`. Flutter is pinned to the
version the app is developed with (3.47.9): stable 3.50 deprecates
`package:flutter/material.dart` and requires AGP 9.1.1, which is an app change, not a CI change.

## Releases

Two workflows, the same division pistisai-app uses: a gate that keeps versions sane, and a
release that builds and publishes.

**`version-check.yml`** runs on every PR and on master: `version:` must be `X.Y.Z+B` and must not
be behind the newest `v*` tag.

**`release.yml`** cuts the release:

- **`workflow_dispatch` on master** with `bump: patch|minor|major` (or an explicit `version`) —
  writes `version: X.Y.Z+B` into `pubspec.yaml`, commits it, tags `vX.Y.Z+B`, and releases that
  commit. B is the previous B plus one, so it never decreases.
- **Tag `vX.Y.Z+B`** — the `X.Y.Z` half must equal `pubspec.yaml`, or the run stops before
  building anything.

Each platform job produces a versioned asset — `pistisai-mindmap-web-X.Y.Z.zip`,
`-linux-X.Y.Z-x86_64.AppImage` (+ `.sha256`), `-linux-X.Y.Z-x64.tar.gz` (+ `.sha256`),
`-windows-X.Y.Z-x64-portable.zip`, `-macos-X.Y.Z-x64.zip`, `-android-X.Y.Z.apk`,
`-ios-X.Y.Z.zip` — and the release job refuses to publish if any one of them is missing.
The Linux job also launches the AppImage it just built on a virtual display and fails the
release if the image exits on its own — a package that does not start is not an asset. It then writes `SHA256SUMS`, creates the release as a
draft, uploads, publishes it, and verifies the published asset count and that every versioned
filename is present.

The desktop jobs build the web bundle and place it in the artifact as `webapp/`, which is what
the in-app server serves.

To cut one:

```bash
gh workflow run release.yml -f bump=minor      # or -f version=0.3.0
```

Tag-triggered runs are deliberately not chained from the dispatch (a tag pushed with
`GITHUB_TOKEN` starts no workflow); the same run bumps, tags and builds, so the chain needs no
App token.
