# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/02_events.exs

Code.require_file("support/events.exs", __DIR__)

{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Events")
{:ok, _id, _pid} = Hob.Windows.open(windows, :main, GettingStarted.Events)

IO.puts("Events is open. Press Ctrl+C twice to end it.")
Process.sleep(:infinity)
