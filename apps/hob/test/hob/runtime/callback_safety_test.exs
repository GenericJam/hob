defmodule Hob.Runtime.CallbackSafetyTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  # GenServer.call's default, after which the runtime used to give up on its session.
  @default_call_timeout 5_000

  defmodule View do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <text>{assigns.status}</text>
      """
    end

    @impl Hob.View
    def handle_event("wait", _event, assigns) do
      send(assigns.owner, {:handling, self()})

      receive do
        :continue -> {:noreply, %{assigns | status: "waited"}}
      end
    end

    def handle_event("rename", %{value: status}, assigns),
      do: {:noreply, %{assigns | status: status}}

    @impl Hob.View
    def handle_window_event(:close_request, _event, _assigns), do: raise("close failed")
    def handle_window_event(:focus, _event, _assigns), do: exit(:focus_failed)
    def handle_window_event(_event, _payload, assigns), do: {:noreply, assigns}
  end

  defmodule App do
    use Hob.Application

    @impl Hob.Application
    def mount(owner) do
      {:ok, [window("Safety", do: root(View, owner: owner, status: "ready"))]}
    end
  end

  setup do
    runtime =
      start_supervised!(
        {Hob.Runtime, app: App, args: self(), display: Hob.Test.Display, poll_interval: nil}
      )

    %{runtime: runtime}
  end

  test "a callback slower than a default call delays the runtime instead of stopping it",
       %{runtime: runtime} do
    monitor = Process.monitor(runtime)
    :ok = Hob.Runtime.subscribe(runtime)
    inject(runtime, %{type: :click, window_id: 1, event: "wait"})
    send(runtime, :poll_display)

    assert_receive {:handling, session}, 2_000
    refute_receive {:DOWN, ^monitor, :process, _pid, _reason}, @default_call_timeout + 500

    send(session, :continue)
    assert_receive {:hob, ^runtime, %Hob.Runtime.Update{}}, 2_000
    assert status(runtime) == "waited"
  end

  for {type, failure} <- [window_close_request: "close failed", window_focus: "focus_failed"] do
    test "a failing handle_window_event/3 keeps the window and its state (#{type})",
         %{runtime: runtime} do
      inject(runtime, %{type: :change, window_id: 1, event: "rename", value: "edited"})
      assert {:ok, [_event]} = Hob.Runtime.drain_events(runtime)

      log =
        capture_log(fn ->
          inject(runtime, %{type: unquote(type), window_id: 1})
          send(runtime, :poll_display)
          # Answered after the poll, so its error is in the captured log.
          assert status(runtime) == "edited"
        end)

      assert log =~ "Hob discarded a view update because #{inspect(View)}.handle_window_event"
      assert log =~ unquote(failure)
    end
  end

  defp inject(runtime, event), do: assert({:ok, _} = Hob.Runtime.inject_event(runtime, event))

  defp status(runtime) do
    assert %{windows: [%{root: %{assigns: assigns}}]} = Hob.Runtime.snapshot!(runtime)
    assigns.status
  end
end
