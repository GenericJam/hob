# Example app for Hob.Native.StubsE2ETest: exercises Hob.Stub.call/4, Hob.Stub.sink/2,
# {Hob.Stub, fakes: [...]}, and HOB_STUBS over the real inspector endpoint.

defmodule Hob.TestSupport.StubsApp.FakeSensor do
  use Hob.Stub,
    name: :sensor,
    doc: "Simulated sensor feed for stubs E2E test",
    scenarios: ["idle", "ready"]

  @impl Hob.Stub
  def init("idle"), do: {:ok, %{mode: "idle", label: "Idle"}}
  def init("ready"), do: {:ok, %{mode: "ready", label: "Ready"}}
  def init(%{"label" => label}), do: {:ok, %{mode: "custom", label: label}}

  @impl Hob.Stub
  def handle_call(:start, _args, state), do: {:reply, {:ok, state.label}, state}

  def handle_call(:ack, [reading], state),
    do: {:reply, {:ok, "acked:" <> reading}, state}

  @impl Hob.Stub
  def handle_emit("reading", %{"value" => value}, state) do
    {:emit, [{:sensor_reading, value}], state}
  end
end

defmodule Hob.TestSupport.StubsApp.Bridge do
  use GenServer
  require Hob.Stub

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def ack(reading) do
    Hob.Stub.call(:sensor, :ack, [reading], fn -> {:real_ack, reading} end)
  end

  @impl GenServer
  def init(opts) do
    Hob.Stub.sink(:sensor, self())
    boot = Hob.Stub.call(:sensor, :start, [], fn -> {:real, "unconfigured"} end)
    {:ok, %{runtime: Keyword.fetch!(opts, :runtime), boot: boot}}
  end

  @impl GenServer
  def handle_info({:sensor_reading, value}, state) do
    _ = Hob.Runtime.send_view(state.runtime, 1, {:reading, value})
    {:noreply, state}
  end

  def handle_call(:boot, _from, state), do: {:reply, state.boot, state}
end

defmodule Hob.TestSupport.StubsApp.View do
  use Hob.View

  alias Hob.TestSupport.StubsApp.Bridge

  @impl Hob.View
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full p-4 gap-3 bg-[#0f172a] text-white">
      <text id="boot">Boot: {assigns.boot}</text>
      <text id="reading">Reading: {assigns.reading}</text>
      <text id="ack-status">Ack: {assigns.ack}</text>
      <Hob.UI.button id="ack-btn" label="Acknowledge" phx-click="ack" />
    </div>
    """
  end

  @impl Hob.View
  def handle_event("ack", _event, assigns) do
    {:ok, ack} = Bridge.ack(assigns.reading)
    {:noreply, %{assigns | ack: ack}}
  end

  @impl Hob.View
  def handle_info({:reading, value}, assigns) do
    {:noreply, %{assigns | reading: value}}
  end
end

defmodule Hob.TestSupport.StubsApp do
  use Hob.Application

  require Hob.Stub

  @impl Hob.Application
  def mount(_args) do
    boot =
      case Hob.Stub.call(:sensor, :start, [], fn -> {:real, "real"} end) do
        {:ok, label} -> label
        {:real, label} -> label
      end

    {:ok,
     [
       window System.fetch_env!("HOB_HEADLESS_E2E_TITLE") do
         size(380, 260)
         root(Hob.TestSupport.StubsApp.View, boot: boot, reading: "none", ack: "none")
       end
     ]}
  end
end

{:ok, _supervisor} =
  Supervisor.start_link(
    [
      {Hob.Stub, fakes: [Hob.TestSupport.StubsApp.FakeSensor]},
      {Hob.TestSupport.StubsApp, name: Hob.TestSupport.StubsApp.Runtime},
      {Hob.TestSupport.StubsApp.Bridge, runtime: Hob.TestSupport.StubsApp.Runtime}
    ],
    strategy: :one_for_one
  )

Process.sleep(:infinity)
