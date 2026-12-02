#!/usr/bin/env bash
# test-update.sh — the channel feature is gone, and an install that still follows a channel branch
# is sent back to the official release by $scv:update (not skipped).
#
# Three parts:
#   1. the channel skill, script, protocol, test and workflow no longer exist;
#   2. the pure function channel_fallback_plan (branch the install follows → steps, or nothing);
#   3. update.sh end to end against a fake codex and a fake gh — it reads, prints the steps for the
#      user, and changes nothing itself (the Codex update stays a read-only diagnostic).
#
# Run: bash plugins/scv/tests/test-update.sh
set -uo pipefail

PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$PLUGIN_ROOT/../.." && pwd)"
U="$PLUGIN_ROOT/adapter/scripts/update.sh"
PASS=0; FAIL=0
ok()   { echo "  ✓ $1"; PASS=$((PASS + 1)); }
fail() { echo "  ✖ FAIL: $1"; FAIL=$((FAIL + 1)); }

echo "── the channel feature is gone ──"
for gone in \
  plugins/scv/skills/channel \
  plugins/scv/adapter/scripts/channel.sh \
  plugins/scv/adapter/protocols/channel.md \
  plugins/scv/tests/test-channel-engine.sh \
  .github/workflows/channel-sync.yml; do
  if [[ -e "$REPO_ROOT/$gone" ]]; then fail "still there: $gone"; else ok "absent: $gone"; fi
done

echo "── channel_fallback_plan (pure) ──"
if ! grep -q '^channel_fallback_plan()' "$U" 2>/dev/null; then
  fail "update.sh does not define channel_fallback_plan"
else
  # Sourcing must expose the functions only — no output, no diagnostic run.
  sourced="$(bash -c 'source "$1"; echo "after-source"' _ "$U" 2>&1)"
  [[ "$sourced" == "after-source" ]] && ok "sourcing update.sh runs nothing" || fail "sourcing update.sh printed: $sourced"

  plan() { bash -c 'source "$1"; channel_fallback_plan "$2"' _ "$U" "$1"; }
  want=$'remove\nadd\ninstall'
  for ref in channel/dev channel/stage; do
    got="$(plan "$ref")"; rc=$?
    [[ $rc -eq 0 && "$got" == "$want" ]] && ok "$ref → remove · add · install" || fail "$ref → rc=$rc [$got]"
  done
  for ref in '' main v1.2.3-codex.1 my/own-branch channel; do
    got="$(plan "$ref")"; rc=$?
    [[ $rc -eq 0 && -z "$got" ]] && ok "'${ref}' → nothing to do" || fail "'${ref}' → rc=$rc [$got]"
  done
  [[ "$(plan channel/dev)" == "$(plan channel/dev)" ]] && ok "same input, same output" || fail "two calls differ"
fi

echo "── update.sh against a fake codex and gh ──"
command -v jq >/dev/null 2>&1 || { echo "jq is required for this part" >&2; exit 1; }
W="$(mktemp -d "${TMPDIR:-/tmp}/scv-codex-update-test.XXXXXX")"; trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/home"
cat > "$W/bin/codex" <<'FC'
#!/usr/bin/env bash
echo "$*" >> "$FC_DIR/calls"
case "$*" in
  "plugin list --json")
    echo '{"installed":[{"name":"scv","marketplaceName":"scv-codex","version":"'"$(cat "$FC_DIR/ver")"'","installed":true}]}' ;;
  *) exit 8 ;;
esac
FC
cat > "$W/bin/gh" <<'FG'
#!/usr/bin/env bash
case "$*" in
  "release view --repo "*) echo "v$(cat "$FC_DIR/ver")" ;;
  *) exit 8 ;;
esac
FG
chmod +x "$W/bin/codex" "$W/bin/gh"

run() {  # <config.toml body or '-' for no file> → update.sh output
  rm -rf "$W/fc" "$W/home"; mkdir -p "$W/fc" "$W/home"; : > "$W/fc/calls"
  tr -d '[:space:]' < "$PLUGIN_ROOT/VERSION" > "$W/fc/ver"
  [[ "$1" == - ]] || printf '%s\n' "$1" > "$W/home/config.toml"
  FC_DIR="$W/fc" CODEX_HOME="$W/home" PATH="$W/bin:$PATH" bash "$U" 2>&1
}
steps() { printf '%s\n' "$1" | sed -n 's/^FALLBACK_STEP: //p'; }
URL=https://github.com/wookiya1364/scv-codex.git

OUT="$(run $'[marketplaces.scv-codex]\nsource_type = "git"\nsource = "x"\nref = "channel/dev"')"; rc=$?
[[ $rc -eq 0 ]] && ok "channel install: exit 0" || fail "channel install: exit $rc"
[[ "$OUT" == *"INSTALL_REF: channel/dev"* && "$OUT" == *"CHANNEL_FALLBACK: yes"* ]] \
  && ok "channel install is reported, not skipped" || fail "channel install not reported: $OUT"
want="codex plugin marketplace remove scv-codex
codex plugin marketplace add $URL
codex plugin add scv@scv-codex"
[[ "$(steps "$OUT")" == "$want" ]] && ok "three steps back to the official release, in order" || fail "steps: $(steps "$OUT")"
for key in INSTALLED_VERSION MARKETPLACE_NAME PLUGIN_NAME LATEST_VERSION UP_TO_DATE; do
  printf '%s\n' "$OUT" | grep -q "^$key: " || fail "the diagnostic lost its $key line"
done
[[ "$(grep -v '^plugin list --json$' "$W/fc/calls" | grep -c .)" -eq 0 ]] \
  && ok "update.sh changed nothing (only read the plugin list)" || fail "update.sh ran: $(tr '\n' '|' < "$W/fc/calls")"

OUT="$(run $'[marketplaces.other]\nref = "channel/dev"\n\n[marketplaces.scv-codex]\nsource_type = "git"\nsource = "x"')"; rc=$?
[[ $rc -eq 0 && "$OUT" == *"INSTALL_REF: (default)"* && "$OUT" == *"CHANNEL_FALLBACK: no"* && -z "$(steps "$OUT")" ]] \
  && ok "official install: nothing to do" || fail "official install: rc=$rc $OUT"
[[ "$OUT" == *"UP_TO_DATE: yes"* ]] && ok "official install keeps the version comparison" || fail "version comparison: $OUT"

OUT="$(run -)"; rc=$?
[[ $rc -eq 0 && "$OUT" == *"CHANNEL_FALLBACK: no"* && -z "$(steps "$OUT")" ]] \
  && ok "no Codex config file: nothing to do" || fail "no config: rc=$rc $OUT"

echo "── the protocol tells the user ──"
P="$PLUGIN_ROOT/adapter/protocols/update.md"
grep -q 'CHANNEL_FALLBACK' "$P" && grep -q 'FALLBACK_STEP' "$P" \
  && ok "update protocol reads the fallback lines" || fail "update protocol does not mention the fallback lines"

echo; echo "test-update: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
