defmodule Hob.Windows.DarkStartE2ETest do
  # GPUI asks the desktop once, as it starts, so each start here is a VM of its own.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.TestSupport.Desktop.Linux

  @told """
  defmodule First do
    use Hob.Window

    @impl Hob.Window
    def render(_assigns), do: %Hob.Element{type: :div, attrs: [id: "all"]}

    @impl Hob.Window
    def handle_info(message, socket) do
      send(socket.assigns.test, {:told, message})
      {:noreply, socket}
    end
  end

  {:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI)
  {:ok, _id, _pid} = Hob.Windows.open(windows, :first, First, %{test: self()}, size: {431, 300})

  told = fn told, appearances ->
    receive do
      {:told, {:window, :appearance, appearance}} -> told.(told, [appearance | appearances])
    after
      3_000 -> Enum.reverse(appearances)
    end
  end

  IO.puts("told " <> Enum.join(told.(told, []), " "))
  System.halt(0)
  """

  @tag x11()
  test "the first window comes once the desktop has said that it is dark" do
    {env, portal} = dark_desktop(100)

    # On a very busy machine the answer can take longer than the 200 ms the window waits.
    assert Enum.any?(1..3, fn _ ->
             heard = appearances(env)
             assert_receive {^portal, {:data, {:eol, window}}}
             window == "none" and heard == ["dark"]
           end)
  end

  @tag x11()
  test "a desktop that is slow to answer doesn't hold it up" do
    {env, portal} = dark_desktop(2_000)
    assert appearances(env) == ["light", "dark"]
    assert_receive {^portal, {:data, {:eol, "open"}}}
  end

  # What the first window of a new VM hears.
  defp appearances(env) do
    code_path = for path <- :code.get_path(), do: ["-pa", to_string(path)]
    args = List.flatten(code_path) ++ ["-e", @told]
    elixir = System.find_executable("elixir")
    {output, status} = System.cmd(elixir, args, env: env, stderr_to_stdout: true)
    assert status == 0, output
    assert [_, told] = Regex.run(~r/^told (.*)$/m, output), output
    String.split(told)
  end

  # A session bus of its own, with a portal that takes `delay` ms to say that the desktop is dark.
  defp dark_desktop(delay) do
    bus =
      Port.open({:spawn_executable, System.find_executable("dbus-daemon")}, [
        :binary,
        line: 1_024,
        args: ["--session", "--nofork", "--print-address"]
      ])

    kill_at_exit(bus)
    assert_receive {^bus, {:data, {:eol, address}}}, 10_000

    portal =
      Linux.driver_port!("dark-portal", ["#{delay}"], [
        {~c"DBUS_SESSION_BUS_ADDRESS", to_charlist(address)}
      ])

    kill_at_exit(portal)
    # The first time cargo builds the driver.
    assert_receive {^portal, {:data, {:eol, "ready"}}}, 120_000
    {[{"DBUS_SESSION_BUS_ADDRESS", address}], portal}
  end

  # Closing the port alone would leave the program running.
  defp kill_at_exit(port) do
    {:os_pid, pid} = Port.info(port, :os_pid)
    on_exit(fn -> System.cmd("kill", ["#{pid}"], stderr_to_stdout: true) end)
  end
end
