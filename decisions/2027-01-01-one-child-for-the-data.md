# One child for the data and all that needs it

- Date: 2027-01-01
- Status: accepted; built in `Hob.Storage.Start` and `Hob.Storage.Window`
- Source: hob#141, and the review of the template of hob_new#6

## Decision

- **An app writes one child:** `{Hob.Storage, repo:, windows:, then:}`. Before, each app had some 150 lines for
  this, and the review of ours found two faults in them: a choice was cut off ten seconds after its window was
  closed, and a crash of `Hob.Windows` during a choice ended the app.
- **What needs the data stands in `then:`,** and isn't started without it. `open:` of the app's windows needs no
  condition. While there is a problem the same windows module runs with only the problem's window, and is
  stopped before `then:` starts. So a restart always opens the right windows.
- **One process knows how far things are,** and runs the choice in a task linked to it. The window only shows what
  that process tells it, so the window and `Hob.Windows` can crash, and two clicks are one.
- **A window closed during a choice stays until it is done,** says so, also to a screen reader, and then quits the
  app. Nothing runs on unseen, and nothing is cut off.
- **When the system ends the app, a choice is cut off.** It can't be finished then, because hob starts applications
  for it, which Erlang refuses while it stops. `Hob.Storage` is made for that: the next start finishes the
  replacement or finds the old data.
- **A child that crashes is started again alone** (`:one_for_one`). If the repo does, the windows go on with what
  somebody has typed, and a query fails for a moment.
- **One function changes all the words,** `texts:`, from a `Problem` to a `Problem`. Those of the window itself are in
  its field `words`, and one that the app leaves out stays English.
- **The last settings are saved after the windows end and before the repo does.**

Turned down:

- `repo:` as an option of `Hob.Windows`. Windows needn't know what data is.
- A function in `open:` that looks at the data. Each restart would have to ask again.
- Disabled buttons while a choice runs. hob's own `<button>` can't be disabled, and `hob` can't depend on the
  controls. The words take the buttons' place.

## Consequences

- Options that both sets of windows need belong in the app's config for its windows module.
- One of `then:` that can't start is no problem with the data: the app doesn't start, and says why.
- The copy button is a control of `hob_components`, found as the app runs. The tests of `hob_native` cover it; those
  of `hob` can't.
- An update that takes longer than a second is shown by the same window, as a `Problem` of the kind `:updating`: one
  place for the words, and one process that knows how far things are (hob#161). It has steps and no bar, since one
  migration can take as long as all the others. It stays for at least half a second, so that it doesn't flash by.
