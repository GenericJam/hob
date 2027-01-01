# The Mac asks the windows before a log-out

- Date: 2026-12-31
- Status: accepted; built, and tried with the Apple events that macOS sends. A real log-out is still to
  be tried (hob#94)
- Source: hob#94. Carries out the Mac's half of `2026-12-31-quit-closes-no-window-before-all-agree.md`

## Decision

- **`applicationShouldTerminate:` is added to GPUI's delegate as the app starts,** from hob
  (`quitting.rs`), not in the copy of GPUI's Mac part. That copy stays close to the published one.
- **When the session ends, macOS waits** (`NSTerminateLater`) for up to 30 seconds. It gives up on the
  log-out itself after 45 and names the app that was in the way. After 30 hob says yes.
- **A Quit from the Dock or from a script is the Quit of a menu,** `{:hob_quit, :user}`. AppKit is told no
  at once, and the app ends by itself when all windows have agreed. The Apple event tells the two apart:
  only the end of the session has a reason (`why?`). So a user who quits has no 30 seconds after which
  the app ends unsaved.
- **When the VM halts while macOS waits, hob says yes then.** It waits in a loop that `stop:` doesn't end, and
  the halt would wait 5 seconds for it in vain. Everything in the app has stopped by then.
- **If `Hob.Windows` is dead, the Dock's Quit waits as a log-out does.** The next one is asked, and with
  none the app ends after the 30 seconds. Else an app whose windows are gone for good couldn't be quit.
- **While macOS waits, another quit is told no.** The first goes on, and its reply can't go to the second.
- **An app without `Hob.Windows` quits at once,** as before.

Turned down:

- Waiting for the Dock's Quit too. Every second reply would then need a time limit, and with
  `on_quit` a function AppKit would end a VM that the app wants to keep.

## Consequences

- The reply is sent from the main queue, never from within a call: a yes ends the process there.
- While macOS waits it runs the windows in another mode of its loop. Their processes
  answer as ever; whether the windows draw was not looked at.
- A script that quits the app is told that the quit was cancelled, also when the app ends a moment later.
  That is how Apple describes the reply; it was not tried.
