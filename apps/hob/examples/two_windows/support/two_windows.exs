defmodule Examples.TwoWindows.Writing do
  @moduledoc """
  A controlled text field, a counter that goes up 20 times a second, and a button that makes this
  window's process take 300 ms over every edit.
  """
  use Hob.Window

  alias Hob.Socket

  @tick_ms 50
  @slow_ms 300

  @impl Hob.Window
  def mount(%{app: app}, _session, socket) do
    send(self(), :tick)
    {:ok, Socket.assign(socket, app: app, text: "", ticks: 0, slow: false)}
  end

  @impl Hob.Window
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full gap-3 p-4 bg-white text-slate-900">
      <Hob.UI.input id="text" label="Text" focus_request={1} value={assigns.text} on_change={:text} />
      <text id="handled">Handled: {String.length(assigns.text)} characters</text>
      <text id="ticks">Ticks: {assigns.ticks}</text>
      <div class="flex gap-2">
        <Hob.UI.button id="slow" label={slow_label(assigns.slow)} on_click={:slow} />
        <Hob.UI.button id="crash" label="Crash this window" on_click={:crash} />
      </div>
    </div>
    """
  end

  @impl Hob.Window
  def handle_info({:change, :text, text}, socket) do
    if socket.assigns.slow, do: Process.sleep(@slow_ms)
    {:noreply, Socket.assign(socket, :text, text)}
  end

  def handle_info({:click, :slow, _info}, socket),
    do: {:noreply, Socket.update(socket, :slow, &(not &1))}

  # A raise would only undo this click. To lose the process it has to be killed.
  def handle_info({:click, :crash, _info}, _socket), do: Process.exit(self(), :kill)

  def handle_info(:tick, socket) do
    Process.send_after(self(), :tick, @tick_ms)
    {:noreply, Socket.update(socket, :ticks, &(&1 + 1))}
  end

  @impl Hob.Window
  def terminate(_reason, socket), do: send(socket.assigns.app, :written)

  defp slow_label(true), do: "Handle edits at once"
  defp slow_label(false), do: "Take 300 ms over each edit"
end

defmodule Examples.TwoWindows.Busy do
  @moduledoc "Sends itself the next message as soon as it has handled one, and draws them all."
  use Hob.Window

  alias Hob.Socket

  @impl Hob.Window
  def mount(_args, _session, socket) do
    send(self(), :next)
    {:ok, Socket.assign(socket, :count, 0)}
  end

  @impl Hob.Window
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full gap-3 p-4 bg-slate-900 text-white">
      <text id="count">Messages handled: {assigns.count}</text>
      <div class="flex flex-wrap gap-1">
        <text :for={number <- 1..60} class="text-slate-400">{assigns.count + number}</text>
      </div>
    </div>
    """
  end

  @impl Hob.Window
  def handle_info(:next, socket) do
    send(self(), :next)
    {:noreply, Socket.update(socket, :count, &(&1 + 1))}
  end
end
