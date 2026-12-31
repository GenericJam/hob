# Database updates are rehearsed on a copy

- Date: 2026-12-30
- Status: accepted

## Context

Migrations run when an app starts, on machines we can't reach and with data we have never seen.
Ecto commits each migration by itself. If the second of two failed, the database was left between
two versions: the new version of the app failed again at every start, and the old one didn't know
the first migration. A copy was made before, but nobody could be expected to find it and put it
back by hand.

## Decision

- Pending migrations run on a copy of the database first, and on the database only if all of them
  succeed there.
- On the database they run in one transaction, also those with `@disable_ddl_transaction true`. The
  rehearsal can't foresee everything: the disk can fill up or the app be killed in between.
- That transaction is made with Ecto's SQL sandbox, committed at the end. It is the one part of
  Ecto that lets the migrator's processes share a connection, and a transaction.
- Foreign keys are off meanwhile and checked at the end, as SQLite advises. With them on, rebuilding
  a table deletes the rows that belong to it.
- An app opens whatever happens. `Hob.Storage.migrate/2` returns a problem with its text and the
  choices there are, for a window. Nothing is put back or put aside unless the person chooses it,
  and what is replaced is kept.
- An older app doesn't go on with a newer database. hob can't show that it is safe: a new column or
  a new meaning can be enough to damage the data. It offers the copy from before the update.

Turned down: putting the rehearsed copy in the place of the database. Another running copy of the
app may have saved something since, and may have the file open. Also turned down: putting the copy
back after a failure, for the same reason.

## Consequences

- Each migration runs twice. What one does outside the database happens twice, or once for an update
  that fails.
- An update needs room for one more copy of the database and takes a little over twice as long.
- `VACUUM` can't be part of a migration.
