# Hob check

What only a person can tell about hob on a computer: how a real input method behaves, what
a screen reader says, how scrolling feels. The window lists the steps, each with a
"Worked" and a "Didn't" button, beside the fields, dialog and list to try them on. It
takes about ten minutes.

```bash
mix run apps/hob/examples/hob_check/run.exs
```

The answers, and every text the app received, go to `hob-check-<system>.txt` in the
folder it was started from, or to the file named as an argument. A run adds to the file
and never overwrites it. The file holds everything typed into the window.

The steps for each system are in `steps/<system>.exs`: a list of
`{id, title, what to do and what should happen}`. There are steps for macOS so far. For
another system, add `steps/windows.exs` or `steps/linux.exs`; nothing else has to change.

An agent can check the rest first, with `HOB_INSPECT=1` and `mix hob.inspect`.
