# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/03_timer.exs

Code.require_file("support/timer.exs", __DIR__)

{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Timer")
{:ok, _id, _pid} = Hob.Windows.open(windows, :main, GettingStarted.Timer)

IO.puts("Timer is open. Press Ctrl+C twice to end it.")
Process.sleep(:infinity)
