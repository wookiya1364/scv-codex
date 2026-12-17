#!/usr/bin/env bash
# test-release-flow.sh — the release flow, read from the workflow files.
#
# Work branches merge straight into main and merging releases nothing. A release leaves this
# repository by exactly two doors:
#   1. core-sync.yml — the run that syncs a Core release opens ONE pull request into main (Core,
#      wrapper version and notes together), merges it when its checks pass, then tags and
#      publishes in the same run. A failed check ends the run failed.
#   2. release.yml — the button (workflow_dispatch only). It releases VERSION on main, and only
#      when that tag does not exist yet.
# No workflow releases on push. This test fails when a workflow file stops saying so, and when a
# check the pull requests used to get is dropped.
#
# Run: bash plugins/scv/tests/test-release-flow.sh
set -uo pipefail

PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$PLUGIN_ROOT/../.." && pwd)"
WF="$REPO_ROOT/.github/workflows"
SYNC="$WF/core-sync.yml"
BUTTON="$WF/release.yml"
CI="$WF/plugin-ci.yml"
FLOW="$WF/branch-flow.yml"
PASS=0; FAIL=0
ok()   { echo "  ✓ $1"; PASS=$((PASS + 1)); }
fail() { echo "  ✖ FAIL: $1"; FAIL=$((FAIL + 1)); }
check() { if "${@:2}"; then ok "$1"; else fail "$1"; fi; }

code() { grep -vE '^[[:space:]]*#' "$1" 2>/dev/null; }              # a workflow without its comment lines
# Searches below read the text first (grep -q … <<<"$text"), never through a pipe: grep -q leaves at
# its first hit, the writer's pipe breaks, and under pipefail that reads as "not found".
triggers() {                                                        # the keys under `on:`, one per line
  awk '/^on:/ { inside = 1; next } /^[^[:space:]#]/ { inside = 0 } inside && /^  [a-z_]+:/ { sub(/:.*/, ""); sub(/^  /, ""); print }' "$1" 2>/dev/null | sort
}
step() {                                                            # <file> <step name> → that step's lines
  awk -v want="$2" '
    /^      - / { inside = 0 }
    /^      - name: / { name = $0; sub(/^      - name: /, "", name); if (name == want) inside = 1 }
    inside { print }' "$1" 2>/dev/null
}
# What counts as releasing: creating or pushing a tag, creating a GitHub release, or the script that does both.
RELEASES='publish-release\.sh|gh release create|git tag |git push origin "?\$\{?tag'
releasing() { grep -qE "$RELEASES" <<<"$(code "$1")"; }

echo "── [T8] no workflow names develop or stage ──"
n="$(cat "$WF"/*.yml | grep -cwE 'develop|stage' || true)"
[[ "$n" -eq 0 ]] && ok "0 uses of develop · stage in .github/workflows" || fail "$n line(s) in .github/workflows still name develop or stage"
for gone in promote.yml channel-sync.yml; do
  [[ ! -e "$WF/$gone" ]] && ok "absent: $gone" || fail "still there: $gone"
done

echo "── [T10] the Core sync reads main and opens its pull request into main ──"
check "it checks out main" grep -qE '^[[:space:]]+ref: main$' "$SYNC"
[[ "$(code "$SYNC" | grep -c -- '--base main')" -ge 3 ]] && ok "the pull request is looked up and opened with --base main" || fail "--base main is missing from the lookups or from gh pr create"
[[ "$(code "$SYNC" | grep -cE -- '--base [^m]')" -eq 0 ]] && ok "no other base branch" || fail "another --base value is present"

echo "── [T12] a release leaves only through the sync run or the button ──"
doors=""
for f in "$WF"/*.yml; do releasing "$f" && doors="$doors ${f##*/}"; done
[[ "$doors" == " core-sync.yml release.yml" ]] && ok "release commands only in core-sync.yml and release.yml" || fail "release commands found in:${doors:- (none)}"

