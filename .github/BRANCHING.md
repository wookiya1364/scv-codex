# Branch flow

The only permanent branch is **`main`**. It is protected (PR required, no
direct push / no deletion / no force-push) via a GitHub ruleset
(`protect-permanent-branches`) plus the `branch-flow` workflow.

## Allowed merges

The vendored core check at
`plugins/scv/vendor/scv-core/core/scripts/check-branch-flow.sh` enforces this
table.

| Target | Allowed sources |
|---|---|
| `main` | `feat/*` · `fix/*` · `docs/*` · `chore/*` · `refactor/*` · `test/*` |

`branch-flow` also runs two vendored gates on a PR into `main`. A PR that
changes code must add the plan it came from at `scv/archive/<slug>/PLAN.md`
(`check-provenance.sh`) — this repo has no `scv/` workspace, so in practice the
title declares `[no-plan: <reason>]` and names where the plan lives. A PR that
rewrites `plugins/scv/vendor/scv-core/` must declare `[manual-vendor: <reason>]`
(`check-vendor-provenance.sh`). An empty marker with no reason is refused by
both. Both exempt the sync's `chore/core-*`; prose-only diffs are exempt from
provenance. No target branch is exempt.

## Flow

1. Branch off `main` (e.g. `feat/<slug>`), open a PR **→ `main`**.
2. Merge it. Merging releases nothing.

A release goes out by one of two doors — the Core sync's own pull request, or
the release button. See [docs/RELEASING.md](../docs/RELEASING.md).

Merged head branches are auto-deleted (repo setting `delete_branch_on_merge`).

> This file is the branch-strategy reference used by the
> vendored `check-branch-flow.sh` check and the `branch-flow` GitHub Actions
> workflow.
