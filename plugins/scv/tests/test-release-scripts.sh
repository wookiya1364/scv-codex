#!/usr/bin/env bash
# test-release-scripts.sh — the two scripts behind the wrapper's own release.
#
#   tools/prepare-release.sh  what the Core sync adds to its pull request: the wrapper version
#                             (X.Y.Z-codex.N from the vendored wrapper-release.sh), the release
#                             notes file and the CHANGELOG entry. Reads and writes files only.
#   tools/publish-release.sh  the end of both release doors: asks the vendored
#                             release-tag-plan.sh, then tags and publishes — or refuses.
#
# prepare-release.sh runs in a throwaway copy of the files it touches. publish-release.sh runs in
# a throwaway clone with a local bare remote and a fake gh that records its calls. Nothing here
# reaches the network or this checkout.
#
# Run: bash plugins/scv/tests/test-release-scripts.sh
set -uo pipefail

PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$PLUGIN_ROOT/../.." && pwd)"
CORE_SCRIPTS="$PLUGIN_ROOT/vendor/scv-core/core/scripts"
PREPARE="$REPO_ROOT/tools/prepare-release.sh"
PUBLISH="$REPO_ROOT/tools/publish-release.sh"
PASS=0; FAIL=0
ok()   { echo "  ✓ $1"; PASS=$((PASS + 1)); }
fail() { echo "  ✖ FAIL: $1"; FAIL=$((FAIL + 1)); }

W="$(mktemp -d "${TMPDIR:-/tmp}/scv-codex-release-test.XXXXXX")"; trap 'rm -rf "$W"' EXIT

echo "── [T11] the wrapper version, from the vendored Core ──"
WR="$CORE_SCRIPTS/wrapper-release.sh"
: > "$W/no-tags"; printf 'v1.2.3-codex.1\nv1.2.2-codex.4\n' > "$W/one-tag"
got="$(bash "$WR" version 1.2.3 codex --tags-file "$W/no-tags" 2>&1)"
[[ "$got" == "1.2.3-codex.1" ]] && ok "Core 1.2.3, no tag yet → 1.2.3-codex.1" || fail "no tag → [$got]"
got="$(bash "$WR" version 1.2.3 codex --tags-file "$W/one-tag" 2>&1)"
[[ "$got" == "1.2.3-codex.2" ]] && ok "Core 1.2.3, v1.2.3-codex.1 exists → 1.2.3-codex.2" || fail "one tag → [$got]"

# ---------------------------------------------------------------------------------------------
echo "── prepare-release.sh ──"
# A copy of exactly the files the script reads and writes.
copy_tree() {
  local dest="$1"
  rm -rf "$dest"; mkdir -p "$dest/tools" "$dest/docs/releases" "$dest/plugins/scv/.codex-plugin" "$dest/plugins/scv/vendor/scv-core/core/scripts"
  cp "$REPO_ROOT/tools/set-wrapper-version.sh" "$dest/tools/"
  [[ -f "$PREPARE" ]] && cp "$PREPARE" "$dest/tools/"
  cp "$WR" "$dest/plugins/scv/vendor/scv-core/core/scripts/"
  cp "$REPO_ROOT/plugins/scv/.codex-plugin/plugin.json" "$dest/plugins/scv/.codex-plugin/"
  echo "9.9.8-codex.1" > "$dest/VERSION"; echo "9.9.8-codex.1" > "$dest/plugins/scv/VERSION"
  printf '%s\n' '# Changelog' '' 'Header line.' '' '## [9.9.8-codex.1] — 2026-01-01' '' '### Older entry' '' '- kept' > "$dest/CHANGELOG.md"
}
T="$W/tree"
CORE_NOTES="$W/core-notes.md"
printf '%s\n' '**One sentence.**' '' '## Things to know' '' '- a' '' '```bash' '# not a heading' '```' > "$CORE_NOTES"

if [[ ! -f "$PREPARE" ]]; then
  fail "tools/prepare-release.sh does not exist"
