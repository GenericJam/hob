defmodule Hob.TestSupport.Desktop.OwnVM do
  @moduledoc "Runs a script with the app's code in a VM of its own: for what a VM does only once."

  alias Hob.TestSupport.Desktop.Linux

  # Without a directory of services: else the bus starts the desktop's own portal when it is asked for one.
  @bus """
  <busconfig>
    <type>session</type>
    <listen>unix:tmpdir=/tmp</listen>
    <policy context="default">
      <allow send_destination="*" eavesdrop="true"/>
      <allow eavesdrop="true"/>
      <allow own="*"/>
    </policy>
  </busconfig>
  """

  @doc """
  Starts a D-Bus session bus for the calling test, and returns its address. Only what the test starts is
  on it.
  """
  @spec session_bus!() :: String.t()
  def session_bus! do
    config = Path.join(System.tmp_dir!(), "hob-bus-#{System.unique_integer([:positive])}.conf")
    File.write!(config, String.replace(@bus, "/tmp", System.tmp_dir!()))
    ExUnit.Callbacks.on_exit(fn -> File.rm(config) end)

    bus =
      Port.open({:spawn_executable, System.find_executable("dbus-daemon")}, [
        :binary,
        line: 1_024,
        args: ["--config-file=#{config}", "--nofork", "--print-address"]
      ])

    kill_at_exit(bus)

    receive do
      {^bus, {:data, {:eol, address}}} -> address
    after
      10_000 -> raise "the session bus gave no address"
    end
  end

  @doc "The program that lists the apps for screen readers, or nil if it isn't installed."
  @spec registry() :: String.t() | nil
  def registry do
    Enum.find(
      ~w(/usr/libexec/at-spi2-registryd /usr/lib/at-spi2-core/at-spi2-registryd
         /usr/lib/at-spi2-registryd),
      &File.exists?/1
    )
  end

  @doc """
  Starts a desktop on which a screen reader is on, for a VM of its own (`run!/3`), and returns the
  environment for that. An app shows its accessibility tree only then. `home` is an empty directory.
  """
  @spec screen_reader!(Path.t()) :: [{String.t(), String.t()}]
  def screen_reader!(home) do
    bus = {"DBUS_SESSION_BUS_ADDRESS", session_bus!()}
    driver = Linux.driver_port!("screen-reader", [], charlists([bus]))
    kill_at_exit(driver)

    receive do
      {^driver, {:data, {:eol, "ready"}}} -> :ok
    after
      120_000 -> raise "the screen reader didn't start"
    end

    registry =
      Port.open({:spawn_executable, registry()}, [
        :binary,
        :stderr_to_stdout,
        env: charlists([bus, {"GSETTINGS_BACKEND", "memory"}, {"XDG_CONFIG_HOME", home}])
      ])

    kill_at_exit(registry)
    [bus]
  end

  defp charlists(env),
    do: for({name, value} <- env, do: {to_charlist(name), to_charlist(value)})

  @doc "Ends a port's program with the test. Closing the port alone would leave it running."
  @spec kill_at_exit(port()) :: :ok
  def kill_at_exit(port) do
    {:os_pid, pid} = Port.info(port, :os_pid)
    ExUnit.Callbacks.on_exit(fn -> System.cmd("kill", ["#{pid}"], stderr_to_stdout: true) end)
  end

  @doc "What `script` printed. Raises if the VM doesn't end by itself with the exit status `expected`."
  @spec run!(String.t(), [{String.t(), String.t()}], non_neg_integer()) :: String.t()
  def run!(script, env \\ [], expected \\ 0) do
    code_path = for path <- :code.get_path(), do: ["-pa", to_string(path)]
    args = List.flatten(code_path) ++ ["-e", script]
    elixir = System.find_executable("elixir")

    case System.cmd(elixir, args, env: env, stderr_to_stdout: true) do
      {output, ^expected} -> output
      {output, status} -> raise "the VM ended with status #{status}: #{output}"
    end
  end
end
