# Two windows with different menus, for macos-agent.yml. The window Notes refuses to close while it
# has unsaved text.

defmodule MacMenus.Notes do
  use Hob.Window, title: "Notes", size: {520, 300}

  import Hob.Menu, only: [item: 2, item: 3, separator: 0, submenu: 2, submenu: 3]
  import Hob.UI

  @impl true
  def mount(_args, _session, socket),
    do:
      {:ok,
       assign(socket, text: "", dirty: false, auto_save: true, asking: false, heard: "nothing")}

  @impl true
  def menus(assigns) do
    [
      {"File",
       [
         item("Save", :save, key: "primary-s", icon: "save", disabled: not assigns.dirty),
         item("Save Automatically", :auto_save, icon: "refresh-cw", checked: assigns.auto_save),
         separator(),
         submenu("Export", [item("PDF…", {:export, :pdf}), item("CSV…", {:export, :csv})],
           icon: "download"
         ),
         submenu("Share", [item("Nowhere", :nowhere)], disabled: true),
         item("Ask", :ask, key: "primary-d", icon: "circle-question-mark")
       ]},
      # The system puts items of its own into these two.
      {:edit, [item("Find", :find, icon: "search")]},
      {:window, [item("Arrange", :arrange, icon: "layout-grid")]},
      :help
    ]
  end

  @impl true
  def shortcuts(_assigns), do: [{"f5", :refresh}]

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-3 p-4">
      <.input id="text" label="Text" value={@text} on_change={:text} />
      <text id="heard">Heard: {@heard}</text>
      <Hob.UI.Overlay.dialog id="sure" title="Really?" open={@asking} on_change={:asking}>
        <:content><text>The menus rest</text></:content>
      </Hob.UI.Overlay.dialog>
    </div>
    """
  end

  @impl true
  def handle_info({:change, :text, text}, socket),
    do: {:noreply, assign(socket, text: text, dirty: text != "")}

  def handle_info({:click, :ask, _info}, socket), do: {:noreply, assign(socket, asking: true)}

  def handle_info({:change, :asking, open?}, socket),
    do: {:noreply, assign(socket, asking: open?)}

  def handle_info({:click, :save, _info}, socket),
    do: {:noreply, assign(socket, dirty: false, heard: "save")}

  def handle_info({:click, tag, _info}, socket),
    do: {:noreply, assign(socket, heard: inspect(tag))}

  def handle_info(_told, socket), do: {:noreply, socket}

  @impl true
  def handle_close(%{assigns: %{dirty: true}} = socket),
    do: {:stay, assign(socket, heard: "asked to close, and stays")}

  def handle_close(socket), do: {:close, socket}
end

defmodule MacMenus.Plain do
  use Hob.Window, title: "Plain", size: {300, 200}

  @impl true
  def menus(_assigns), do: [{"Plain", [Hob.Menu.item("Only here", :only)]}, :window]

  @impl true
  def render(assigns), do: ~HOB|<text class="p-4">A window with other menus</text>|

  @impl true
  def handle_info(_told, socket), do: {:noreply, socket}
end

{:ok, windows} =
  Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Mac menus", on_quit: :stop)

{:ok, _id, _pid} = Hob.Windows.open(windows, :plain, MacMenus.Plain)
{:ok, _id, _pid} = Hob.Windows.open(windows, :notes, MacMenus.Notes)
Process.sleep(:infinity)
