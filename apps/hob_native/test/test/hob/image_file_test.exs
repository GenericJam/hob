defmodule Hob.ImageFileTest do
  use ExUnit.Case, async: true

  @moduletag :tmp_dir
  @moduletag :capture_log

  # Erlang does most file operations in one process. While that waits for a file that doesn't
  # answer, no other process of the app can read or write anything.
  if match?({:win32, _}, :os.type()), do: @tag(skip: "needs a named pipe")

  test "a file that doesn't answer stops nobody else's file access", %{tmp_dir: tmp_dir} do
    pipe = Path.join(tmp_dir, "picture.png")
    {_, 0} = System.cmd("mkfifo", [pipe])

    # Ends the wait, also if the test fails. Started now: later nothing could be started.
    writer =
      Port.open({:spawn_executable, System.find_executable("sh")},
        args: ["-c", "read go; echo no picture > \"$0\"", pipe]
      )

    {loader, monitor} = spawn_monitor(fn -> Hob.Image.load(pipe) end)
    wait_until_blocked(loader)

    other = Task.async(fn -> File.stat(tmp_dir) end)
    answer = Task.yield(other, 5_000)
    assert Process.alive?(loader)
    Port.command(writer, "go\n")
    assert {:ok, {:ok, %File.Stat{type: :directory}}} = answer
    assert_receive {:DOWN, ^monitor, :process, ^loader, _reason}, 5_000
  end

  # Raw, it is in the call itself; otherwise it waits for that one process.
  defp wait_until_blocked(pid) do
    {:current_function, {module, _function, _arity}} = Process.info(pid, :current_function)

    unless module in [:prim_file, :gen, :file] do
      Process.sleep(5)
      wait_until_blocked(pid)
    end
  end
end