else
  copy_tree "$T"
  OUT="$(bash "$T/tools/prepare-release.sh" 9.9.9 --core-notes-file "$CORE_NOTES" --tags-file "$W/no-tags" --date 2026-12-03 2>&1)"; rc=$?
  [[ $rc -eq 0 && "$OUT" == *"WRAPPER_VERSION: 9.9.9-codex.1"* && "$OUT" == *"NOTES_FILE: docs/releases/9.9.9-codex.1.md"* ]] \
    && ok "prints the version and the notes path" || fail "rc=$rc $OUT"
  [[ "$(cat "$T/VERSION")" == "9.9.9-codex.1" && "$(cat "$T/plugins/scv/VERSION")" == "9.9.9-codex.1" ]] \
    && grep -q '"version": "9.9.9-codex.1"' "$T/plugins/scv/.codex-plugin/plugin.json" \
    && ok "the three version files carry 9.9.9-codex.1" || fail "version files were not all set"
  N="$T/docs/releases/9.9.9-codex.1.md"
  [[ "$(sed -n 1p "$N" 2>/dev/null)" == "# 9.9.9-codex.1" && "$(sed -n 3p "$N")" == "Core 9.9.9 을 싣습니다." ]] \
    && ok "notes start with the title and the one sentence" || fail "notes head: $(sed -n 1,3p "$N" 2>/dev/null | tr '\n' '|')"
  [[ "$(sed -n '5,$p' "$N")" == "$(cat "$CORE_NOTES")" ]] && ok "notes carry Core's notes unchanged" || fail "the Core body changed in the notes"
  C="$T/CHANGELOG.md"
  [[ "$(sed -n 1,5p "$C")" == $'# Changelog\n\nHeader line.\n\n## [9.9.9-codex.1] — 2026-12-03' ]] \
    && ok "the CHANGELOG entry sits above the previous one, under the header" || fail "CHANGELOG head: $(sed -n 1,6p "$C" | tr '\n' '|')"
  [[ "$(sed -n 7p "$C")" == "Core 9.9.9 을 싣습니다." ]] && ok "the entry starts with the one sentence" || fail "entry line: $(sed -n 7p "$C")"
  grep -qx '### Things to know' "$C" && ! grep -qx '## Things to know' "$C" \
    && ok "a heading from the notes moves one level down in the CHANGELOG" || fail "notes heading was not demoted"
  grep -qx '# not a heading' "$C" && ok "a # line inside a code block is left alone" || fail "a code-block line was changed"
  [[ "$(tail -n 5 "$C")" == $'## [9.9.8-codex.1] — 2026-01-01\n\n### Older entry\n\n- kept' ]] \
    && ok "older entries are untouched" || fail "older entries changed: $(tail -n 5 "$C" | tr '\n' '|')"
  [[ "$(grep -c '^# 9.9.9-codex.1$' "$C")" -eq 0 ]] && ok "the notes title is not repeated in the CHANGELOG" || fail "the notes title leaked into the CHANGELOG"

  before="$(cat "$C")"
  OUT="$(bash "$T/tools/prepare-release.sh" 9.9.9 --core-notes-file "$CORE_NOTES" --tags-file "$W/no-tags" --date 2026-12-04 2>&1)"; rc=$?
  [[ $rc -eq 0 && "$(cat "$C")" == "$before" && "$(grep -c '^## \[9.9.9-codex.1\]' "$C")" -eq 1 ]] \
    && ok "a second run adds no second entry" || fail "second run: rc=$rc entries=$(grep -c '^## \[9.9.9-codex.1\]' "$C")"

  copy_tree "$T"
  printf 'v9.9.9-codex.1\n' > "$W/taken"
  OUT="$(bash "$T/tools/prepare-release.sh" 9.9.9 --core-notes-file "$CORE_NOTES" --tags-file "$W/taken" --date 2026-12-03 2>&1)"; rc=$?
  [[ $rc -eq 0 && "$(cat "$T/VERSION")" == "9.9.9-codex.2" && -f "$T/docs/releases/9.9.9-codex.2.md" ]] \
    && ok "an existing v9.9.9-codex.1 tag gives 9.9.9-codex.2" || fail "rc=$rc VERSION=$(cat "$T/VERSION")"

  copy_tree "$T"
  : > "$W/empty-notes"
  OUT="$(bash "$T/tools/prepare-release.sh" 9.9.9 --core-notes-file "$W/empty-notes" --tags-file "$W/no-tags" --date 2026-12-03 2>&1)"; rc=$?
  [[ $rc -eq 0 && "$(cat "$T/docs/releases/9.9.9-codex.1.md")" == $'# 9.9.9-codex.1\n\nCore 9.9.9 을 싣습니다.' ]] \
    && ok "empty Core notes give the title and the one sentence only" || fail "rc=$rc notes: $(tr '\n' '|' < "$T/docs/releases/9.9.9-codex.1.md" 2>/dev/null)"
  [[ "$(sed -n 5,9p "$T/CHANGELOG.md")" == $'## [9.9.9-codex.1] — 2026-12-03\n\nCore 9.9.9 을 싣습니다.\n\n## [9.9.8-codex.1] — 2026-01-01' ]] \
    && ok "and a one-line CHANGELOG entry — nothing invented" || fail "entry: $(sed -n 5,9p "$T/CHANGELOG.md" | tr '\n' '|')"

  copy_tree "$T"
  OUT="$(bash "$T/tools/prepare-release.sh" 9.9 --core-notes-file "$CORE_NOTES" --tags-file "$W/no-tags" 2>&1)"; rc=$?
  [[ $rc -ne 0 && "$(cat "$T/VERSION")" == "9.9.8-codex.1" && "$(grep -c '^## \[' "$T/CHANGELOG.md")" -eq 1 && -z "$(ls "$T/docs/releases")" ]] \
    && ok "an unreadable Core version stops before anything is written" || fail "bad version: rc=$rc VERSION=$(cat "$T/VERSION")"
  OUT="$(bash "$T/tools/prepare-release.sh" 9.9.9 --core-notes-file "$W/does-not-exist" --tags-file "$W/no-tags" 2>&1)"; rc=$?
  [[ $rc -ne 0 && "$(cat "$T/VERSION")" == "9.9.8-codex.1" ]] && ok "a missing Core notes file stops before anything is written" || fail "missing notes: rc=$rc"
