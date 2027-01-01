# A window that shows the dialogs for files, and another beside it, for macos-agent.yml. DIALOG_DIR has
# the files.

defmodule MacDialogs.Asker do
  use Hob.Window, title: "Asker", size: {640, 420}

  import Hob.Menu, only: [item: 3]

  @impl true
  def mount(_args, _session, socket), do: {:ok, assign(socket, heard: "nothing")}

  @impl true
  def menus(_assigns) do
    [
      {"File",
       [
         item("Open…", :open, key: "primary-o"),
         item("Open Later…", :later, key: "primary-l"),
         item("Export…", :export, key: "primary-e")
       ]},
      :window
    ]
  end

  @impl true
  def render(assigns), do: ~HOB|<text id="heard" class="p-4">Heard: {@heard}</text>|

  @impl true
  def handle_info({:click, :open, _info}, socket), do: {:noreply, open(socket)}

  # By then the other window has the focus.
  def handle_info({:click, :later, _info}, socket) do
    Process.send_after(self(), :open_now, 6_000)
    {:noreply, assign(socket, heard: "later")}
  end

  def handle_info(:open_now, socket), do: {:noreply, open(socket)}

  def handle_info({:click, :export, _info}, socket),
    do: {:noreply, save_file(socket, :export, name: "taken.txt", start: dir())}

  def handle_info({kind, tag, answer}, socket) when kind in [:open_files, :save_file],
    do: {:noreply, assign(socket, heard: inspect({kind, tag, answer}))}

  def handle_info(_told, socket), do: {:noreply, socket}

  defp open(socket),
    do: open_files(socket, :text, types: [{"Texts", ["txt"]}], start: dir(), button: "Import")

  defp dir, do: System.fetch_env!("DIALOG_DIR")
end

defmodule MacDialogs.Other do
  use Hob.Window, title: "Other", size: {300, 200}

  @impl true
  def menus(_assigns), do: [:window]

  @impl true
  def render(assigns), do: ~HOB|<text class="p-4">Another window</text>|

  @impl true
  def handle_info(_told, socket), do: {:noreply, socket}
end

{:ok, windows} =
  Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Mac dialogs", on_quit: :stop)

{:ok, _id, _pid} = Hob.Windows.open(windows, :other, MacDialogs.Other)
{:ok, _id, _pid} = Hob.Windows.open(windows, :asker, MacDialogs.Asker)
Process.sleep(:infinity)
