# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/04_form.exs

Code.require_file("support/form.exs", __DIR__)

{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Profile")
{:ok, _id, _pid} = Hob.Windows.open(windows, :main, GettingStarted.Form)

IO.puts("Profile is open. Press Ctrl+C twice to end it.")
Process.sleep(:infinity)
