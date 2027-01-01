defmodule Hob.Windows.UnansweredTest do
  # One native side for all.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.Windows

  @moduletag :capture_log

  setup do
    start_supervised!({Fake, subscriber: self()})
    :ok
  end

  # A window `:main` that tells when it has run its terminate/2. Returns its ID too.
  defp start(args \\ %{}, opts \\ []) do
    test = self()
    args = Map.put(args, :terminate, fn _reason, _socket -> send(test, :terminated) end)
    open = [{:main, Scripted, args, title: "Draft"}]
    opts = Keyword.merge([native: Fake, close_timeout: 30, app_name: "Notes", open: open], opts)
    windows = start_supervised!({Windows, opts})
    [%{id: id}] = Windows.list(windows)
    {windows, id}
  end

  # Has the window's process hang until it is sent `:go`.
  defp hang(windows) do
    test = self()
    pid = Windows.whereis(windows, :main)

    hang = fn socket ->
      send(test, :hangs)
      receive do: (:go -> socket)
    end

    send(pid, {:run, hang})
    assert_receive :hangs
    pid
  end

  defp click_close(id), do: :ok = Fake.push(id, {:window, :close_request})
  defp stays, do: %{close: fn socket -> {:stay, socket} end}

  test "the user is asked about a window that hangs, and hob does nothing by itself" do
    {windows, id} = start()
    pid = hang(windows)
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, question}

    assert question == %{
             title: "Notes isn't responding",
             text: "If you close it, what you haven't saved is lost.",
             wait: "Wait",
             close: "Close"
           }

    # Not asked twice.
    click_close(id)
    refute_receive {:hob_fake, _what, ^id, _more}, 100
    assert Windows.whereis(windows, :main) == pid
    # And nobody waits for it.
    assert [%{status: :not_responding, pid: ^pid, assigns: nil}] =
             Windows.list(windows, timeout: :infinity)

    assert [%{name: :main, not_responding: true}] = Hob.Inspector.windows(windows)
  end

  test "without a name for the app it is the window's" do
    {windows, id} = start(%{}, app_name: nil)
    hang(windows)
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{title: "Draft isn't responding"}}
  end

  test "Close kills the process without terminate/2, and the window is gone" do
    {windows, id} = start()
    monitor = Process.monitor(hang(windows))
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{}}

    log =
      capture_log(fn ->
        :ok = Fake.answer_question(id, :close)
        assert_receive {:hob_fake, :close, ^id, _dropped}
        assert_receive {:DOWN, ^monitor, :process, _pid, :killed}
        assert Windows.list(windows) == []
      end)

    assert log =~ "didn't answer its close button"
    refute log =~ "restarted"
    refute_received :terminated
    assert {:ok, _another_id, _pid} = Windows.open(windows, :main, Scripted)
  end

  test "what the window was saving is saved all the same, and the app ends after it" do
    test = self()

    save = fn ->
      send(test, {:saving, self()})
      receive do: (:save -> send(test, :saved))
    end

    # The task gets as long too.
    opts = [close_timeout: 1_000, on_last_window_closed: :quit]
    {windows, id} = start(%{}, [on_quit: fn -> send(test, :ended) end] ++ opts)
    start_save = &Hob.Socket.start_async(&1, :save, save, on_close: :finish)
    send(Windows.whereis(windows, :main), {:run, start_save})
    assert_receive {:saving, task}
    hang(windows)
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{}}, 5_000
    :ok = Fake.answer_question(id, :close)
    assert_receive {:hob_fake, :close, ^id, _dropped}
    refute_receive :ended, 50
    send(task, :save)
    assert_receive :saved
    assert_receive :ended
  end

  test "Close on the last one ends the app, and not as after a crash" do
    test = self()

    {windows, id} =
      start(%{}, on_last_window_closed: :quit, on_quit: fn -> send(test, :ended) end)

    Windows.observe(windows, self())
    hang(windows)
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{}}
    :ok = Fake.answer_question(id, :close)
    assert_receive :hob_last_window_closed
    assert_receive :ended
    assert %{exit_status: 0} = :sys.get_state(windows)
  end

  test "Wait leaves the window, and the next click starts the time again" do
    {windows, id} = start(stays())
    pid = hang(windows)
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{}}
    :ok = Fake.answer_question(id, :wait)
    refute_receive {:hob_fake, :question, ^id, _texts}, 100
    assert Windows.whereis(windows, :main) == pid

    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{}}
    send(pid, :go)
    assert_receive {:hob_fake, :question, ^id, nil}
  end

  test "the question goes away if the window answers that it stays" do
    {windows, id} = start(stays())
    pid = hang(windows)
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{}}
    send(pid, :go)
    assert_receive {:hob_fake, :question, ^id, nil}
    assert [%{status: :ok, pid: ^pid}] = Windows.list(windows)

    # What the user clicked just before that comes too late.
    :ok = Fake.answer_question(id, :close)
    assert [%{status: :ok, pid: ^pid}] = Windows.list(windows)
  end

  test "a window that answers after all that it closes ends as any other" do
    {windows, id} = start()
    pid = hang(windows)
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{}}
    send(pid, :go)
    assert_receive :terminated
    assert_receive {:hob_fake, :close, ^id, _dropped}
    assert Windows.list(windows) == []
  end

  test "a process that dies while the user is asked takes the question with it" do
    {windows, id} = start()
    pid = hang(windows)
    click_close(id)
    assert_receive {:hob_fake, :question, ^id, %{}}
    Process.exit(pid, :kill)
    assert_receive {:hob_fake, :question, ^id, nil}
    # The user has asked for it to close.
    assert_receive {:hob_fake, :close, ^id, _dropped}
    assert Windows.list(windows) == []
  end

  test "nobody is asked about a window that answers in time, or that only the app closes" do
    {windows, id} = start(stays())
    click_close(id)
    refute_receive {:hob_fake, :question, ^id, _texts}, 100

    hang(windows)
    assert {:error, :timeout} = Windows.close(windows, :main, timeout: 10)
    refute_receive {:hob_fake, :question, ^id, _texts}, 100
  end
end
