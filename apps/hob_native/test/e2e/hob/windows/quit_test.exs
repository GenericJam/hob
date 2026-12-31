defmodule Hob.Windows.QuitE2ETest do
  # Quitting ends a VM, so it is a VM of its own.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  @app """
  defmodule Note do
    use Hob.Window

    @impl Hob.Window
    def render(_assigns), do: %Hob.Element{type: :div, attrs: [id: "all"]}

    # The second note isn't saved the first time.
    @impl Hob.Window
    def handle_close(%{assigns: %{saved: true}} = socket), do: {:close, socket}
    def handle_close(socket), do: {:stay, Hob.Socket.assign(socket, :saved, true)}

    @impl Hob.Window
    def terminate(_reason, socket) do
      Process.sleep(200)
      IO.puts("saved " <> socket.assigns.name <> " screen " <> Note.on_screen())
    end

    def on_screen do
      names =
        for name <- ["one", "two"],
            {_ids, 0} <- [System.cmd("xdotool", ["search", "--name", "^quit " <> name <> "$"])],
            do: name

      Enum.join(names, "+")
    end
  end

  defmodule App do
    use Application

    @impl Application
    def start(_type, _args) do
      windows = {Hob.Windows, native: Hob.Native.GPUI, name: App.Windows}
      Supervisor.start_link([windows], strategy: :one_for_one, name: App.Supervisor)
    end

    @impl Application
    def stop(_state), do: IO.puts("stopped screen " <> Note.on_screen())
  end

  :ok = :application.load({:application, :quits, mod: {App, []}, vsn: ~c"1"})
  {:ok, _apps} = Application.ensure_all_started(:quits)

  for {name, saved} <- [{"one", true}, {"two", false}] do
    args = %{name: name, saved: saved}
    {:ok, _id, _pid} = Hob.Windows.open(App.Windows, name, Note, args, title: "quit " <> name)
  end

  shown = fn shown, tries ->
    if Note.on_screen() == "one+two" or tries == 0,
      do: :ok,
      else: Process.sleep(50) && shown.(shown, tries - 1)
  end

  shown.(shown, 200)
  :ok = Hob.Windows.quit(App.Windows)
  Process.sleep(1_000)
  open = Hob.Windows.list(App.Windows) |> Enum.map(& &1.name) |> Enum.sort()
  IO.puts("refused " <> Enum.join(open, "+") <> " screen " <> Note.on_screen())
  :ok = Hob.Windows.quit(App.Windows)
  Process.sleep(:infinity)
  """

  @tag x11()
  test "the app stops once both windows agree, after everything of them has ended" do
    code_path = for path <- :code.get_path(), do: ["-pa", to_string(path)]
    args = List.flatten(code_path) ++ ["-e", @app]
    elixir = System.find_executable("elixir")
    {output, status} = System.cmd(elixir, args, stderr_to_stdout: true)
    assert status == 0, output

    assert ["refused one+two screen one+two", first, second, "stopped screen "] =
             for(
               line <- String.split(output, "\n"),
               line =~ ~r/^(refused|saved|stopped)/,
               do: line
             ),
           output

    # The windows leave the screen first, and their processes have time to save.
    assert Enum.sort([first, second]) == ["saved one screen ", "saved two screen "]
  end
end
