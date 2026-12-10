---
name: Feature or change
about: A scoped piece of work with acceptance criteria
labels: ["enhancement", "status:ready"]
---

## What

## Why

<!-- the question this makes the map able to answer, or the defect it removes -->

## Acceptance criteria

- [ ]
- [ ]

## Rules this must respect

<!-- the map's rules from AGENTS.md that apply: declared types, hue+shape+label, no synthesised
     edges, a view is a projection, no personal data in the repo -->

## Gate

`bash tool/check-no-live-record.sh`, `python3 tool/sync_version.py --check`,
`python3 tool/test_builder.py`, `flutter analyze`, `flutter test`
