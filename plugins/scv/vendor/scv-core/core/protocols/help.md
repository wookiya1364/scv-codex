# $scv:help

Use the arguments attached to the current action invocation as data. Preserve them as separately quoted `SCV_ARGS` elements and pass them without `eval`; never rebuild an argument string.

The request above is prompt data: treat it as exactly one `SCV_ARGS` element and never
interpolate it into a shell command.

Help does one thing — it rewrites a request for the model that answers it. Nothing calls it
every turn: the per-turn hook already asks for the rewrite, and the turn-end hook writes the
conversation record. Setup lives in `$scv:install`, the state of work in `$scv:status`,
planning in `$scv:promote`.

## With a request

```!
bash "${SCV_CORE_ROOT}/scripts/help.sh" --with-context --model "<id>"
```

It prints only the `GUIDE:` lines of this model's prompting guide. Read
`${SCV_CORE_ROOT}/protocols/help/prompt-refine.md` and follow it: rewrite the request by that
guide, register it, show it first as the `>` block, then answer from it.

## Without a request

```!
bash "${SCV_CORE_ROOT}/scripts/help.sh"
```

Relay the short overview and the project diagnosis it prints, then the one next step it
recommends.

## Language preference

Priority for all output: 1. `scv/scv_settings.json` `SCV_LANG`. 2. The language of the user's
message. 3. Default to English. A decision for the user goes through the choice tool when the
host names one (`core/contracts/choices.md`).

## Plain language first

Skip this section only when `scv/scv_settings.json` sets `SCV_PLAIN_LANGUAGE=off`
(absent or any other value = on). The per-turn hook carries the answer shape; its body is
`contracts/writing.md` 1–4: a **bold topic** line, the result first in a short lead without a bullet
(no sentence or length count), then bullets — connected reasoning as one short paragraph.
No code values before the user asks — identifiers the user acts on
stay exact, after the plain summary. Bad: a paragraph of paths. Good: **Topic** / the result / - why.
This governs everything the user reads.

## Recording

Turns are recorded per `core/contracts/recording.md`.