fi

# ---------------------------------------------------------------------------------------------
echo "── publish-release.sh ──"
GIT_ID=(-c user.name=test -c user.email=test@example.invalid -c init.defaultBranch=main -c commit.gpgsign=false -c tag.gpgsign=false)
mkdir -p "$W/bin"
cat > "$W/bin/gh" <<'FG'
#!/usr/bin/env bash
echo "$*" >> "$GH_DIR/calls"
case "$1 $2" in
  "release view") [[ -f "$GH_DIR/released-$3" ]] ;;
  "release create") : > "$GH_DIR/released-$3" ;;
  *) exit 8 ;;
esac
FG
chmod +x "$W/bin/gh"

# new_repo <version> → a clone at $W/clone on main, pushed to the bare remote $W/remote.git
new_repo() {
  rm -rf "$W/remote.git" "$W/clone" "$W/gh"; mkdir -p "$W/gh"; : > "$W/gh/calls"
  git "${GIT_ID[@]}" init -q --bare "$W/remote.git"
  git "${GIT_ID[@]}" init -q "$W/clone"
  mkdir -p "$W/clone/tools" "$W/clone/docs/releases" "$W/clone/plugins/scv/vendor/scv-core/core/scripts"
  [[ -f "$PUBLISH" ]] && cp "$PUBLISH" "$W/clone/tools/"
  cp "$CORE_SCRIPTS/release-tag-plan.sh" "$W/clone/plugins/scv/vendor/scv-core/core/scripts/"
  printf '%s\n' "$1" > "$W/clone/VERSION"
  [[ -n "${2:-}" ]] && printf '# %s\n\nnotes\n' "$1" > "$W/clone/docs/releases/$1.md"
  : > "$W/clone/docs/releases/.keep"
  git -C "$W/clone" "${GIT_ID[@]}" add -A
  git -C "$W/clone" "${GIT_ID[@]}" commit -q -m "release $1"
  git -C "$W/clone" "${GIT_ID[@]}" branch -M main
  git -C "$W/clone" remote add origin "$W/remote.git"
  git -C "$W/clone" push -q origin main
}
publish() { (cd "$W/clone" && GH_DIR="$W/gh" GITHUB_REPOSITORY=someone/scv-codex PATH="$W/bin:$PATH" bash tools/publish-release.sh "$@" 2>&1); }
remote_tags() { git -C "$W/clone" ls-remote --tags origin | sed -n 's#^.*refs/tags/##p' | grep -v '\^{}$' | tr '\n' ' '; }
creates() { grep -c '^release create ' "$W/gh/calls" || true; }

if [[ ! -f "$PUBLISH" ]]; then
  fail "tools/publish-release.sh does not exist"
