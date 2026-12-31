defmodule Hob.Surface.ReaderTest do
  use ExUnit.Case, async: true

  import Hob.TestSupport.OSProcesses

  alias Hob.Surface.Reader

  # Never run on Windows: they run `sh` and signal processes.
  @moduletag :unix
  @moduletag :python

  @limits %{max_frame_bytes: 1_000_000, max_message_bytes: 1_000}

  defp start(shell_script) do
    Process.flag(:trap_exit, true)
    reader = Reader.start_link(["sh", "-c", shell_script], [], @limits)
    # Longer than the reader waits itself, so that a failure says what it was. A computer that
    # tries to sleep stands still for seconds while the clock goes on.
    assert_receive {^reader, said}, 40_000
    assert {:started, os_pid} = said
    {reader, os_pid}
  end

  test "short lines for the log aren't taken for pieces of a picture when it is held up" do
    reader = rogue("stalls")
    Reader.ready(reader)
    assert_receive {^reader, {:packet, {5, "1"}}}, 5_000
    :erlang.suspend_process(reader)
    assert wait_for_messages(reader, 500)
    :erlang.resume_process(reader)
    assert_receive {^reader, {:packet, {3, _frame}}}, 5_000
    refute_receive {^reader, {:refused, _reason}}, 500
    Process.exit(reader, :kill)
  end

  defp wait_for_messages(reader, count) do
    {:message_queue_len, waiting} = Process.info(reader, :message_queue_len)
    waiting > count || (Process.sleep(20) && wait_for_messages(reader, count))
  end

  test "a child that left the program's group doesn't keep the guard" do
    reader = rogue("detaches")
    child = last_words(reader, "")
    on_exit(fn -> signal(child, "KILL") end)
    assert alive?(child)
  end

  defp rogue(how) do
    Process.flag(:trap_exit, true)

    Reader.start_link(
      ["python3", Path.expand("../../support/programs/rogue.py", __DIR__), how],
      [],
      @limits
    )
  end

  test "a program that is sent more without having read what it was sent is given up" do
    {reader, _os_pid} = start("exec sleep 100")
    Reader.write(reader, String.duplicate("x", 200_000))
    # Told later, rather than given up for.
    Reader.ready(reader)
    refute_receive {^reader, _message}, 100
    Reader.write(reader, "x")
    assert_receive {^reader, {:refused, :not_reading}}, 5_000
    assert_receive {:EXIT, ^reader, :normal}, 5_000
  end

  test "without its guard a program isn't left running" do
    {reader, os_pid} = start("read -r _")
    # Its `cat`, in the same process group, keeps the port open.
    {:links, links} = Process.info(reader, :links)
    ports = for port <- links, is_port(port), do: elem(Port.info(port, :os_pid), 1)
    assert [guard] = ports -- [os_pid]
    signal(-guard, "KILL")
    assert_receive {:EXIT, ^reader, :guard_ended}, 5_000
    assert_ends(os_pid)
    # Nor what was started with it, in the group it led.
    assert_group_ends(os_pid)
  end

  test "what the program said last is passed on after it has ended, all of it" do
    {reader, _os_pid} = start("for i in 1 2 3 4 5; do echo line $i >&2; done; exit 3")
    assert_receive {^reader, {:exited, 3}}, 5_000
    assert last_words(reader, "") == "line 1\nline 2\nline 3\nline 4\nline 5\n"
  end

  defp last_words(reader, words) do
    receive do
      {^reader, {:stderr, bytes, 0}} ->
        Reader.logged(reader)
        last_words(reader, words <> bytes)

      {:EXIT, ^reader, :normal} ->
        words
    after
      5_000 -> flunk("the reader is still there")
    end
  end
end
