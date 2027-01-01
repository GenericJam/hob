defmodule Hob.Surface.OSProcessTest do
  # Not async: it has a TMPDIR of its own.
  use ExUnit.Case, async: false

  import Hob.TestSupport.OSProcesses

  alias Hob.Surface.OSProcess

  # Never run on Windows: it runs `sleep` and signals processes.
  @moduletag :unix
  @moduletag :tmp_dir

  test "a program whose owner ends right after the start ends too, before it has a group as well",
       %{tmp_dir: tmp} do
    tmp = quoted_tmp_dir(tmp)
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
    assert left(fn -> marked(mark) end, 100) == []
    # Nor a pipe, a file or a directory.
    assert left(fn -> File.ls!(tmp) end, 100) == []
  end

  test "a directory that was there already isn't used, and what is in it stays",
       %{tmp_dir: tmp} do
    tmp = quoted_tmp_dir(tmp)
    # Whatever the name is, there is one: this `mkdir` makes it a moment earlier.
    bin = Path.join(tmp, "bin")
    File.mkdir!(bin)
    mkdir = System.find_executable("mkdir")

    script =
      ~s(#!/bin/sh\nfor dir; do :; done\n#{mkdir} "$dir"; echo mine > "$dir/err"\nexec #{mkdir} "$@"\n)

    File.write!(Path.join(bin, "mkdir"), script)
    File.chmod!(Path.join(bin, "mkdir"), 0o755)
    put_env("PATH", bin <> ":" <> System.get_env("PATH"))

    assert {:error, {:guard_failed, 1}} = OSProcess.start(["true"])
    assert [dir] = File.ls!(tmp) -- ["bin"]
    assert File.read!(Path.join([tmp, dir, "err"])) == "mine\n"
  end

  # With a name that a shell script has to quote.
  defp quoted_tmp_dir(tmp) do
    dir = Path.join(tmp, ~s(it's "$HOME" *))
    File.mkdir!(dir)
    put_env("TMPDIR", dir)
    dir
  end

  defp put_env(name, value) do
    before = System.get_env(name)
    on_exit(fn -> if before, do: System.put_env(name, before), else: System.delete_env(name) end)
    System.put_env(name, value)
  end

  defp left(what, tries) do
    case what.() do
      [_ | _] when tries > 0 ->
        Process.sleep(50)
        left(what, tries - 1)

      left ->
        left
    end
  end

  defp marked(mark) do
    {lines, 0} = System.cmd("ps", ["-A", "-o", "pid=,args="])

    for line <- String.split(lines, "\n", trim: true), String.contains?(line, mark) do
      line |> String.split() |> hd()
    end
  end
end
