defmodule Hob.TestSupport.OtherCopy do
  @moduledoc false

  # A second copy of the app: another BEAM, in another OS process, running one function of
  # `Hob.TestSupport.OtherCopy.Scripts`. The two talk in terms, one to a line.

  import ExUnit.Assertions, only: [flunk: 1]

  @enforce_keys [:port, :os_pid]
  defstruct [:port, :os_pid]

  @type t :: %__MODULE__{port: port(), os_pid: String.t()}

  @timeout 30_000

  @windows? match?({:win32, _}, :os.type())

  @doc """
  Starts the function `script` with `args`. `:shell` is run by `sh` before the BEAM starts, so not on
  Windows.
  """
  @spec start(atom(), [term()], shell: String.t(), code_path: String.t()) :: t()
  def start(script, args, opts \\ []) do
    paths = for path <- List.wrap(opts[:code_path]), arg <- ["-pa", path], do: arg
    elixir = ["-e", "Hob.TestSupport.OtherCopy.Scripts.run_told()"]
    {program, args_before} = program(opts[:shell])

    libs = [
      Path.join(Mix.Project.build_path(), "lib") | if(@windows?, do: [elixir_libs()], else: [])
    ]

    told = {script, args} |> :erlang.term_to_binary() |> Base.encode64()

    port =
      Port.open({:spawn_executable, System.find_executable(program)}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        {:line, 1_000_000},
        args: args_before.(paths) ++ elixir,
        env: [
          {~c"ERL_LIBS", String.to_charlist(Enum.join(libs, if(@windows?, do: ";", else: ":")))},
          {~c"HOB_HOME", ~c"#{System.fetch_env!("HOB_HOME")}"},
          {~c"HOB_TEST_TOLD", String.to_charlist(told)},
          {~c"ELIXIR_ERL_OPTIONS", ~c"+S 2"}
        ]
      ])

    {:started, os_pid} = hear(port, "")
    %__MODULE__{port: port, os_pid: os_pid}
  end

  # On Windows `elixir` is a script of its shell, and killing that would leave the BEAM running.
  if @windows? do
    defp program(nil) do
      {"erl", &(["-noshell", "+S", "2"] ++ &1 ++ ["-s", "elixir", "start_cli", "-extra"])}
    end
  else
    defp program(shell),
      do: {"sh", &(["-c", "#{shell || ":"}\nexec \"$@\"", "sh", "elixir"] ++ &1)}
  end

  defp elixir_libs, do: :elixir |> :code.lib_dir() |> Path.dirname()

  @doc "The next term the other copy says."
  @spec next(t()) :: term()
  def next(%__MODULE__{port: port}), do: hear(port, "")

  @doc "Lets the other copy go on from its `wait/0`."
  @spec go(t()) :: true
  def go(%__MODULE__{port: port}), do: Port.command(port, "go\n")

  @doc """
  Kills the other copy as a power cut would, and returns when it is gone. It may have ended by itself
  before: a test for which that matters has it stop at a known place first.
  """
  @spec kill(t()) :: :ok
  def kill(%__MODULE__{port: port, os_pid: os_pid}) do
    {program, args} =
      if @windows?, do: {"taskkill", ["/F", "/PID", os_pid]}, else: {"kill", ["-9", os_pid]}

    _killed_or_gone = System.cmd(program, args, stderr_to_stdout: true)

    receive do
      {^port, {:exit_status, _status}} -> :ok
    after
      @timeout -> flunk("the other copy of the app is still running")
    end
  end

  defp hear(port, other) do
    receive do
      {^port, {:data, {:eol, "@" <> said}}} ->
        said |> Base.decode64!() |> :erlang.binary_to_term()

      {^port, {:data, {_eol, line}}} ->
        hear(port, other <> line <> "\n")

      {^port, {:exit_status, status}} ->
        flunk("the other copy of the app stopped with status #{status}:\n#{other}")
    after
      @timeout -> flunk("the other copy of the app says nothing:\n#{other}")
    end
  end
end
