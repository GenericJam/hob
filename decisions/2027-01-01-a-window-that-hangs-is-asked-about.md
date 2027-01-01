# A window that hangs: the user is asked, and hob does nothing by itself

- Date: 2027-01-01
- Status: accepted; built in `Hob.Windows` and `hob_native`
- Source: hob#67, row 12 of hob#62

## Context

A window's process decides whether its window closes. One that hangs couldn't be closed at all. From outside
a process that hangs looks like one that runs a long query.

## Decision

- **Only after the user has clicked the close button,** and 5 seconds later (the `:close_timeout`), the user is
  asked: "Notes isn't responding", with Wait and Close. Nothing is closed or killed for being slow.
- **The question goes away if the window answers.** A long query is then a close that came late.
- **Close kills the process, without `terminate/2`.** That would need the process that hangs. The question
  says that what isn't saved is lost.
- **hob draws the question itself, over the window,** and not as a dialog of the system. GPUI can't take one
  of those back once it is there, and on Linux there is none. It is drawn by the thread that draws, so
  nothing in it needs the window's process, and it works in a build without the component library.
- **Wait has the focus at first,** and a key that was held before answers nothing: the user may just be typing.
- **`Hob.Windows` keeps the time.** The native side tells it of each click on a close button, before the window
  can hear of it. So a window that answers at once is never asked about afterwards.
- **`close/3` and Quit ask nobody.** They have their own time limits, and say `{:error, :timeout}` or end the quit.

## Consequences

- A window that is minimized shows the question when it is brought back.
- The texts are English, like the other texts of hob.
- `mix hob.inspect os_a11y` has the question, and `windows` says `not_responding: true`. `aria_snapshot` shows
  the window's own tree, and so not the question.
