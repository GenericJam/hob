defmodule Hob.TestSupport.Desktop.OwnVM do
  @moduledoc "Runs a script with the app's code in a VM of its own: for what a VM does only once."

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
