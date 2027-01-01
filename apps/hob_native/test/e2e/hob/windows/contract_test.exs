defmodule Hob.Windows.ContractE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Event.Tag
  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Windows

  describe "the contract" do
    setup do
      id = System.unique_integer([:positive])
      on_exit(fn -> GPUI.close(id) end)
      %{id: id}
    end

    test "one notice for a queue that fills, and the next only after a drain", %{id: id} do
      runtime = open_settled(id, "notices")
      queue(runtime, id, 1..3)

      assert_receive {:hob_events, ^id}
      refute_received {:hob_events, ^id}
      info = %{modifiers: []}
      assert drained(id) == for(n <- 1..3, do: {:click, n, info})
      assert drained(id) == []

      queue(runtime, id, 4..4)
      assert_receive {:hob_events, ^id}
      assert drained(id) == [{:click, 4, info}]
    end

    test "an ID is one window at a time, and its events are its own", %{id: id} do
      runtime = open_settled(id, "once")
      assert GPUI.open(id, options("twice"), frame(1), self()) == {:error, :already_open}
      queue(runtime, id, 1..3)
      before = GPUI.dropped_events()

      assert GPUI.close(id) == :ok
      assert GPUI.close(id) == {:error, :unknown_window}
      assert GPUI.update(id, frame(2)) == {:error, :unknown_window}
      assert GPUI.drain(id) == {:error, :unknown_window}
      assert GPUI.focus(id) == {:error, :unknown_window}

      # What the old window still had is counted, and so is what comes for it now.
      assert GPUI.dropped_events() == before + 3
      assert {:error, _closed} = Backend.inject_event(runtime, click(id, 4))
      assert GPUI.dropped_events() == before + 4

      assert GPUI.open(id, options("again"), frame(1), self()) == :ok
      assert drained(id) == []
    end

    test "nobody else may update or drain a window, but anyone may close it", %{id: id} do
      :ok = GPUI.open(id, options("mine"), frame(1), self())

      others =
        Task.await(
          Task.async(fn -> {GPUI.update(id, frame(2)), GPUI.drain(id), GPUI.focus(id)} end)
        )

      assert others == {{:error, :unknown_window}, {:error, :unknown_window}, :ok}
      assert Task.await(Task.async(fn -> GPUI.close(id) end)) == :ok
      assert GPUI.update(id, frame(2)) == {:error, :unknown_window}
    end

    test "a tree that can't be read is refused, and the window lives on", %{id: id} do
      assert GPUI.open(id, options("bad"), %{frame(1) | tree: {:editor, "a"}}, self()) ==
               {:error, :invalid_tree}

      :ok = GPUI.open(id, options("good"), frame(1), self())
      assert GPUI.update(id, %{frame(1) | tree: {:editor, "a"}}) == {:error, :invalid_tree}
      assert GPUI.update(id, frame(2)) == :ok
    end

    test "only the window of a dead process can be kept, and the next one gets it", %{id: id} do
      assert GPUI.keep(id) == {:error, :unknown_window}
      test = self()
      {pid, monitor} = spawn_monitor(fn -> window_for(id, 1, test) end)
      assert_receive {:settled, ^id}, 30_000
      {:ok, runtime} = GPUI.runtime(id)
      assert GPUI.keep(id) == {:error, :process_is_alive}

      queue(runtime, id, 1..3)
      before = GPUI.dropped_events()
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
      # Not kept, it is still the dead process's.
      assert GPUI.open(id, options("kept"), frame(2), self()) == {:error, :already_open}

      assert GPUI.keep(id) == :ok
      assert GPUI.dropped_events() == before + 3
      assert {:error, _dropped} = Backend.inject_event(runtime, click(id, 4))
      assert GPUI.dropped_events() == before + 4
      assert GPUI.update(id, frame(2)) == {:error, :unknown_window}

      {:ok, _ok} = Backend.inject_event(runtime, %{type: :window_close_request, window_id: id})
      assert_receive {:hob_close_request, ^id}

      assert GPUI.open(id, options("kept"), frame(2), self()) == :ok
      assert GPUI.runtime(id) == {:ok, runtime}
      {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
      queue(runtime, id, 5..5)
      assert_receive {:hob_events, ^id}
      assert drained(id) == [{:click, 5, %{modifiers: []}}]
    end

    test "a request to close that waited as the process died is passed on", %{id: id} do
      {pid, monitor} = spawn_monitor(fn -> window_for(id, 1) end)
      {:ok, runtime} = await_window(id)
      {:ok, _ok} = Backend.inject_event(runtime, %{type: :window_close_request, window_id: id})
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
      assert GPUI.keep(id) == :ok
      assert_receive {:hob_close_request, ^id}
    end

    @tag x11()
    test "a new Hob.Windows closes what an earlier one left without a process", %{id: id} do
      {pid, monitor} = spawn_monitor(fn -> window_for(id, 1) end)
      {:ok, _runtime} = await_window(id)
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
      :ok = GPUI.keep(id)
      assert %{window: :on_screen} = Linux.window_presence!(nil, "left")
      # The one of this test still runs.
      assert GPUI.follow_focus(self()) == {:error, :already_followed}
      assert %{window: :on_screen} = Linux.window_presence!(nil, "left")
      :ok = stop_supervised(Windows)
      :ok = GPUI.follow_focus(self())
      assert eventually(fn -> gone?("left") end)
      assert GPUI.keep(id) == {:error, :unknown_window}
    end

    # What `Hob.Windows` does about a process that dies in open/4: close, and open the same ID
    # again, while the first call may still be running.
    @tag x11()
    test "a process killed while it opens a window leaves nothing behind", %{id: id} do
      for delay <- Enum.concat(0..20, 25..100//25), after_death <- [:close, :keep] do
        {pid, monitor} = spawn_monitor(fn -> window_for(id, 1) end)
        Process.sleep(delay)
        Process.exit(pid, :kill)
        assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
        assert apply(GPUI, after_death, [id]) in [:ok, {:error, :unknown_window}]

        assert GPUI.open(id, options("after"), frame(2), self()) == :ok
        assert GPUI.update(id, frame(3)) == :ok
        {:ok, runtime} = GPUI.runtime(id)
        assert {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
        assert GPUI.close(id) == :ok
      end

      assert eventually(fn -> gone?("left") and gone?("after") end)
    end

    # The tree takes longer to read than the next process needs to get the window.
    test "a process killed in an update never puts its tree over the next one's", %{id: id} do
      large = %{frame(1) | tree: %{frame(1).tree | children: List.duplicate(text("old"), 20_000)}}
      :ok = GPUI.open(id, options("updated"), frame(0), self())
      {:ok, runtime} = GPUI.runtime(id)
      {:ok, _layout} = Backend.inspect_layout(runtime, id)
      :ok = GPUI.close(id)

      for delay <- 0..60//4 do
        {pid, monitor} =
          spawn_monitor(fn ->
            :ok = GPUI.open(id, options("updated"), frame(0), self())
            for _ <- Stream.cycle([1]), do: GPUI.update(id, large)
          end)

        {:ok, runtime} = await_window(id)
        {:ok, _layout} = Backend.inspect_layout(runtime, id)
        Process.sleep(delay)
        Process.exit(pid, :kill)
        assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
        assert GPUI.keep(id) == :ok
        assert GPUI.open(id, options("updated"), frame(delay), self()) == :ok
        # Long enough for the old call to end.
        Process.sleep(150)
        {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
        {:ok, layout} = Backend.inspect_layout(runtime, id)
        assert "#{delay}" in Enum.map(layout.elements, & &1.text)
        assert GPUI.close(id) == :ok
      end
    end
  end

  defp options(title),
    do: Hob.Window.Options.new!(title: title, size: {200, 100}) |> Map.delete(:remember)

  defp frame(number),
    do: %{
      tree: %{type: :div, attrs: %{}, children: [text("#{number}")]},
      menus: [],
      shortcuts: []
    }

  defp text(text), do: %{type: :text, attrs: %{}, children: [text]}

  # A window whose process has heard how the window is, so that nothing else waits.
  defp open_settled(id, title) do
    :ok = GPUI.open(id, options(title), frame(1), self())
    runtime = settle(id)
    assert_received {:hob_events, ^id}
    runtime
  end

  defp settle(id) do
    runtime = await_drawn(id)
    {:ok, _about_the_window} = GPUI.drain(id)
    runtime
  end

  # But for what a window is told about itself, which comes when the system pleases.
  defp drained(id) do
    {:ok, events} = GPUI.drain(id)
    Enum.reject(events, &match?({:window, _what, _value}, &1))
  end

  # Run in a process of its own, which has the window until it is killed.
  defp window_for(id, number, test \\ nil) do
    :ok = GPUI.open(id, options("left"), frame(number), self())

    if test do
      settle(id)
      send(test, {:settled, id})
    end

    Process.sleep(:infinity)
  end

  defp await_window(id) do
    assert eventually(fn -> match?({:ok, _runtime}, GPUI.runtime(id)) end)
    {:ok, runtime} = GPUI.runtime(id)
    # `GPUI.open/4` hasn't returned yet, but the window is there once it has drawn.
    {:ok, _window_id} = Backend.await_frame(runtime, id, 30_000)
    {:ok, runtime}
  end

  defp queue(runtime, id, numbers) do
    for number <- numbers, do: {:ok, _ok} = Backend.inject_event(runtime, click(id, number))
  end

  defp click(id, tag), do: %{type: :click, window_id: id, event: Tag.encode(:click, tag)}
end
