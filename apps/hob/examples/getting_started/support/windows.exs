defmodule GettingStarted.Windows.Main do
  @moduledoc false
  use Hob.Window, title: "Notes", size: {420, 240}

  import Hob.UI

  alias GettingStarted.Windows.Note

  @impl true
  def mount(_args, _session, socket), do: {:ok, assign(socket, titles: ["Shopping", "Ideas"])}

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full gap-4 p-4 bg-white">
      <text>Each note opens in a window of its own</text>
      <div class="flex gap-2">
        <.button :for={title <- @titles} id={title} on_click={{:open, title}}>{title}</.button>
      </div>
    </div>
    """
  end

  # A window's name is any term. If one with this name is open, it comes to the front.
  @impl true
  def handle_info({:click, {:open, title}, _info}, socket),
    do: {:noreply, open_window(socket, {:note, title}, Note, %{title: title}, title: title)}
end

defmodule GettingStarted.Windows.Note do
  @moduledoc false
  use Hob.Window, size: {360, 200}

  import Hob.UI

  @impl true
  def mount(%{title: title}, _session, socket),
    do: {:ok, assign(socket, title: title, text: "", asked: false)}

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full gap-4 p-4 bg-white">
      <.input id="text" label={@title} value={@text} on_change={:text} />
      <text :if={@asked} class="text-red-600">Close it again to lose the text</text>
      <div class="flex">
        <.button id="close" on_click={:close}>Close</.button>
      </div>
    </div>
    """
  end

  @impl true
  def handle_info({:change, :text, text}, socket),
    do: {:noreply, assign(socket, text: text, asked: false)}

  def handle_info({:click, :close, _info}, socket), do: {:noreply, close_window(socket)}

  # The window's own close button asks here. The button above doesn't: that one is the app's.
  @impl true
  def handle_close(%{assigns: %{text: text, asked: false}} = socket) when text != "",
    do: {:stay, assign(socket, asked: true)}

  def handle_close(socket), do: {:close, socket}
end
