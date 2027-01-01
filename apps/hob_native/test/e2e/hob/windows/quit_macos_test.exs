defmodule Hob.Windows.QuitMacOSE2ETest do
  # What macOS sends an app as the user logs out, and what the Dock sends for Quit. Each app is a VM
  # of its own, headless: a visible one would take the focus from the tests that follow.
  use ExUnit.Case, async: true

  alias Hob.TestSupport.Desktop.MacOS
  alias Hob.TestSupport.Desktop.OwnVM

  @moduletag :e2e
  @moduletag timeout: 180_000
  @moduletag skip: not match?({:unix, :darwin}, :os.type()) && "Apple events: macOS only"

  # `kAEReallyLogOut`.
  @log_out "rlgo"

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
      IO.puts("saved " <> socket.assigns.name)
    end
  end

  defmodule App do
    use Application

    @impl Application
    def start(_type, [on_quit]) do
      windows = {Hob.Windows, native: Hob.Native.GPUI, name: App.Windows, on_quit: on_quit}
      Supervisor.start_link([windows], strategy: :one_for_one, name: App.Supervisor)
    end

    # Later than any reply from the windows could have ended the VM.
    @impl Application
    def stop(_state) do
      Process.sleep(500)
      IO.puts("stopped")
    end
  end

  [command, on_quit] = :erlang.binary_to_term(Base.decode64!(System.fetch_env!("QUIT_TEST")))
  on_quit = if on_quit == :function, do: fn -> IO.puts("on_quit") end, else: on_quit
  [driver | args] = for part <- command, do: if(part == "PID", do: System.pid(), else: part)
  quit = fn -> {_output, 0} = System.cmd(driver, args) end

  :ok = :application.load({:application, :quits, mod: {App, [on_quit]}, vsn: ~c"1"})
  {:ok, _apps} = Application.ensure_all_started(:quits)

  for {name, saved} <- [{"one", true}, {"two", false}] do
    args = %{name: name, saved: saved}
    {:ok, _id, _pid} = Hob.Windows.open(App.Windows, name, Note, args, title: "quit " <> name)
  end

  :ok = Hob.Windows.observe(App.Windows, self())
  quit.()

  receive do
    {:hob_quit_ended, :open} -> :ok
  after
    10_000 -> IO.puts("nobody was asked")
  end

  # Time for macOS to end the process all the same.
  Process.sleep(1_000)
  open = Hob.Windows.list(App.Windows) |> Enum.map(& &1.name) |> Enum.sort()
  IO.puts("refused " <> Enum.join(open, "+"))
  quit.()
  Process.sleep(:infinity)
  """

  for {who, reason} <- [{"the end of the session", @log_out}, {"Quit in the Dock", nil}] do
    test "#{who} waits for a window that stays, and then for everything to be saved" do
      assert ["refused one+two", first, second, "stopped"] = run(unquote(reason), :stop)
      assert Enum.sort([first, second]) == ["saved one", "saved two"]
    end
  end

  # The VM doesn't stop by itself here: macOS ends the process, once it has the yes.
  test "with a function for on_quit, macOS gets its yes after that has run" do
    assert ["refused one+two", first, second, "on_quit"] = run(@log_out, :function)
    assert Enum.sort([first, second]) == ["saved one", "saved two"]
  end

  defp run(reason, on_quit) do
    told = [MacOS.quit_command("PID", reason), on_quit]
    env = [{"QUIT_TEST", Base.encode64(:erlang.term_to_binary(told))}, {"HOB_HEADLESS", "1"}]
    output = OwnVM.run!(@app, env)

    lines =
      for line <- String.split(output, "\n"),
          line =~ ~r/^(refused|saved|stopped|on_quit|nobody)/,
          do: line

    if lines == [], do: flunk(output), else: lines
  end
end
