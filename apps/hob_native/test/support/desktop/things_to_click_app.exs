# Every window of `things_to_click.exs`, "1" and so on, for the tests that start them in an OS process
# of their own.

Code.require_file("things_to_click.exs", __DIR__)
alias Hob.TestSupport.ThingsToClick

{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI)

for {args, number} <- Enum.with_index(ThingsToClick.all(), 1) do
  name = Integer.to_string(number)

  {:ok, _id, _pid} =
    Hob.Windows.open(windows, name, ThingsToClick, args, title: name, size: {500, 400})
end

Process.sleep(:infinity)
