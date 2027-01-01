defmodule GettingStarted.Timer do
  @moduledoc false
  use Hob.Window, title: "Timer", size: {420, 280}

  import Hob.UI

  @impl true
  def mount(args, _session, socket) do
    seconds =
      case args do
        %{seconds: seconds} when is_integer(seconds) and seconds > 0 -> seconds
        _none -> 60
      end

    {:ok, assign(socket, seconds: seconds, left: seconds, timer: nil)}
  end

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full items-center justify-center gap-4">
      <text class="text-3xl font-semibold">{@left} s</text>
      <.progress id="done" label="Time gone" value={@seconds - @left} max={@seconds} class="w-[240px]" />
      <div class="flex gap-2">
        <.button :if={@timer == nil} id="start" variant="primary" disabled={@left == 0} on_click={:start}>
          Start
        </.button>
        <.button :else id="pause" on_click={:pause}>Pause</.button>
        <.button id="reset" on_click={:reset}>Reset</.button>
      </div>
    </div>
    """
  end

  @impl true
  def handle_info({:click, :start, _info}, socket), do: {:noreply, start(socket)}
  def handle_info({:click, :pause, _info}, socket), do: {:noreply, stop(socket)}

  def handle_info({:click, :reset, _info}, socket),
    do: {:noreply, socket |> stop() |> assign(left: socket.assigns.seconds)}

  # The window is a process, so the timer's message comes to it. One of a timer that was stopped can
  # still be on its way, and has another reference.
  def handle_info({:tick, timer}, %{assigns: %{timer: {timer, _ref}, left: left}} = socket) do
    socket = assign(socket, left: left - 1, timer: nil)
    {:noreply, if(left > 1, do: start(socket), else: socket)}
  end

  def handle_info({:tick, _stopped}, socket), do: {:noreply, socket}

  defp start(socket) do
    timer = make_ref()
    assign(socket, timer: {timer, Process.send_after(self(), {:tick, timer}, 1_000)})
  end

  defp stop(%{assigns: %{timer: nil}} = socket), do: socket

  defp stop(%{assigns: %{timer: {_timer, ref}}} = socket) do
    Process.cancel_timer(ref)
    assign(socket, timer: nil)
  end
end
