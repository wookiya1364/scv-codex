#!/usr/bin/env bash
# Tag the checked-out commit with the version in VERSION and publish the GitHub release — or
# refuse. This is the end of both release doors: the Core sync run (after it merged its own pull
# request) and the release button (release.yml). Nothing else in this repository releases.
#
#   tools/publish-release.sh [--notes-file FILE]
#
#   --notes-file  release notes (default: docs/releases/<version>.md; generated from the commits
#                 when that file does not exist).
#
# Output:  RESULT: published vX.Y.Z-codex.N          tagged (or tag kept) and released
#          RESULT: already-released vX.Y.Z-codex.N   the tag and its release exist — nothing done
# Exit: 0 for the two results above · 1 refused or failed · 2 usage.
#
# The decision is the vendored Core's (core/scripts/release-tag-plan.sh): a version whose tag
# exists is not released again, and an unreadable VERSION is refused. Two rules are added here:
#   - the commit must be on origin/main — a work branch never releases;
#   - a tag that is on main but has no release page is a release that stopped half way (the tag
#     went out, the page did not). It is finished, not refused: the page is published for the
#     tag as it stands. The same tag on a commit that is not on main is refused.
#
# Environment: GH_TOKEN (for gh) · GITHUB_REPOSITORY (owner/repo — the release title uses the
# repository name).

set -uo pipefail

usage() { sed -n '6,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2; }
stop() { echo "::error::$1" >&2; echo "publish-release.sh: $1" >&2; exit 1; }

NOTES_ARG=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --notes-file)
      [[ $# -ge 2 ]] || { echo "publish-release.sh: --notes-file needs a file" >&2; exit 2; }
      NOTES_ARG="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "publish-release.sh: unknown argument: $1" >&2; usage ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TAG_PLAN="$REPO_ROOT/plugins/scv/vendor/scv-core/core/scripts/release-tag-plan.sh"
cd "$REPO_ROOT" || exit 1

# --- read: the facts ------------------------------------------------------------------------
[[ -f "$TAG_PLAN" ]] || stop "the vendored Core has no core/scripts/release-tag-plan.sh"
command -v gh >/dev/null 2>&1 || stop "gh is required"
if [[ -n "$NOTES_ARG" && ! -f "$NOTES_ARG" ]]; then
  stop "the notes file does not exist: $NOTES_ARG"
fi
git fetch --quiet origin main || stop "could not fetch origin/main"
MAIN_SHA="$(git rev-parse FETCH_HEAD)"
HEAD_SHA="$(git rev-parse HEAD)"
git merge-base --is-ancestor "$HEAD_SHA" "$MAIN_SHA" \
  || stop "this commit (${HEAD_SHA:0:7}) is not on origin/main — releases go out from main only"

code=0
plan="$(bash "$TAG_PLAN" --version-file VERSION)" || code=$?

# --- decide ---------------------------------------------------------------------------------
make_tag=0
case "${code}:${plan}" in
  "0:tag v"*)
    TAG="${plan#tag }"
    make_tag=1
    ;;
  "1:refuse already-released v"*)
    TAG="${plan#refuse already-released }"
    if gh release view "$TAG" >/dev/null 2>&1; then
      echo "::notice::${TAG} is already released — nothing to tag or publish. Change VERSION on main to release again."
      echo "RESULT: already-released ${TAG}"
      exit 0
    fi
    git fetch --quiet origin "refs/tags/${TAG}:refs/tags/${TAG}" 2>/dev/null || true
    at="$(git rev-parse --quiet --verify "refs/tags/${TAG}^{commit}" || true)"
    if [[ -z "$at" ]] || ! git merge-base --is-ancestor "$at" "$MAIN_SHA"; then
      stop "${TAG} already exists on a commit that is not on main (${at:-unknown}) and has no release page — not publishing it"
    fi
    echo "::notice::${TAG} is already on main (${at:0:7}) but has no release page — keeping the tag and publishing the page."
    ;;
  *)
    stop "could not decide the tag (${plan:-no answer}, exit ${code}). VERSION must hold one version number."
    ;;
esac

VERSION_VALUE="${TAG#v}"
NOTES="$NOTES_ARG"
[[ -n "$NOTES" || ! -f "docs/releases/${VERSION_VALUE}.md" ]] || NOTES="docs/releases/${VERSION_VALUE}.md"
REPO_NAME="${GITHUB_REPOSITORY:-}"
REPO_NAME="${REPO_NAME#*/}"
[[ -n "$REPO_NAME" ]] || REPO_NAME="$(basename "$REPO_ROOT")"
TITLE="${REPO_NAME} ${TAG}"

# --- act: the tag, then the release page ----------------------------------------------------
if [[ $make_tag -eq 1 ]]; then
  # An annotated tag is a git object with an author, and a fresh runner has no identity.
  git -c user.name="github-actions[bot]" \
      -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
      tag -a "$TAG" -m "$TITLE" || stop "could not create ${TAG}"
  git push --quiet origin "refs/tags/${TAG}" || stop "could not push ${TAG}"
fi
if [[ -n "$NOTES" ]]; then
  gh release create "$TAG" --verify-tag --title "$TITLE" --notes-file "$NOTES" || stop "could not publish the release for ${TAG} — the tag exists; run the release again to finish it"
else
  gh release create "$TAG" --verify-tag --title "$TITLE" --generate-notes || stop "could not publish the release for ${TAG} — the tag exists; run the release again to finish it"
fi
echo "RESULT: published ${TAG}"
