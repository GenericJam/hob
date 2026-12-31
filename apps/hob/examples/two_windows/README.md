# Two windows

The first example on hob's new core, where every window has a process of its own
([`guides/concepts/processes.md`](../../guides/concepts/processes.md)). The other examples use
`Hob.Application` and one process for all windows.

```bash
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/two_windows/run.exs
```

**Writing** has a text field and a counter that goes up 20 times a second. **Busy** updates itself
in a tight loop, as often as it can.

What to try:

- Type fast. The Busy window doesn't get in the way.
- Click "Take 300 ms over each edit" and type fast again. The field shows every letter at once.
  "Handled" is what the window's process has got to: it falls behind and catches up later, and the
  field doesn't jump. The counter waits as well, because it is in the same process. The Busy window
  goes on.
- Click "Crash this window". It is opened again, and empty: its text was only in its assigns.
- Close it. That ends the example.
