# Settings answer from memory when the database is busy

- Date: 2026-12-30
- Status: accepted

## Context

Settings are in the app's database, and SQLite has one writer at a time. While another copy of the
app updates the database, storing a setting blocked its caller for 5 seconds and then failed. The
caller is often a window: it stores its size when it is moved.

## Decision

`Hob.Settings` keeps all settings in memory. Every call still asks the database, and waits for it for
200 ms. After that it answers from memory, and so do all others until the database has answered.
What couldn't be saved is saved in the background, the last value for each key.

So `:ok` from `put/2` means that the value counts from now on in this copy of the app. `flush/0`
waits until it is in the database, and says why if it can't be. A failure is logged once.

Until the table has been read once, reading raises. Memory is empty then, and an app that takes "not
there" for an answer, adds something and stores the result writes over what was there. `loaded?/0`
tells, for the window that opens because the database can't be used. So a question before the first
reading waits for up to 5 seconds, also when a `put/2` before it has gone on after 200 ms.

The repo has 2 connections, where mob has 1. With one, a setting waiting to be saved would keep the
rest of the app from reading.

Turned down: settings that are read from the database once and then only from memory. Two copies of
an app would undo each other's changes to a list such as the recent files, and Ecto's sandbox
couldn't keep one test's settings from the next.

## Consequences

- A setting stored just before the power goes can be lost even though `put/2` returned `:ok`.
- An app calls `flush/0` in `prep_stop/1`, because its repo stops before hob does.
- A setting isn't part of the transaction it is stored in.
