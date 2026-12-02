#!/usr/bin/env bash
# update.sh — read-only SCV Codex plugin version diagnostic.
#
# It also notices an install that still follows a channel branch. The dev · stage channels are
# gone: an install whose marketplace entry names one of those branches would never see a release
# again, so the diagnostic prints the commands that put it back on the official release
# (FALLBACK_STEP lines). It prints them; it never runs them — the user does.
#
# Sourcing this file defines the functions and runs nothing.

set -uo pipefail

# @pure
# The branch an install follows → what to do to return to the official release, one step per
# line (remove · add · install), or nothing when the install already follows it.
#   channel/dev → remove, add, install      '' → (nothing)      main → (nothing)
# Only a channel branch is sent back. Any other ref is someone's own choice and is left alone.
channel_fallback_plan() {
  case "${1:-}" in
    channel/*) printf '%s\n' remove add install ;;
  esac
  return 0
}

# @pure
# One fallback step → the Codex command that performs it.
#   <step> <marketplace name> <plugin name> <marketplace URL>
fallback_step_command() {
  case "${1:-}" in
    remove) printf 'codex plugin marketplace remove %s\n' "$2" ;;
    add) printf 'codex plugin marketplace add %s\n' "$4" ;;
    install) printf 'codex plugin add %s@%s\n' "$3" "$2" ;;
    *) return 1 ;;
  esac
}

# Reads the ref of [marketplaces.<name>] in the Codex config file. Prints nothing when the file,
# the section or the key is absent. Codex's plugin list does not carry the ref, so the config
# file is the only place it can be read from; it is read, never written.
installed_marketplace_ref() {
  local name="$1" config="${CODEX_HOME:-$HOME/.codex}/config.toml"
  [[ -f "$config" ]] || return 0
  awk -v sec="[marketplaces.$name]" '
    $0 == sec { in_sec = 1; next }
    /^\[/ { in_sec = 0 }
    in_sec && $1 == "ref" { v = $0; sub(/^[^=]*=[ \t]*"?/, "", v); sub(/"?[ \t]*$/, "", v); print v; exit }
  ' "$config"
}

json_string() {
  local key="$1" file="$2"
  grep -m1 "\"$key\"" "$file" 2>/dev/null \
    | sed -E "s/.*\"$key\":[[:space:]]*\"([^\"]+)\".*/\\1/"
}

[[ "${BASH_SOURCE[0]}" == "$0" ]] || return 0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PLUGIN_JSON="$PLUGIN_ROOT/.codex-plugin/plugin.json"

INSTALLED_VERSION="(not found)"
PLUGIN_NAME="(unknown)"
MARKETPLACE_NAME="${SCV_MARKETPLACE_NAME:-scv-codex}"
REPO=""

if [[ -f "$PLUGIN_JSON" ]]; then
  value="$(json_string version "$PLUGIN_JSON")"
  [[ -n "$value" ]] && INSTALLED_VERSION="$value"
  value="$(json_string name "$PLUGIN_JSON")"
  [[ -n "$value" ]] && PLUGIN_NAME="$value"
  value="$(json_string repository "$PLUGIN_JSON")"
  [[ -n "$value" ]] && REPO="$value"
  if [[ -z "$REPO" ]]; then
    value="$(json_string homepage "$PLUGIN_JSON")"
    [[ -n "$value" ]] && REPO="$value"
  fi
fi

# Prefer the marketplace recorded by the current Codex installation.
if command -v codex >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  detected="$(
    codex plugin list --json 2>/dev/null \
      | jq -r --arg name "$PLUGIN_NAME" '
          (.installed // [])
          | map(select(.name == $name))
          | first
          | .marketplaceName // empty
        ' 2>/dev/null
  )"
  [[ -n "$detected" ]] && MARKETPLACE_NAME="$detected"
fi

REPO="$(printf '%s' "$REPO" | sed -E 's|https?://github.com/||; s|\.git$||; s|/$||')"

echo "INSTALLED_VERSION: $INSTALLED_VERSION"
echo "MARKETPLACE_NAME: $MARKETPLACE_NAME"
echo "PLUGIN_NAME: $PLUGIN_NAME"

if [[ -z "$REPO" ]]; then
  echo "LATEST_VERSION: (unavailable — repository not parseable from plugin.json)"
  echo "UP_TO_DATE: unknown"
elif ! command -v gh >/dev/null 2>&1; then
  echo "LATEST_VERSION: (unavailable — gh CLI not installed; visit https://github.com/$REPO/releases)"
  echo "UP_TO_DATE: unknown"
else
  tag="$(gh release view --repo "$REPO" --json tagName -q '.tagName' 2>/dev/null | sed 's/^v//')"
  if [[ -z "$tag" ]]; then
    echo "LATEST_VERSION: (unavailable — no readable GitHub release; check gh auth status or https://github.com/$REPO/releases)"
    echo "UP_TO_DATE: unknown"
  else
    echo "LATEST_VERSION: $tag"
    if [[ "$INSTALLED_VERSION" == "$tag" ]]; then
      echo "UP_TO_DATE: yes"
    else
      echo "UP_TO_DATE: no"
    fi
  fi
fi

# An install on a channel branch is not skipped: say so and print the way back.
INSTALL_REF="$(installed_marketplace_ref "$MARKETPLACE_NAME")"
MARKETPLACE_URL="${SCV_MARKETPLACE_URL:-https://github.com/${REPO:-wookiya1364/scv-codex}.git}"
FALLBACK="$(channel_fallback_plan "$INSTALL_REF")"
echo "INSTALL_REF: ${INSTALL_REF:-(default)}"
if [[ -z "$FALLBACK" ]]; then
  echo "CHANNEL_FALLBACK: no"
else
  echo "CHANNEL_FALLBACK: yes"
  while IFS= read -r fallback_step; do
    echo "FALLBACK_STEP: $(fallback_step_command "$fallback_step" "$MARKETPLACE_NAME" "$PLUGIN_NAME" "$MARKETPLACE_URL")"
  done <<< "$FALLBACK"
fi

exit 0
