defmodule Hob.Windows.DarkStartE2ETest do
  # GPUI asks the desktop once, as it starts, so each start here is a VM of its own.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.OwnVM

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

  appearance = String.to_atom(System.get_env("APPEARANCE", "system"))
  {:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, appearance: appearance)
  {:ok, _id, _pid} = Hob.Windows.open(windows, :first, First, %{test: self()}, size: {431, 300})

  # Until it has heard `UNTIL`, if that is given, and then until nothing more comes.
  awaited = System.get_env("UNTIL")

  told = fn told, appearances ->
    heard? = awaited == nil or Enum.any?(appearances, &(to_string(&1) == awaited))

    receive do
      {:told, {:window, :appearance, appearance}} -> told.(told, [appearance | appearances])
    after
      if(heard?, do: 3_000, else: 60_000) -> Enum.reverse(appearances)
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
             colors = watch_colors()
             heard = appearances(env)
             assert_receive {^portal, {:data, {:eol, window}}}
             # From its first picture on: nothing light is ever to be seen.
             window == "none" and heard == ["dark"] and drawn(colors) == ["0a0a0a"]
           end)
  end

  @tag x11()
  test "a desktop that is slow to answer doesn't hold it up" do
    {env, portal} = dark_desktop(2_000)
    colors = watch_colors()
    assert appearances([{"UNTIL", "dark"} | env]) == ["light", "dark"]
    assert drawn(colors) == ["ffffff", "0a0a0a"]
    assert_receive {^portal, {:data, {:eol, "open"}}}
  end

  @tag x11()
  test "a change is heard that comes while the desktop still answers" do
    {env, _portal} = desktop("turning-portal", 300)
    assert List.last(appearances([{"UNTIL", "dark"} | env])) == "dark"
  end

  @tag x11()
  test "an app that is always dark, or always light, is so from its first picture on" do
    for {appearance, color} <- [{"dark", "0a0a0a"}, {"light", "ffffff"}] do
      {env, _portal} = dark_desktop(0)
      colors = watch_colors()
      assert appearances([{"APPEARANCE", appearance} | env]) == [appearance]
      assert drawn(colors) == [color]
    end

    # On a desktop that isn't dark.
    colors = watch_colors()
    assert appearances([{"APPEARANCE", "dark"}]) == ["dark"]
    assert drawn(colors) == ["0a0a0a"]
  end

  # What the first window of a new VM hears.
  defp appearances(env) do
    output = OwnVM.run!(@told, env)
    assert [_, told] = Regex.run(~r/^told (.*)$/m, output), output
    String.split(told)
  end

  # Notes every colour the next window has, from now on.
  defp watch_colors do
    port = Linux.driver_port!("window-colors", [])
    kill_at_exit(port)
    assert_receive {^port, {:data, {:eol, "ready"}}}, 120_000
    port
  end

  # Those of the window's own pictures. Before the first one X shows black.
  defp drawn(port, colors \\ []) do
    assert_receive {^port, {:data, {:eol, color}}}, 30_000

    case color do
      "gone" -> Enum.reverse(colors)
      "000000" -> drawn(port, colors)
      color -> drawn(port, [color | colors])
    end
  end

  defp dark_desktop(delay), do: desktop("dark-portal", delay)

  # A session bus of its own, with a portal that takes `delay` ms for each answer.
  defp desktop(portal, delay) do
    bus =
      Port.open({:spawn_executable, System.find_executable("dbus-daemon")}, [
        :binary,
        line: 1_024,
        args: ["--session", "--nofork", "--print-address"]
      ])

    kill_at_exit(bus)
    assert_receive {^bus, {:data, {:eol, address}}}, 10_000

    portal =
      Linux.driver_port!(portal, ["#{delay}"], [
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
