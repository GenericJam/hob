# Examples with views

Small apps of `Hob.Application` and `Hob.View`, the older way to make windows:

```bash
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/with_views/hello_window.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/with_views/focus_timer.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/with_views/controlled_form.exs
```

- **Hello window**: a view, an application and its supervisor.
- **Focus timer**: a supervised `GenServer` sends messages to the view.
- **Controlled form**: values and their validation stay in Elixir.

With `mix hob.dev` instead of `mix run` a change to a file in `support/` shows in the open window.
