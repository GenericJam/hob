# A database is replaced only when nobody uses it

- Date: 2026-12-30
- Status: accepted

## Context

A person can choose to put a copy in the place of the database. An app can run twice, and the second
one can be another version that is content with the database and saves to it at that moment. A file
that is replaced while it is open goes on taking what is written to it, answers with success, and is
gone when the program ends. In a test 142 of 150 rows were lost like that.

SQLite's own locks on the database can't prevent it. They are taken when the database is used, and
the app opens its repo some time after hob has looked at the database. On Linux and macOS they are
also lost when the same process opens and closes the file in any other way, such as to copy it.

## Decision

- Each copy of the app holds a shared lock on `app.db.migrate.lock` from before its first look at the
  database until it ends. Updating takes a stronger one that lets others go on. Replacing takes one
  that nobody else may hold any part of.
- Inside that lock hob looks again whether the problem the person saw is still there.
- The old file is moved to `backups`, never copied and deleted. A program that isn't hob and still has
  it open goes on with a file that is kept.
- The new file is complete, under the name `app.db.new`, before the old one is moved. If the app is
  killed between the two moves, the next start does the second.

Turned down: writing the copy's contents into the existing file. A crash would leave a damaged one.

## Consequences

- While one copy of the app runs, another can't put a copy back. It says so after 10 seconds.
- A copy of the app that hangs keeps the lock until it is ended.
- `app.db.migrate.lock` must never be deleted while the app runs.
