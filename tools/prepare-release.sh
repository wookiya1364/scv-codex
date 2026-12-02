#!/usr/bin/env bash
# Prepare the wrapper release that goes with a Core version: the wrapper version, the release
# notes file and the CHANGELOG entry. The Core sync puts all three into its pull request, so one
# merge carries the new Core and the release that ships it.
#
#   tools/prepare-release.sh <core-version> [--core-notes-file FILE] [--tags-file FILE] [--date YYYY-MM-DD]
#
#   --core-notes-file  Core's release notes (default: none — the notes are then one sentence).
#   --tags-file        existing tags, one per line (default: git ls-remote --tags origin).
#   --date             the CHANGELOG date (default: today in Asia/Seoul).
#
# Output:  WRAPPER_VERSION: X.Y.Z-codex.N
#          NOTES_FILE: docs/releases/X.Y.Z-codex.N.md
#          CHANGELOG: added | kept
# Exit: 0 · 1 the version or the notes could not be made (nothing is written) · 2 usage.
#
# The two decisions come from the vendored Core (core/scripts/wrapper-release.sh): the version is
# <core>-codex.<N>, N following the highest existing v<core>-codex.<n> tag, and the notes are
# Core's notes under one sentence. Nothing is invented here — empty Core notes give the one
# sentence. This script only reads and writes files; it tags nothing and publishes nothing.
#
# Sourcing this file defines the functions and runs nothing.

set -uo pipefail

# @pure
# Release notes (stdin) → the CHANGELOG entry for them: "## [<wrapper>] — <date>", a blank line,
# then the notes without their own "# <wrapper>" title. A heading inside the notes moves one
# level down so it stays under the entry; lines inside a code block are left as they are.
#   <wrapper version> <date>
changelog_entry_of() {
  local wrapper="${1:-}" date="${2:-}" line started=0 fence=0 heading='^#+ ' blank=""
  [[ -n "$wrapper" && -n "$date" ]] || return 1
  printf '## [%s] — %s\n' "$wrapper" "$date"
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ $started -eq 0 ]]; then
      [[ "$line" == "# $wrapper" || -z "${line//[[:space:]]/}" ]] && continue
      started=1
      printf '\n'
    fi
    # Hold blank lines back until more text follows, so the entry never ends in one.
    if [[ -z "${line//[[:space:]]/}" ]]; then blank="${blank}"$'\n'; continue; fi
    case "$line" in '```'*|'~~~'*) fence=$((1 - fence)) ;; esac
    if [[ $fence -eq 0 && "$line" =~ $heading ]]; then line="#$line"; fi
    printf '%s%s\n' "$blank" "$line"
    blank=""
  done
  return 0
}

# @pure
# A changelog (stdin) and one entry → the changelog with the entry above the first existing
# "## [" entry (at the end when there is none). A changelog that already holds an entry for this
# version comes back unchanged.
#   <wrapper version> <entry text>
changelog_with_entry() {
  local wrapper="${1:-}" entry="${2:-}" line text="" placed=0 has=0
  [[ -n "$wrapper" && -n "$entry" ]] || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" == "## [$wrapper]"* ]] && has=1
    text="${text}${line}"$'\n'
  done
  if [[ $has -eq 1 ]]; then printf '%s' "$text"; return 0; fi
  while IFS= read -r line; do
    if [[ $placed -eq 0 && "$line" == '## ['* ]]; then
      printf '%s\n\n' "$entry"
      placed=1
    fi
    printf '%s\n' "$line"
  done < <(printf '%s' "$text")
  [[ $placed -eq 1 ]] || printf '\n%s\n' "$entry"
  return 0
}

[[ "${BASH_SOURCE[0]}" == "$0" ]] || return 0

