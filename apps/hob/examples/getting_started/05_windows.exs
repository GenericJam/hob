# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/05_windows.exs

Code.require_file("support/windows.exs", __DIR__)

{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Notes")
{:ok, _id, _pid} = Hob.Windows.open(windows, :main, GettingStarted.Windows.Main)

IO.puts("Notes is open. Press Ctrl+C twice to end it.")
Process.sleep(:infinity)
