# $scv:update

Check the installed SCV Codex plugin version against the latest GitHub release
and guide a marketplace refresh. This workflow is read-only.

## Language

Use `scv/scv_settings.json` `SCV_LANG`, then the user's latest message language, then
English. Keep command names, versions, and paths unchanged.

## Protocol

### Step 1 — Run the diagnostic

```bash
bash "${SCV_PLUGIN_ROOT}/adapter/scripts/update.sh"
```

Parse:

- `INSTALLED_VERSION`
- `MARKETPLACE_NAME`
- `PLUGIN_NAME`
- `LATEST_VERSION`
- `UP_TO_DATE`
- `INSTALL_REF`
- `CHANNEL_FALLBACK`
- `FALLBACK_STEP` (zero or more lines, in order)

### Step 2 — Report

| `UP_TO_DATE` | Action |
|---|---|
| `yes` | Report the installed version and stop. |
| `no` | Report installed → latest, then show Step 3. |
| `unknown` | Surface the exact diagnostic reason. Ask whether the user still wants the manual refresh commands. |

These reports name versions on purpose (the user acts on them); where that differs from the always-on plain-language text, the resolution order in `scv/SCV.md` Top-level rules applies.

`CHANNEL_FALLBACK: yes` comes first, whatever `UP_TO_DATE` says. The install
follows a branch that no longer gets releases (`INSTALL_REF` — one of the
removed dev · stage channels). Tell the user so in one sentence, then show the
`FALLBACK_STEP` commands in the printed order instead of the two commands of
Step 3. They put the install back on the official release. The rest of Step 3
applies unchanged: do not run them yourself, and a new session is needed after.

### Step 3 — Guide the Codex refresh

Substitute the parsed names:

```bash
codex plugin marketplace upgrade <MARKETPLACE_NAME>
codex plugin add <PLUGIN_NAME>@<MARKETPLACE_NAME>
```

Do not run these commands automatically. They change Codex's installed plugin
state and require explicit user authorization.

After reinstalling, tell the user to start a new Codex chat or CLI session.
Installed skills and plugin tools are loaded at the new-session boundary.

### Step 4 — Project template sync

Updating the plugin does not modify the current project's `scv/` directory —
and the user does not have to. In the new session, the first Core-scripted
action compares the project's stamped template against the payload's and
refreshes the workflow docs when they differ, reporting what it did. Tell the
user that, not to run a sync. `$scv:sync` stays the by-hand re-run and the
interactive path for pre-2.x projects, which the automatic refresh skips.

## Never

- Modify project files from this workflow.
- Claim an update succeeded before the user reports the marketplace commands
  completed or a fresh session verifies the version.
- Hide release lookup or authentication failures.
