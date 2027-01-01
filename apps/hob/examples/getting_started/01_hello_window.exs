# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/01_hello_window.exs

Code.require_file("support/hello_window.exs", __DIR__)

{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Hello")
{:ok, _id, _pid} = Hob.Windows.open(windows, :main, GettingStarted.HelloWindow)

IO.puts("Hello is open. Press Ctrl+C twice to end it.")
Process.sleep(:infinity)
