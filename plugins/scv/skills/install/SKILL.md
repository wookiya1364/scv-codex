---
name: install
description: "Set SCV up in this project in one run: workflow files, settings, language, tool check. Use when SCV is not set up here yet, the user asks to set it up, or invokes $scv:install."
---

# SCV Install

1. Read `../../references/codex-runtime.md` completely and apply it.
2. Read `../../vendor/scv-core/core/protocols/install.md` completely.
3. Run the install protocol with the safely parsed argument: nothing, or the language the user named.
4. Relay the end report as the protocol says: what was set up, what was already there, and any tool
   that is missing. A second run changes nothing; say so.
5. Never overwrite a file that is already in the project, and never change a setting the user did not ask for.
