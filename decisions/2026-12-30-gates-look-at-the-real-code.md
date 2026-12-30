# The gates look at the real code, with a baseline for what they found

- Date: 2026-12-30
- Status: accepted
- Source: `mix ci` passing with "98 files" from Credo and "0 files" from ExDNA

## Context

The code is in `apps/*/lib`, `codegen/` and `dev/`. Credo was pointed at `lib/`, `test/` and
`codegen/`, ExDNA at `lib/`, which doesn't exist, the formatter left out 148 of 614 files, and
Reach left out `codegen/` and `dev/`. All of them pass when they are given nothing to read.

Pointed at the real code, Credo with mob's Jump checks had 240 findings, 68 of them long,
deeply nested or many-assertion functions and tests that work and are covered. The rename from
`GPUI.*` to `Hob.*` comes next.

## Decision

- Every gate names its files as globs that match files, and `mix ci.sources`, the first step of
  `mix ci`, fails when one of them matches none. A glob for `apps/*` has to match in each app.
- **Long functions keep their shape for now.** The files with a function over Credo's limit for
  complexity or nesting, or a test with 20 or more assertions, are listed by name at the top of
  `.credo.exs`. The limits stay at their defaults, so every other file, and every new one, is
  held to them. The lists only get shorter.
- **A check that is wrong about a file says so in the configuration,** beside the reason:
  `VacuousTest` doesn't count a sigil or `inspect/1` as a call, for example. The tests aren't
  bent to please it.
- ExDNA's budget is 0 clones. Generated files and alias lines don't count.
- Reach's rule against `String.to_atom/1` is turned off, file by file, in the code generator,
  which makes names from our own schema and Rust sources at build time. Its other rules apply there.

Turned down: raising the limits for everyone, which would let new code grow to the size of the
worst function here (complexity 32); and refactoring them all first, which would make the rename
hard to review.

## Consequences

- A listed file isn't checked for that one rule at all, so a new long function in it goes
  unnoticed. That is the price of listing files rather than functions.
- The rename has to change the paths in `.credo.exs`, `.ex_dna.exs` and `.reach.exs` too.
  `mix ci.sources` fails for a pattern that no longer matches; a stale name on one of the lists
  shows up as a finding.
- A new top-level directory of Elixir code has to be added to four files: `.formatter.exs`,
  `.credo.exs`, `.ex_dna.exs` and `.reach.exs`. Nothing notices if it isn't.
- `Credo.Check.Readability.Specs`, which mob has on for `lib`, isn't on here. It would add 232
  findings.