on_push=0; manual_only=0
for f in "$WF"/*.yml; do
  releasing "$f" || continue
  t="$(triggers "$f" | tr '\n' ' ')"
  case " $t" in *" push "*|*" pull_request "*|*" pull_request_target "*|*" workflow_run "*) on_push=$((on_push + 1)) ;; esac
  [[ "$t" == "workflow_dispatch " ]] && manual_only=$((manual_only + 1))
done
[[ "$on_push" -eq 0 ]] && ok "0 releasing workflows start on push or on a pull request" || fail "$on_push releasing workflow(s) start on push or on a pull request"
[[ "$manual_only" -eq 1 ]] && ok "exactly 1 release button (workflow_dispatch only)" || fail "$manual_only manual-only releasing workflow(s), expected 1"
[[ "$(triggers "$BUTTON" | tr '\n' ' ')" == "workflow_dispatch " ]] && ok "release.yml starts by hand only" || fail "release.yml triggers: $(triggers "$BUTTON" | tr '\n' ' ')"
[[ "$(triggers "$SYNC" | tr '\n' ' ')" == "repository_dispatch schedule workflow_dispatch " ]] \
  && ok "core-sync.yml starts on the Core notice, the daily schedule, or by hand" || fail "core-sync.yml triggers: $(triggers "$SYNC" | tr '\n' ' ')"

merge="$(step "$SYNC" "Wait for the checks and merge")"
publish="$(step "$SYNC" "Tag and publish the wrapper release")"
[[ -n "$merge" && -n "$publish" ]] && ok "the sync run has a merge step and a publish step" || fail "merge or publish step not found in core-sync.yml"
grep -qE "^[[:space:]]+if: steps\.pr\.outputs\.number != ''$" <<<"$merge" \
  && ok "merge runs only for the pull request this run opened or refreshed" || fail "the merge step is not tied to this run's pull request"
grep -q 'core/scripts/pr-await-merge.sh' <<<"$merge" \
  && ok "merge waits with the vendored pr-await-merge.sh" || fail "the merge step does not call pr-await-merge.sh"
await_line="$(printf '%s\n' "$merge" | grep -n 'pr-await-merge.sh' | head -n 1 | cut -d: -f1)"
merged_line="$(printf '%s\n' "$merge" | grep -n 'merged=true' | head -n 1 | cut -d: -f1)"
[[ -n "$await_line" && -n "$merged_line" && "$await_line" -lt "$merged_line" ]] \
  && ok "merged=true is written only after the wait and merge succeeded" || fail "merged=true is not written after pr-await-merge.sh"
if grep -qE '\|\| *(true|:|echo)' <<<"$(grep -E 'pr-await-merge\.sh' <<<"$merge")"; then
  fail "a failed wait is swallowed (|| true) — the run would end green"
else
  ok "a failed check fails the step"
fi
grep -qE 'set -e' <<<"$merge" && ok "the merge step stops on the first error" || fail "the merge step does not set -e"
[[ "$(code "$SYNC" | grep -c 'continue-on-error')" -eq 0 ]] && ok "no step may fail quietly (continue-on-error: 0)" || fail "continue-on-error is used in core-sync.yml"
grep -qE "^[[:space:]]+if: steps\.merge\.outputs\.merged == 'true'$" <<<"$publish" \
  && ok "publish runs only after this run merged its own pull request" || fail "the publish step is not conditioned on this run's merge"
in_file="$(code "$SYNC" | grep -cE "$RELEASES" || true)"
[[ "$in_file" -ge 1 && "$in_file" -eq "$(printf '%s\n' "$publish" | grep -vE '^[[:space:]]*#' | grep -cE "$RELEASES")" ]] \
  && ok "every release command of the sync run sits inside that one step" || fail "a release command sits outside the publish step"
grep -q 'steps.prepare.outputs.version' <<<"$publish" \
  && ok "publish checks that main carries the version this run prepared" || fail "the publish step does not compare the version"

echo "── [T11] the sync pull request carries the wrapper version and notes ──"
prepare="$(step "$SYNC" "Set the wrapper version and release notes")"
grep -q 'tools/prepare-release.sh' <<<"$prepare" && ok "the sync run calls tools/prepare-release.sh" || fail "the sync run does not prepare the wrapper release"
grep -qE 'gh release view .*--repo wookiya1364/scv-core' <<<"$prepare" && ok "Core's notes come from the Core GitHub release" || fail "the Core notes are not read from the Core release"
grep -q 'core/scripts/wrapper-release.sh' "$REPO_ROOT/tools/prepare-release.sh" 2>/dev/null \
  && grep -qE '"\$WRAPPER_RELEASE" version "\$CORE_VERSION" codex' "$REPO_ROOT/tools/prepare-release.sh" \
  && ok "the version comes from wrapper-release.sh with the suffix codex" || fail "prepare-release.sh does not ask wrapper-release.sh for the codex version"
grep -q 'release-tag-plan.sh' "$REPO_ROOT/tools/publish-release.sh" 2>/dev/null \
  && ok "the tag decision comes from release-tag-plan.sh" || fail "publish-release.sh does not ask release-tag-plan.sh"
grep -q 'git add .*VERSION.*CHANGELOG.md.*docs/releases' <<<"$(code "$SYNC")" && ok "version, CHANGELOG and notes are committed to the sync branch" || fail "the sync commit leaves out VERSION, CHANGELOG.md or docs/releases"

echo "── the button ──"
check "the button refuses any ref but main" grep -q 'refs/heads/main' "$BUTTON"
check "the button verifies the tree before it tags" grep -q 'bash tools/verify-core.sh' "$BUTTON"
check "the button releases through tools/publish-release.sh" grep -q 'bash tools/publish-release.sh' "$BUTTON"

echo "── no check was dropped ──"
ci_code="$(code "$CI")"
for cmd in \
  'bash tools/verify-core.sh' \
  'bash plugins/scv/tests/test-codex-plugin.sh' \
  'bash plugins/scv/tests/test-guard-registration.sh' \
  'bash plugins/scv/tests/test-ci-shards.sh' \
  'bash plugins/scv/tests/test-shared-core-adapter.sh' \
  'bash plugins/scv/tests/test-apply-model-policy.sh' \
  'bash plugins/scv/tests/test-vendor-core.sh' \
  'bash plugins/scv/prompting/check.sh' \
  'tools/check-readme.sh --profile codex .' \
  'test-vendor-core-atomicity.sh --part' \
  'core/tests/run-dry.sh' \
  'core/tests/run-focused.sh --dir core/tests --shard' \
  'tools/validate-core-tree.py' \
  'bash plugins/scv/tests/test-release-flow.sh' \
  'bash plugins/scv/tests/test-update.sh' \
  'bash plugins/scv/tests/test-release-scripts.sh'; do
  grep -qF -- "$cmd" <<<"$ci_code" || fail "plugin-ci.yml no longer runs: $cmd"
done
ok "plugin-ci.yml: every earlier check is still there, plus the three new tests"
[[ "$(awk '/^jobs:/ { j = 1; next } j && /^  [a-z]+:$/ { sub(/:/, ""); sub(/^  /, ""); print }' "$CI" | tr '\n' ' ')" == "validate adapter atomicity core " ]] \
  && ok "plugin-ci.yml keeps its four jobs" || fail "plugin-ci.yml jobs changed"
[[ " $(triggers "$CI" | tr '\n' ' ')" == *" pull_request "* ]] && ok "plugin-ci.yml runs on pull requests" || fail "plugin-ci.yml lost its pull_request trigger"
grep -qE '^    branches: \[main\]$' <<<"$ci_code" && ok "plugin-ci.yml runs on pushes to main" || fail "plugin-ci.yml push branches are not [main]"
check "branch-flow runs on pull requests into main" grep -qE '^    branches: \[main\]$' "$FLOW"
check "branch-flow keeps its job name (the required check)" grep -qE '^  check-branch-flow:$' "$FLOW"
for gate in check-branch-flow.sh check-provenance.sh check-vendor-provenance.sh check-privacy.sh; do
  grep -qF "core/scripts/$gate" <<<"$(code "$FLOW")" || fail "branch-flow.yml no longer runs $gate"
done
ok "branch-flow keeps its four gates"

echo; echo "test-release-flow: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
