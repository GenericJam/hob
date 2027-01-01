# A window that opens a file and shows one, for macos-agent.yml. OPEN_DIR has the files.

defmodule MacOpen do
  use Hob.Window, title: "Opens", size: {640, 420}

  import Hob.Menu, only: [item: 3]

  @impl true
  def mount(_args, _session, socket), do: {:ok, assign(socket, heard: "nothing")}

  @impl true
  def menus(_assigns) do
    [
      {"File",
       [
         item("Open", {:open, "hob note.txt"}, key: "primary-o"),
         item("Run", {:open, "run.command"}, key: "primary-r"),
         item("No Program", {:open, "a.hobunknown"}, key: "primary-u"),
         item("Show", :show, key: "primary-e")
       ]},
      :window
    ]
  end

  @impl true
  def render(assigns), do: ~HOB|<text id="heard" class="p-4">Heard: {@heard}</text>|

  @impl true
  def handle_info({:click, {:open, name}, _info}, socket),
    do: {:noreply, open_file(socket, path(name), tag: name)}

  def handle_info({:click, :show, _info}, socket),
    do: {:noreply, show_file(socket, path("hob note.txt"), tag: :show)}

  def handle_info({kind, tag, answer}, socket) when kind in [:open_file, :show_file],
    do: {:noreply, assign(socket, heard: inspect({kind, tag, answer}))}

  def handle_info(_told, socket), do: {:noreply, socket}

  defp path(name), do: Path.join(System.fetch_env!("OPEN_DIR"), name)
end

{:ok, windows} =
  Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Mac opens", on_quit: :stop)

{:ok, _id, _pid} = Hob.Windows.open(windows, :opens, MacOpen)
Process.sleep(:infinity)
