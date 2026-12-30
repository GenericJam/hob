defmodule Hob.Inspector.ClockTest do
  # The fake display reports clock requests to the test through one shared owner.
  use Hob.Test, async: false

  alias Hob.Inspector
  alias Hob.Inspector.Server

  # The in-memory test display with an animation clock that reports each request.
  defmodule ClockDisplay do
    @behaviour Hob.Display

    @impl Hob.Display
    defdelegate start_link(opts), to: Hob.Test.Display
    @impl Hob.Display
    defdelegate sync(display, snapshot), to: Hob.Test.Display
    @impl Hob.Display
    defdelegate drain_events(display), to: Hob.Test.Display
    @impl Hob.Display
    defdelegate inject_event(display, event), to: Hob.Test.Display

    @impl Hob.Display
    def clock(_display, request) do
      send(:persistent_term.get({__MODULE__, :owner}), {:clock, request})

      state =
        case request do
          :status -> "running"
          {:resume, _caret} -> "running"
          {:finish, _caret} -> "finished"
          _paused -> "paused"
        end

      {:ok, %{state: state, now_ms: 0, caret: "hide"}}
    end
  end

  defmodule EmptyView do
    use Hob.View

    @impl Hob.View
    def render(_assigns), do: ~HOB"<div></div>"
  end

  defmodule EmptyApp do
    use Hob.Application

    @impl Hob.Application
    def mount(_args), do: {:ok, [window("Clock", do: root(EmptyView, []))]}
  end

  setup do
    :persistent_term.put({ClockDisplay, :owner}, self())
    :ok
  end

  test "actions reach the display with their caret defaults" do
    runtime = start_runtime!(EmptyApp, display: ClockDisplay)

    assert %{state: "paused"} = Inspector.clock(runtime, :pause)
    assert_received {:clock, {:pause, :hide}}

    assert %{state: "finished"} = Inspector.clock(runtime, :finish, caret: :initial)
    assert_received {:clock, {:finish, :initial}}

    Inspector.clock(runtime, {:advance, 250})
    assert_received {:clock, {:advance, 250, :hide}}

    assert %{state: "running"} = Inspector.clock(runtime, :resume)
    assert_received {:clock, {:resume, :initial}}

    Inspector.clock(runtime, :status)
    assert_received {:clock, :status}

    assert_raise ArgumentError, ~r/clock action/, fn -> Inspector.clock(runtime, :rewind) end
    assert_raise ArgumentError, ~r/caret/, fn -> Inspector.clock(runtime, :pause, caret: :on) end
  end

  test "the endpoint takes one action as an argument, none reading the clock" do
    runtime = start_runtime!(EmptyApp, display: ClockDisplay)

    Server.run(runtime, "clock", %{"advance" => 100, "caret" => "initial"})
    assert_received {:clock, {:advance, 100, :initial}}

    Server.run(runtime, "clock", %{"finish" => true})
    assert_received {:clock, {:finish, :hide}}

    assert %{state: "running"} = Server.run(runtime, "clock", %{})
    assert_received {:clock, :status}

    assert_raise ArgumentError, ~r/one action/, fn ->
      Server.run(runtime, "clock", %{"pause" => true, "resume" => true})
    end
  end

  test "a trace's flow replays clock changes, not reads" do
    assert Hob.Inspector.Flow.replayable?("clock", %{"advance" => 250})
    assert Hob.Inspector.Flow.replayable?("clock", %{"finish" => true, "caret" => "initial"})
    refute Hob.Inspector.Flow.replayable?("clock", %{"caret" => "hide"})
  end

  test "a display without a clock says so" do
    runtime = start_runtime!(EmptyApp)

    assert Inspector.clock(runtime, :finish) == {:error, :unsupported}

    assert_raise ArgumentError, ~r/no animation clock/, fn ->
      Server.run(runtime, "clock", %{"pause" => true})
    end
  end
end
