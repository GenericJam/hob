# A window whose process hangs from the start, for macos-agent.yml and windows-agent.yml: its close button
# has the user asked what to do, and Close ends the app, as it is the last window.

defmodule HangingWindow.Main do
  use Hob.Window, title: "Hangs", size: {480, 300}

  @impl true
  def render(assigns), do: ~HOB|<text class="p-4">Nobody is home</text>|

  # For Command+W.
  @impl true
  def menus(_assigns), do: [:window]

  @impl true
  def handle_info(:hang, _socket), do: Process.sleep(:infinity)
  def handle_info(_told, socket), do: {:noreply, socket}

  @impl true
  def terminate(_reason, _socket), do: IO.puts("terminate/2 ran")
end

{:ok, windows} =
  Hob.Windows.start_link(
    native: Hob.Native.GPUI,
    app_name: "Notes",
    on_last_window_closed: :quit,
    open: [{:main, HangingWindow.Main}]
  )

send(Hob.Windows.whereis(windows, :main), :hang)
Process.sleep(:infinity)
