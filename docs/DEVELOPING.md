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
flutter build web --release --base-href /mindmap/
```

## Demo mode

`/?demo=1` (and `/?demo=1&tab=budget`) loads `data/graph.sample.json` and
`data/sources.sample.json` from the bundled assets and never requests the host's `graph.json`.
The bar shows a `demo data` chip. Without the flag the app reads `graph.json` next to
`index.html` and falls back to the sample only when that file is missing or unreadable.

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
data/graph.sample.json invented fallback, also the demo record
test/widget_test.dart  behaviour tests
tool/screenshots.sh    demo screenshots for the README
```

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

`.github/workflows/release.yml` cuts a release the way the main PistisAI app does:

- **Tag `vX.Y.Z`** — the tag must equal `version:` in `pubspec.yaml`, or the run stops before
  building anything.
- **`workflow_dispatch` on master with a version** — writes `version: X.Y.Z+<run number>` into
  `pubspec.yaml`, commits it, tags `vX.Y.Z`, and releases that commit.

Each platform job produces a versioned asset — `pistisai-mindmap-web-X.Y.Z.zip`,
`-linux-X.Y.Z-x64.tar.gz` (+ `.sha256`), `-windows-X.Y.Z-x64-portable.zip`,
`-macos-X.Y.Z-x64.zip`, `-android-X.Y.Z.apk`, `-ios-X.Y.Z.zip` — and the release job refuses to
publish if any one of them is missing. It then writes `SHA256SUMS`, creates the release as a
draft, uploads, publishes it, and verifies the published asset count and that every versioned
filename is present.

To cut one:

```bash
gh workflow run release.yml -f version=0.2.0
```
