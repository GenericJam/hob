# Learning examples

Run these in order from the repository root:

```bash
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/01_hello_window.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/02_events.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/03_timer.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/04_form.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/05_windows.exs
```

Each shows one thing about `Hob.Window`, which is tried on Linux (X11) only:

1. **Hello window**: a window and what is in it.
2. **Events**: a click is a message, with the keys that were held.
3. **Timer**: a window is a process, so a timer's message comes to it like any other.
4. **Form**: a text field, a switch, Enter, and an error beside the field.
5. **Windows**: a window opens others by name, and one asks before it closes.

The windows are in `support/`, so that a test can open them with `Hob.Test` and without a screen.

The same kind of examples for `Hob.Application` and `Hob.View` are in [`with_views`](../with_views/README.md).
