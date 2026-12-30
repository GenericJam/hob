# Property tests from the start, and one quality gate

- Date: 2026-12-30
- Status: accepted
- Source: the working conventions for hob, hob_dev and hob_new; mob's `mix.exs`, `.credo.exs`
  and `AGENTS.md`

## Context

hob is three repos: `hob`, `hob_dev` and `hob_new`. The mob repos already have a set of
checks, and the rule is to do what mob does.

mob's dependencies and tests have no property tests. hob has code that parses, validates,
encodes, orders or keeps history, where a few chosen examples can miss cases.

## Decision

**Property tests from the start,** with `stream_data`:

- Anything that parses, validates, encodes, orders or keeps history gets at least one
  `property`, next to the example tests in the same file.
- The name states the invariant. Generators for shared shapes live in `test/support/`.
- A failure a property finds is kept as an ordinary example test too.

**The tools from mob:**

- `credo --strict`, with `ex_slop` (patterns typical of generated Elixir, such as blanket
  rescues and narrating docs) and the `jump_credo_checks`;
- `ex_dna`, which finds duplicated code, as in mob_dev;
- `reach`, which in hob's own gate checks architecture and code smells;
- `mix_audit`, which looks for known vulnerabilities in `mix.lock`.

**One command, `mix ci`,** is the gate, locally and in CI: compile with warnings as errors,
format, credo, ex_dna and the tests. hob's own also covers its Rust code and runs
`reach.check`. CI also runs `mix do app.start + deps.audit`.

Turned down: `mix_unused`, which mob has. Version 0.4.1 crashes on OTP 28 and later.

## Consequences

- `ex_slop` is a credo plugin. Listed under the enabled checks it is silently ignored, as mob
  found out, so it belongs under `plugins`.
- `mix deps.audit` fails when run alone, because `yaml_elixir` isn't started. Hence the
  `app.start` in front.
- Unused functions aren't caught until `mix_unused` works again or something replaces it.
