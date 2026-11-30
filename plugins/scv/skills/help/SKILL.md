---
name: help
description: "Rewrite a request for the model that answers it, by that model's prompting guide. With no request, show a short SCV overview, the project diagnosis and one next step. Use when the user asks what SCV can do, what to do next, or invokes $scv:help."
---

# SCV Help

1. Read `../../references/codex-runtime.md` completely and apply it.
2. Read `../../vendor/scv-core/core/protocols/help.md` completely.
3. Execute the help protocol with the arguments from the user's request.
4. With a request: rewrite it as the protocol says and answer from the rewrite. With no request: relay
   the short overview, the project diagnosis and the one next step it recommends.
5. First-time setup belongs to `$scv:install`; do not set the project up from here.
