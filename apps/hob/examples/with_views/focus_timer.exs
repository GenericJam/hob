# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/with_views/focus_timer.exs

Code.require_file("support/focus_timer.exs", __DIR__)

runtime = WithViews.FocusTimer.Runtime

children = [
  {WithViews.FocusTimer.App, name: runtime},
  {WithViews.FocusTimer.Ticker, runtime: runtime}
]

{:ok, _supervisor} = Supervisor.start_link(children, strategy: :one_for_one)

IO.puts("Focus Timer is running. Press Ctrl+C twice to exit.")
Hob.Dev.Reload.wait(runtime, files: [Path.join(__DIR__, "support/focus_timer.exs")])
