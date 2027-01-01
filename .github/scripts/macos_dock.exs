# An app whose only window is closed, for macos-agent.yml: it stays, and a click on the Dock opens the
# window again.

defmodule MacDock.Main do
  use Hob.Window, title: "Dock", size: {300, 200}

  @impl true
  def render(assigns), do: ~HOB|<text class="p-4">The first window</text>|

  # For Command+W and Command+M.
  @impl true
  def menus(_assigns), do: [:window]

  @impl true
  def handle_info(_told, socket), do: {:noreply, socket}
end

{:ok, _windows} =
  Hob.Windows.start_link(
    native: Hob.Native.GPUI,
    app_name: "Mac dock",
    open: [{:main, MacDock.Main, %{}, remember: :mac_dock}]
  )

Process.sleep(:infinity)
