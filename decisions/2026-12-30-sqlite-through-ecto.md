# SQLite through Ecto

- Date: 2026-12-30
- Status: accepted; built (`Hob.Storage`, `Hob.Settings`, `Hob.WindowPlacement`). Nothing native
  places a window with it yet, and `mix hob.new` isn't released
- Source: GenericJam/gpui#150, "Decided" 12

## Context

GPUI for Elixir has no storage at all today. mob's apps come with SQLite through Ecto, and
mob keeps small settings apart from it, in a DETS file (`Mob.State`).

A desktop app differs from a phone app in one way that matters here: it can be started
twice.

## Decision

Every new app comes with SQLite through Ecto, as in mob:

- a repo, with migrations run at start;
- the database in the system's folder for app data,
  `:filename.basedir(:user_data, app)`;
- hob itself uses the app's repo, and works without one.

Three things go further than mob:

- **Settings live in SQLite too,** where mob keeps them in DETS. Two running copies of an app
  can't safely share a DETS file.
- **hob remembers window size and position** in the same database.
- **A copy of the database is kept before each migration,** since there is no store to roll a
  bad update back from.

Turned down: DETS for settings, for the reason above.

## Consequences

- An app author has somewhere to keep data from the first day, with the same tools as in mob.
- An app without a repo must still start and run, so whatever hob keeps in the database has
  to be optional.
- Settings in SQLite are a deliberate difference from mob. Code copied from `Mob.State` can't
  be used as it is.
- The generator, `mix hob.new`, creates the repo (roadmap step 6).
