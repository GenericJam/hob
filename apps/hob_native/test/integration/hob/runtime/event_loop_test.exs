defmodule Hob.Runtime.EventLoopTest do
  use ExUnit.Case, async: true

  defmodule CounterView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col items-center gap-3">
        <text class="text-xl">Count: {assigns.count}</text>
        <button phx-click="inc">+</button>
      </div>
      """
    end

    @impl Hob.View
    def handle_event("inc", _event, assigns),
      do: {:noreply, %{assigns | count: assigns.count + 1}}
  end

  defmodule CounterApp do
    use Hob.Application

    @impl Hob.Application
    def mount(_args) do
      {:ok, [window("Counter", do: root(CounterView, count: 0))]}
    end
  end

  test "display events update session state and synchronize a new snapshot" do
    {:ok, runtime} =
      Hob.Runtime.start_link(
        app: CounterApp,
        display: Hob.Test.Display,
        display_opts: [owner: self()],
        poll_interval: nil
      )

    assert_receive {:hob_snapshot, %{windows: [%{id: 1}]}}

    assert {:ok, :ok} =
             Hob.Runtime.inject_event(runtime, %{type: :click, window_id: 1, event: "inc"})

    assert {:ok, [%{type: :click, event: "inc", window_id: 1}]} =
             Hob.Runtime.drain_events(runtime)

    assert [%{type: :click, event: "inc", window_id: 1}] = Hob.Runtime.events(runtime)

    assert %{windows: [%{root: %{assigns: %{count: 1}}}]} = Hob.Runtime.snapshot!(runtime)
    assert_receive {:hob_snapshot, %{windows: [%{root: %{assigns: %{count: 1}}}]}}
  end

  test "native window closure removes the window from its session" do
    {:ok, runtime} =
      Hob.Runtime.start_link(
        app: CounterApp,
        display: Hob.Test.Display,
        display_opts: [owner: self()],
        poll_interval: nil
      )

    assert_receive {:hob_snapshot, %{windows: [%{id: 1}]}}

    assert {:ok, :ok} =
             Hob.Runtime.inject_event(runtime, %{type: :window_closed, window_id: 1})

    assert {:ok, [%{type: :window_closed, window_id: 1}]} =
             Hob.Runtime.drain_events(runtime)

    assert %{windows: []} = Hob.Runtime.snapshot!(runtime)
    assert_receive {:hob_snapshot, %{windows: []}}
  end

  test "resources belong to the session snapshot and are synchronized to the display" do
    {:ok, runtime} =
      Hob.Runtime.start_link(app: CounterApp, display: Hob.Test.Display, poll_interval: nil)

    raster = %{__type__: :raster, width: 1, height: 1, format: :rgba8, data: <<255, 0, 0, 255>>}

    assert :ok = Hob.Runtime.put_resource(runtime, "logo", raster)
    assert %{resources: %{"logo" => ^raster}} = Hob.Runtime.snapshot!(runtime)

    assert :ok = Hob.Runtime.drop_resource(runtime, "logo")
    assert %{resources: %{}} = Hob.Runtime.snapshot!(runtime)
  end

  test "rejects invalid polling intervals during startup" do
    assert {:error, {:invalid_option, :poll_interval}} =
             Hob.Runtime.start_link(
               app: CounterApp,
               display: Hob.Test.Display,
               poll_interval: 0
             )

    assert {:error, {:invalid_option, :poll_interval}} =
             Hob.Runtime.start_link(
               app: CounterApp,
               display: Hob.Test.Display,
               poll_interval: :fast
             )
  end

  test "display events can be polled automatically" do
    {:ok, runtime} =
      Hob.Runtime.start_link(
        app: CounterApp,
        display: Hob.Test.Display,
        poll_interval: 10
      )

    :ok = Hob.Runtime.subscribe(runtime)

    {:ok, :ok} =
      Hob.Runtime.inject_event(runtime, %{type: :click, window_id: 1, event: "inc"})

    assert_receive {:hob, ^runtime,
                    %Hob.Runtime.Update{
                      events: [%{type: :click, event: "inc", window_id: 1}],
                      snapshot: %{windows: [%{root: %{assigns: %{count: 1}}}]}
                    }}

    assert %{type: :click, event: "inc", window_id: 1} in Hob.Runtime.events(runtime)
  end
end
