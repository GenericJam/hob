# An answer is for the process that asked

- Date: 2027-01-01
- Status: accepted (GenericJam/hob#197)
- Adds to: `2026-12-30-a-native-event-queue-per-window.md`

## Context

After a crash a window's next process hears nothing until its first picture is on the screen: a click was meant
for the picture before. That held for answers too. If the new process opened a dialog for files and the
answer was there before the picture, it was lost without a word. Seen once on GitHub, and here in two
of four crashes in a row once the process asked at once.

## Decision

- **An answer goes to the process that asked, if it has the window**, whatever is drawn
  (`EventQueue::push_answer`). Otherwise to nobody.
- **Whether it has the window and the queueing are one step** under the queue's lock. Before, the process could
  change in between.
- **Clicks stay as they were.**

Read on the way, and sound: no wake-up is lost when the process changes. That the queue was empty and the
notice belong to one step under the lock, `keep` empties the queue, and the next process starts with an empty
one.

## Consequences

- Whatever else a process asks for and is answered by an event has to use `push_answer`.
- `focus_missed` doesn't. It is only a warning in development, and a lost one costs nothing.
- Not closed: a process killed in the middle of taking its events could still empty the queue after the next one
  has the window and is drawn. Never seen; it would have to last longer than drawing a frame.
