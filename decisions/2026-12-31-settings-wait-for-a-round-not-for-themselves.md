# How long settings wait goes by the round, not by the caller

- Date: 2026-12-31
- Status: accepted. Adds to `2026-12-30-settings-are-saved-in-the-background.md`, which stays as it is.

## Context

`Hob.Settings` waits for the database for 200 ms and then answers from memory. Before the first reading
memory is empty, and a question waits up to 5 seconds. How long someone had waited was kept per caller,
and that was repaired three times: a `put/2` that went on after 200 ms took the 5 seconds from the next
question; a value stored while somebody waited for it made 5 seconds count as 200 ms; and an error that
took long to come made each question wait for the next error.

## Decision

Everything that uses the database does so in a round, one at a time. The rule goes by the round:

- Nobody waits for a round that is older than 200 ms if memory has the answer, or older than 5 seconds if
  it doesn't.
- Once a round has taken 5 seconds, or has failed after more than 200 ms, every answer comes at once until
  a round has succeeded. One is tried each second.
- A round that fails sooner changes nothing. The next caller asks again. In Ecto's sandbox a question
  between two tests fails at once, and the next test must not get the last one's settings from memory.
- `flush/0` waits for the end of a round, however long that takes.

So before the first reading all callers together wait 5 seconds at most for a database that doesn't answer.
A value deleted before the first reading is known to be missing, as one stored is known.

It is in one place in `settings.ex`, "How long callers wait". `settings_waiting_test.exs` checks it with
random calls and a database that answers at once, late, never or with an error, on a clock of its own.
For that, `start_link/1` takes the function that starts timers.

Turned down: keeping each caller's own patience with it. It repairs the second fault and leaves the rule in
three places.

## Consequences

- Who asks when a round has been running for 150 ms waits 50 ms for it.
- A caller can need the rest of one round and the whole next one, so at worst just under 400 ms.
- After a slow error an app can hear for about a second that the settings aren't loaded, though the
  database works again.
