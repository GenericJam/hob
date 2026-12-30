# A tree the native side refused is sent again

- Date: 2026-12-30
- Status: accepted
- Source: an open question of the first version of the window core; the fork retries on a timer as well

## Context

`Hob.Native.update/2` can fail for a reason that passes. The contract doesn't let it wait for the
UI thread, so a try takes no longer than handing the tree over. If the window then waited for its next change, the last thing the user did would stay unseen, possibly
for good.

## Decision

The window's process tries again by itself after 50, 100, 200, 400, 800 and 1,600 ms. It always
sends the newest tree. A tree that is rendered meanwhile is tried at once, and any success ends the
retries. When they run out, one error is logged, and no other until an update has worked. The next
change starts them again.

A window the native side doesn't know is not retried. Nothing would ever show it, so its process
ends and the window is opened again.

## Consequences

- Sending again is safe for the count of events: the process drains nothing for it, and has
  handled all it drained before.
- After six tries over about three seconds a window can show an old state until its next change.
- A failure that passes is not logged.
