# macOS doesn't slow a hob app down when its windows are covered

- Date: 2026-12-30
- Status: accepted
- Source: #41, found in "Hob check" (#9)

## Context

When none of an app's windows can be seen, macOS gives the whole process less time (App Nap). A hob
app is one process: every Erlang process and timer in it slows down too. In a packaged app, one that
wakes up every second was 11 to 28 seconds late, several times in a few minutes. Nothing showed it
until a log was read.

## Decision

At start hob tells macOS that the app is doing something the user asked for
(`NSProcessInfo beginActivityWithOptions:reason:`, with
`NSActivityUserInitiatedAllowingIdleSystemSleep`), until the app ends. An app that has nothing to do
while nobody looks turns it off with `config :hob, app_nap: true`.

On by default, because a stalled VM looks like a fault in the app, or in a server it talks to.
Whoever wants App Nap knows that they do.

Two copies of a packaged app, hidden, side by side, macOS 27.2.1 on an M4 Pro:

| | App Nap allowed | Not allowed |
|---|---|---|
| Latest tick of a process that wakes up every second | 20.6 s late | 1.0 s late |
| Time of one core | 0.26 % | 0.49 % |
| Wake-ups per second | 4.2 | 7.6 |

Turned down:

- **`NSAppSleepDisabled` or `LSAppNapIsDisabled` in `Info.plist`.** Tried: neither changed anything.
- **The user default `NSAppSleepDisabled`.** It works, but writes a setting on the user's Mac.
- **Only while there is work.** hob can't know when a process or timer of the app matters.

## Consequences

- The Mac still goes to sleep by itself: the activity allows it, and `pmset -g assertions` showed
  nothing for the app. Timers stop then, as they do for every app.
- Covered windows still aren't drawn.
- The tests hold the setting, not what macOS does with it, which takes minutes with a packaged app.
  To check it: hide the app, and look at `ps -o pri= -p PID` after two minutes. 4 is App Nap.