else
  new_repo 1.2.3-codex.1 with-notes
  OUT="$(publish)"; rc=$?
  [[ $rc -eq 0 && "$(remote_tags)" == "v1.2.3-codex.1 " && "$OUT" == *"RESULT: published v1.2.3-codex.1"* ]] \
    && ok "a new version is tagged on the remote and published" || fail "rc=$rc tags=[$(remote_tags)] $OUT"
  [[ "$(git -C "$W/clone" cat-file -t v1.2.3-codex.1 2>/dev/null)" == tag ]] && ok "the tag is annotated" || fail "the tag is not annotated"
  grep -qx 'release create v1.2.3-codex.1 --verify-tag --title scv-codex v1.2.3-codex.1 --notes-file docs/releases/1.2.3-codex.1.md' "$W/gh/calls" \
    && ok "the release uses the notes file of that version" || fail "gh calls: $(tr '\n' '|' < "$W/gh/calls")"

  OUT="$(publish)"; rc=$?
  [[ $rc -eq 0 && "$OUT" == *"RESULT: already-released v1.2.3-codex.1"* && "$(creates)" -eq 1 ]] \
    && ok "the same version again: nothing is tagged or published" || fail "second run: rc=$rc creates=$(creates) $OUT"

  rm -f "$W/gh/released-v1.2.3-codex.1"; : > "$W/gh/calls"
  OUT="$(publish)"; rc=$?
  [[ $rc -eq 0 && "$OUT" == *"RESULT: published v1.2.3-codex.1"* && "$(creates)" -eq 1 && "$(remote_tags)" == "v1.2.3-codex.1 " ]] \
    && ok "a tag on main with no release page: the page is published, the tag kept" || fail "half release: rc=$rc creates=$(creates) $OUT"

  rm -f "$W/gh/released-v1.2.3-codex.1"; : > "$W/gh/calls"
  tagged_at="$(git -C "$W/clone" rev-parse 'v1.2.3-codex.1^{commit}')"
  echo more > "$W/clone/more"; git -C "$W/clone" "${GIT_ID[@]}" add -A; git -C "$W/clone" "${GIT_ID[@]}" commit -q -m more; git -C "$W/clone" push -q origin main
  OUT="$(publish)"; rc=$?
  [[ $rc -eq 0 && "$(creates)" -eq 1 && "$(git -C "$W/clone" ls-remote origin 'refs/tags/v1.2.3-codex.1^{}' | cut -f1)" == "$tagged_at" ]] \
    && ok "main moved on since the tag: the page is still published, the tag does not move" || fail "moved main: rc=$rc creates=$(creates) $OUT"

  new_repo 1.2.8-codex.1 with-notes
  git -C "$W/clone" "${GIT_ID[@]}" switch -q -c feat/tagged
  echo y > "$W/clone/y"; git -C "$W/clone" "${GIT_ID[@]}" add -A; git -C "$W/clone" "${GIT_ID[@]}" commit -q -m y
  git -C "$W/clone" "${GIT_ID[@]}" tag -a v1.2.8-codex.1 -m stray; git -C "$W/clone" push -q origin refs/tags/v1.2.8-codex.1
  git -C "$W/clone" "${GIT_ID[@]}" switch -q main; git -C "$W/clone" tag -d v1.2.8-codex.1 >/dev/null
  OUT="$(publish)"; rc=$?
  [[ $rc -eq 1 && "$(creates)" -eq 0 ]] && ok "a tag on a commit that is not on main, with no release page: refused" || fail "stray tag: rc=$rc creates=$(creates) $OUT"

  new_repo 1.2.4-codex.1
  OUT="$(publish)"; rc=$?
  [[ $rc -eq 0 ]] && grep -qx 'release create v1.2.4-codex.1 --verify-tag --title scv-codex v1.2.4-codex.1 --generate-notes' "$W/gh/calls" \
    && ok "no notes file for the version: notes are generated" || fail "rc=$rc gh calls: $(tr '\n' '|' < "$W/gh/calls")"

  new_repo 1.2.5-codex.1 with-notes
  printf 'hand notes\n' > "$W/hand.md"
  OUT="$(publish --notes-file "$W/hand.md")"; rc=$?
  [[ $rc -eq 0 ]] && grep -q -- "--notes-file $W/hand.md\$" "$W/gh/calls" && ok "--notes-file wins over the default notes" || fail "rc=$rc gh calls: $(tr '\n' '|' < "$W/gh/calls")"

  new_repo 1.2.6-codex.1 with-notes
  OUT="$(publish --notes-file "$W/missing.md")"; rc=$?
  [[ $rc -eq 1 && -z "$(remote_tags)" && "$(creates)" -eq 0 ]] && ok "a missing --notes-file: refused before the tag" || fail "missing notes: rc=$rc tags=[$(remote_tags)]"

  new_repo not-a-version
  OUT="$(publish)"; rc=$?
  [[ $rc -eq 1 && -z "$(remote_tags)" && "$(creates)" -eq 0 ]] && ok "an unreadable VERSION: refused, no tag" || fail "bad VERSION: rc=$rc tags=[$(remote_tags)] $OUT"

  new_repo 1.2.7-codex.1 with-notes
  git -C "$W/clone" "${GIT_ID[@]}" switch -q -c feat/x
  echo x > "$W/clone/x"; git -C "$W/clone" "${GIT_ID[@]}" add -A; git -C "$W/clone" "${GIT_ID[@]}" commit -q -m x
  OUT="$(publish)"; rc=$?
  [[ $rc -eq 1 && -z "$(remote_tags)" && "$(creates)" -eq 0 ]] && ok "a commit that is not on main: refused, no tag" || fail "off main: rc=$rc tags=[$(remote_tags)] $OUT"
fi

echo; echo "test-release-scripts: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
