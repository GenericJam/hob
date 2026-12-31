# Under Mix an app's folders are in the project

- Date: 2026-12-30
- Status: accepted

## Context

The author of an app often has it installed too. With the same name it has the same folder, so a
migration that is still being written, or a test that empties a table, could reach their own data.
The first version relied on `HOB_HOME` being set, and a `database:` in the app's config was
silently ignored.

## Decision

- Where Mix is running, except with `MIX_ENV=prod`, `Hob.Paths` gives `tmp/<env>/<app>/...` in the
  project. `HOB_HOME` still wins.
- What an app sets for its repo wins over `Hob.Storage.repo_config/2`, `:database` included.

## Consequences

- A new app needs no setting for this, and forgetting one can't hurt.
- To try the installed app's data in development, run with `MIX_ENV=prod`, or copy the data.
