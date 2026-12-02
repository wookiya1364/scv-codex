# Releasing the Codex wrapper

Work branches merge straight into `main`, and merging releases nothing. A
release leaves this repository by one of two doors. Do not tag or publish by
hand — the two doors are what keep every release identical.

| Door | Who starts it | What it releases |
|---|---|---|
| The Core sync (`core-sync.yml`) | nobody — a Core release does | the wrapper version that ships that Core |
| The release button (`release.yml`) | a person | whatever `VERSION` on `main` says, when that tag does not exist yet |

## Door 1 — a Core release arrives

Nothing to do. When scv-core publishes a release it notifies this repository
(the daily schedule is the fallback for a missed notice), and one run of
`core-sync.yml` does all of it:

1. vendors the Core release into `plugins/scv/vendor/scv-core/`;
2. sets the wrapper version, writes `docs/releases/<version>.md` and adds the
   `CHANGELOG.md` entry (`tools/prepare-release.sh`);
3. opens **one** pull request, `chore/core-<core version>` → `main`, holding
   all of that;
4. waits for its checks, and merges it when they pass;
5. tags `main` and publishes the GitHub release (`tools/publish-release.sh`).

Only that pull request releases by itself. Any other merge into `main`
releases nothing.

The version and the notes are not written by hand on this path. Both come from
the vendored Core (`core/scripts/wrapper-release.sh`): the notes are Core's
release notes under one sentence, and when Core's notes are empty they are that
sentence alone. A release page can be edited afterwards.

## Door 2 — the release button

```bash
gh workflow run release.yml                                    # or the Actions tab
gh workflow run release.yml -f notes_file=docs/releases/<version>.md
```

It reads `VERSION` on `main` and releases only when that version has no tag
yet. A version that is already released ends the run with a notice — nothing is
tagged or published. The workflow takes no version argument, so there is
nothing to keep in sync by hand. Without `notes_file` the notes are
`docs/releases/<version>.md` when that file exists, and are generated from the
commits when it does not.

Use it for the two cases the first door does not cover.

**A wrapper-only release.**

```bash
VERSION=<version>       # e.g. VERSION=0.28.0-codex.2

# 1. Bump the wrapper version. This touches VERSION, plugins/scv/VERSION, and
#    plugins/scv/.codex-plugin/plugin.json at once.
bash tools/set-wrapper-version.sh "$VERSION"

# 2. Add the CHANGELOG entry and docs/releases/$VERSION.md, then open a
#    pull request into `main` and merge it. Its title needs
#    [no-plan: <reason>] — see below.

# 3. Release.
gh workflow run release.yml
```

**A Core sync whose checks failed.** The sync run ends failed and its pull
request stays open. Fix it on that branch (`chore/core-<core version>`), merge
the pull request, then press the button. The sync leaves a branch alone once
someone else has committed to it.

## The version number

The wrapper version is `X.Y.Z-codex.N`, so the tag is `vX.Y.Z-codex.N`. That is
the only shape `set-wrapper-version.sh` accepts.

On the Core sync path `X.Y.Z` is the Core version being shipped, and `N`
follows the highest existing `vX.Y.Z-codex.<n>` tag — `1` for the first release
on that Core version.

`N` increments for every further release on the same `X.Y.Z`. A wrapper-only
fix takes the next one: `0.25.0-codex.2` made the guard work that had shipped
inert in `0.25.0-codex.1`, with Core unchanged.

Earlier releases did not always match Core's number (`0.25.0-codex.1` pinned
Core `0.25.1`, `0.20.4-codex.1` pinned Core `0.20.5`). Those records stay as
they are.

## A pull request that changes code needs `[no-plan: <reason>]`

`check-provenance.sh` runs on every pull request into `main` and refuses one
that changes code without adding an archived plan under
`scv/archive/<slug>/PLAN.md`. A version bump counts as code — the root `VERSION`
is not on the gate's exempt list — and this repository has no `scv/` workspace,
so there is no plan here to archive. The plan a change ships lives in scv-core.

So declare it in the title:

```text
chore: release 0.28.0-codex.2 — <what it fixes> [no-plan: a release commit bumps VERSION and adds release notes; the plan it ships is archived in scv-core]
```

The bracket has to hold a reason. A bare `[no-plan]` is refused — the reason is
the point of the marker. The Core sync's own `chore/core-*` branch is exempt.

## Core versions are not yours to bump

`plugins/scv/vendor/scv-core/**` is a materialized Core release. Never edit it
directly, and never bump the versions inside it. A new Core pin arrives as the
automatic `chore/core-<version>` pull request from `core-sync.yml`.

Do not vendor Core by hand. The two paths are not the same work: the sync
resolves the published release artifact and records the canonical *and* the
materialized hash in `core.lock.json`, while a hand copy records whatever the
working tree held at the time. Afterwards nothing tells them apart.

`check-vendor-provenance.sh` enforces this at merge time, from the same
`branch-flow.yml` job as the provenance gate. It denies any pull request that
rewrites `vendor/scv-core/` unless the head branch is the sync's
`chore/core-*`, or the title carries `[manual-vendor: <reason>]` — the same
shape as `[no-plan: <reason>]`, and just as strict about the reason. No target
branch is exempt.

Hand-vendoring stays available, because a Core contract change can genuinely
outrun the sync. It just has to be declared.

## When a Core release needs wrapper work

A Core release that adds or removes a command, or changes what the adapter must
provide, fails the wrapper's own file check (`tools/verify-core.sh`) or its
tests. Then the sync cannot finish by itself:

- when the file check fails, the run stops before it pushes anything — there is
  no pull request yet;
- when a test fails, the pull request is open and red.

Either way the run ends failed. Put the wrapper change on
`chore/core-<core version>` — create the branch from `main` when the sync did
not — and build the rest the way the sync does:

```bash
CORE=<core version>     # e.g. CORE=0.28.0
bash tools/vendor-core.sh --tag "v$CORE"
gh release view "v$CORE" --repo wookiya1364/scv-core --json body --jq '.body // ""' > /tmp/core-notes.md
bash tools/prepare-release.sh "$CORE" --core-notes-file /tmp/core-notes.md
bash tools/verify-core.sh
```

Commit, open or update the pull request into `main` (title
`chore: vendor scv-core <core version>`), merge it when its checks pass, then
press the button.

Checking the wrapper against a Core change before that Core is released
(`bash tools/vendor-core.sh --source <core checkout>` in a scratch copy) is
what keeps this path rare.

## When it fails

Read which step failed.

**"Wait for the checks and merge"** (sync run) — a check went red on the sync
pull request, or it never became mergeable within thirty minutes. The pull
request is still open and nothing was tagged. Fix it, merge it, press the
button. When it only ran out of time, start the sync again
(`gh workflow run core-sync.yml`): it finds its own pull request and waits
again.

The step waits on GitHub's own `mergeStateStatus`, not on a count of checks:
nothing failed, nothing is still running, and GitHub no longer calls the pull
request `BLOCKED`. A job that never got a runner is re-run, at most three
times. The logic is the vendored `core/scripts/pr-await-merge.sh`.

**"Tag and publish"** (either door) — `main` already carries the new `VERSION`.
Press the button: a version with no tag is tagged and published; a tag that is
on `main` but has no release page gets its page; a version that is fully
released is left alone.

**The release button ran old logic** — `workflow_dispatch` executes the copy of
the workflow file on the default branch, so a fix to `release.yml` takes effect
once it is merged into `main`.
