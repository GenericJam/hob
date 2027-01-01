defmodule Hob.Windows.AnnounceE2ETest do
  # An app shows its accessibility tree only while a screen reader is on. That is a setting of the whole
  # desktop, so a driver says it, to a VM on a bus of its own.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.OwnVM

  @registry Enum.find(
              ~w(/usr/libexec/at-spi2-registryd /usr/lib/at-spi2-core/at-spi2-registryd
                 /usr/lib/at-spi2-registryd),
              &File.exists?/1
            )

  @script """
  defmodule Says do
    use Hob.Window

    @impl Hob.Window
    def render(_assigns) do
      %Hob.Element{
        type: :div,
        attrs: [id: "all"],
        children: [%Hob.Element{type: :text, children: ["Files"]}]
      }
    end

    @impl Hob.Window
    def handle_info({:run, fun}, socket), do: {:noreply, fun.(socket)}
    def handle_info(_message, socket), do: {:noreply, socket}
  end

  {:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI)
  {:ok, id, pid} = Hob.Windows.open(windows, :says, Says, %{}, title: "Says")
  {:ok, runtime} = Hob.Native.GPUI.runtime(id)

  # What the accessibility bus has, as a screen reader finds it.
  read = fn -> inspect(Hob.Native.Backend.os_accessibility(runtime, id), limit: :infinity) end

  await = fn await, text, tries ->
    found = read.()

    cond do
      found =~ text -> found
      tries == 0 -> raise "no " <> text <> " in " <> found
      true -> Process.sleep(100) && await.(await, text, tries - 1)
    end
  end

  await.(await, "Files", 100)
  send(pid, {:run, &Hob.Socket.announce(&1, "3 files copied")})
  await.(await, "3 files copied", 50)
  both = &(&1 |> Hob.Socket.announce("By the way") |> Hob.Socket.announce("The disk is full", :assertive))
  send(pid, {:run, both})
  found = await.(await, "By the way", 50)
  false = found =~ "3 files copied"
  # Both of one callback, and what can't wait first.
  [_, _] = Regex.run(~r/The disk is full.*(By the way)/s, found)
  IO.puts("all as expected")
  System.halt(0)
  """

  @tag :tmp_dir
  @tag skip: is_nil(@registry) && "needs at-spi2-core"
  test "a screen reader finds each text, and then only the next ones", %{tmp_dir: home} do
    bus = {"DBUS_SESSION_BUS_ADDRESS", OwnVM.session_bus!()}
    driver = Linux.driver_port!("screen-reader", [], charlists([bus]))
    OwnVM.kill_at_exit(driver)
    assert_receive {^driver, {:data, {:eol, "ready"}}}, 120_000

    registry =
      Port.open({:spawn_executable, @registry}, [
        :binary,
        :stderr_to_stdout,
        env: charlists([bus, {"GSETTINGS_BACKEND", "memory"}, {"XDG_CONFIG_HOME", home}])
      ])

    OwnVM.kill_at_exit(registry)
    assert OwnVM.run!(@script, [bus]) =~ "all as expected"
  end

  defp charlists(env),
    do: for({name, value} <- env, do: {to_charlist(name), to_charlist(value)})
end
