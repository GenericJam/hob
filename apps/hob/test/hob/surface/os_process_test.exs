defmodule Hob.Surface.OSProcessTest do
  use ExUnit.Case, async: true

  import Hob.TestSupport.OSProcesses

  alias Hob.Surface.OSProcess

  # Never run on Windows: it runs `sleep` and signals processes.
  @moduletag :unix

  test "a program whose owner ends right after the start ends too, before it has a group as well" do
    # An argument nobody else has: these processes are ours.
    mark = "1000.#{System.os_time(:nanosecond)}"

    1..400
    |> Task.async_stream(
      fn _ ->
        {owner, monitor} = spawn_monitor(fn -> {:ok, _os} = OSProcess.start(["sleep", mark]) end)
        assert_receive {:DOWN, ^monitor, :process, ^owner, :normal}, 40_000
      end,
      max_concurrency: 8,
      timeout: 60_000
    )
    |> Stream.run()

    on_exit(fn -> for os_pid <- marked(mark), do: signal(os_pid, "KILL") end)
    assert left(mark, 100) == []
  end

  defp left(mark, tries) do
    case marked(mark) do
      [_ | _] when tries > 0 ->
        Process.sleep(50)
        left(mark, tries - 1)

      os_pids ->
        os_pids
    end
  end

  defp marked(mark) do
    {lines, 0} = System.cmd("ps", ["-A", "-o", "pid=,args="])

    for line <- String.split(lines, "\n", trim: true), String.contains?(line, mark) do
      line |> String.split() |> hd()
    end
  end
end
