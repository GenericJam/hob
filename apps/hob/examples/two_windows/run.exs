# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/two_windows/run.exs

Code.require_file("support/two_windows.exs", __DIR__)

alias Examples.TwoWindows.Busy
alias Examples.TwoWindows.Writing

{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Two windows")

{:ok, _id, _pid} = Hob.Windows.open(windows, :busy, Busy, %{}, title: "Busy", size: {420, 320})

{:ok, _id, _pid} =
  Hob.Windows.open(windows, :writing, Writing, %{}, title: "Writing", size: {560, 320})

IO.puts("Type into the window called Writing. Close it to end.")

# A window that is given up on after too many crashes is gone too.
Stream.repeatedly(fn -> Process.sleep(250) && Hob.Windows.whereis(windows, :writing) end)
|> Enum.find(&is_nil/1)