usage() { sed -n '6,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2; }

CORE_VERSION=""; CORE_NOTES=""; TAGS_FILE=""; DATE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --core-notes-file|--tags-file|--date)
      [[ $# -ge 2 ]] || { echo "prepare-release.sh: $1 needs a value" >&2; exit 2; }
      case "$1" in
        --core-notes-file) CORE_NOTES="$2" ;;
        --tags-file) TAGS_FILE="$2" ;;
        --date) DATE="$2" ;;
      esac
      shift 2 ;;
    -h|--help) usage ;;
    -*) echo "prepare-release.sh: unknown flag: $1" >&2; usage ;;
    *) [[ -z "$CORE_VERSION" ]] || usage; CORE_VERSION="$1"; shift ;;
  esac
done
[[ -n "$CORE_VERSION" ]] || usage
[[ -z "$DATE" || "$DATE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "prepare-release.sh: --date must be YYYY-MM-DD" >&2; exit 2; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WRAPPER_RELEASE="$REPO_ROOT/plugins/scv/vendor/scv-core/core/scripts/wrapper-release.sh"
CHANGELOG="$REPO_ROOT/CHANGELOG.md"

# --- read: every fact, before anything is written ------------------------------------------
[[ -f "$WRAPPER_RELEASE" ]] || { echo "prepare-release.sh: the vendored Core has no core/scripts/wrapper-release.sh" >&2; exit 1; }
[[ -f "$CHANGELOG" ]] || { echo "prepare-release.sh: CHANGELOG.md not found" >&2; exit 1; }
if [[ -n "$CORE_NOTES" && ! -f "$CORE_NOTES" ]]; then
  echo "prepare-release.sh: cannot read the Core notes: $CORE_NOTES" >&2; exit 1
fi
[[ -n "$DATE" ]] || DATE="$(TZ=Asia/Seoul date +%Y-%m-%d)"

cd "$REPO_ROOT" || exit 1
if [[ -n "$TAGS_FILE" ]]; then
  VERSION_VALUE="$(bash "$WRAPPER_RELEASE" version "$CORE_VERSION" codex --tags-file "$TAGS_FILE")"
else
  VERSION_VALUE="$(bash "$WRAPPER_RELEASE" version "$CORE_VERSION" codex)"
fi
[[ -n "$VERSION_VALUE" ]] || { echo "prepare-release.sh: no wrapper version for Core '$CORE_VERSION'" >&2; exit 1; }

# --- decide: the notes, the entry, the new changelog — all in memory ------------------------
if [[ -n "$CORE_NOTES" ]]; then
  NOTES="$(bash "$WRAPPER_RELEASE" notes "$CORE_VERSION" "$VERSION_VALUE" --notes-file "$CORE_NOTES")"
else
  NOTES="$(bash "$WRAPPER_RELEASE" notes "$CORE_VERSION" "$VERSION_VALUE" < /dev/null)"
fi
[[ -n "$NOTES" ]] || { echo "prepare-release.sh: no release notes for $VERSION_VALUE" >&2; exit 1; }
ENTRY="$(printf '%s\n' "$NOTES" | changelog_entry_of "$VERSION_VALUE" "$DATE")" || exit 1
NEW_CHANGELOG="$(changelog_with_entry "$VERSION_VALUE" "$ENTRY" < "$CHANGELOG")" || exit 1
if [[ "$NEW_CHANGELOG" == "$(cat "$CHANGELOG")" ]]; then CHANGELOG_RESULT=kept; else CHANGELOG_RESULT=added; fi

# --- write ----------------------------------------------------------------------------------
bash "$SCRIPT_DIR/set-wrapper-version.sh" "$VERSION_VALUE" >/dev/null || exit 1
mkdir -p "$REPO_ROOT/docs/releases"
printf '%s\n' "$NOTES" > "$REPO_ROOT/docs/releases/$VERSION_VALUE.md"
printf '%s\n' "$NEW_CHANGELOG" > "$CHANGELOG"

echo "WRAPPER_VERSION: $VERSION_VALUE"
echo "NOTES_FILE: docs/releases/$VERSION_VALUE.md"
echo "CHANGELOG: $CHANGELOG_RESULT"
