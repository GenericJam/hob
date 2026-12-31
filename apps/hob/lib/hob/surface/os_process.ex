defmodule Hob.Surface.OSProcess do
  @moduledoc """
  An outside program that ends when the process that started it does, also when that is
  because the BEAM was killed.

  Closing a program's standard input asks it to end, and a program that hangs won't. The BEAM
  can't kill it either once the BEAM itself is gone. So each program has a guard: a second,
  tiny process (the system's own shell) that waits for its own input to end and then kills the
  program. The input ends when the process that called `start/2` does, or the BEAM, whichever
  way that happens. There is no other way of killing a program, so this one is always in use.

  Things that may surprise you:

  - On macOS and Linux the program is the leader of a process group (ERTS starts it that
    way), and the guard kills the group: the processes the program started go too, unless
    they left the group.
  - There the guard also carries the program's standard error, through a named pipe in a
    directory of its own in the temporary one, both there only until the program has opened
    it. On Windows standard error isn't read here.
  - The program's messages come from `port`. Whatever the guard's port sends is standard
    error, and may still come after the program has ended.
  - There the program starts only when its guard knows of it. The process it starts in isn't
    the leader of a group from the first moment, so the guard kills that process by itself
    when there is no group yet. On Windows a program can be left behind just after the start.
  - There a `cat` that belongs to the program's group goes with it too. It never reads
    anything, but keeps the other end of the program's input open: when a program ends while
    it is written to, ERTS would otherwise close the port and lose its status and what it
    wrote last. It also keeps the group's number in use until the guard has killed the group,
    so that this can't hit processes that came by the number since. It ends with the guard.
  """

  @enforce_keys [:port, :guard, :os_pid]
  defstruct [:port, :guard, :os_pid]

  @type t :: %__MODULE__{port: port(), guard: port() | nil, os_pid: pos_integer() | nil}

  # $0 is a directory this makes, and nobody else's: `mkdir` fails for one that is there. In it,
  # `err` is the named pipe for standard error. The shell keeps it open for writing (3) until
  # the program is gone, so `cat` can't find it ended before the program has opened it. `guard`
  # is one nobody writes to, which ends when this shell does. A line on the input after the
  # program's ID, or the input's end, is the sign to kill. Without the ID nothing was started.
  # The shell doesn't die of a broken pipe, or it would leave the named ones behind. A child
  # that left the group may hold standard error open, so `cat` gets a second and no more.
  # When the input has ended, the program may only just have been forked and have no group:
  # then it is killed itself, and the group again, in case it came about in between and
  # something was started in it. Not after a line, which says that the program has ended: its
  # number could be another's by then.
  #
  # Only what was made here is removed. A program killed while it opened `err` may have made a
  # file of that name just after the pipe went, so there is a second try.
  @unix_guard """
  mkdir -m 700 "$0" || exit 1
  clear() { rm -f "$0/err" "$0/guard"; rmdir "$0"; }
  trap '[ ! -d "$0" ] || clear || clear' EXIT
  trap 'exit 1' HUP INT TERM
  trap '' PIPE
  mkfifo -m 600 "$0/err" "$0/guard" || exit 1
  exec 2>/dev/null 3<>"$0/err" 4<"$0/err" 5<>"$0/guard"
  cat <&4 3>&- 5>&- &
  cat=$!
  exec 4<&-
  echo ready
  read -r pid || exit
  read -r _; ended=$?
  if [ -n "$pid" ] && ! kill -9 "-$pid" && [ "$ended" != 0 ]; then
    kill -9 "$pid"
    kill -9 "-$pid"
  fi
  exec 3>&-
  { sleep 1; kill "$cat"; } >/dev/null &
  wait "$cat"
  kill $!
  """

  # Waits for a line that says the guard is ready; without one the BEAM has gone. The pipes are
  # opened both ways first, because that never waits for the other side. `rm`, `cat` and `rmdir`
  # come with their paths ($1 to $3): the program's own PATH may not have them. The `cat` has the
  # program's input as 3, and a shell of its own so that the program has no child it doesn't
  # know.
  @unix_program """
  read -r _ || exit
  exec 2<>"$0/err" 3<&0 5<>"$0/guard" 4<"$0/guard" 5>&-
  "$1" -f "$0/err" "$0/guard"
  "$3" "$0"
  ("$2" <&4 4<&- >/dev/null 2>&1 &)
  shift 3
  exec "$@" 3<&- 4<&-
  """

  # A computer that tries to go to sleep and can't freezes every process for up to 20 seconds
  # on Linux, and the clock goes on. So this is for a guard that will never answer.
  @guard_timeout 30_000

  @doc """
  Starts `command`, an executable and its arguments, for the caller, which gets
  `{port, {:data, bytes}}` and `{port, {:exit_status, status}}` from both ports.

  Options are `:env`, `:cd` and `:guard_timeout`, how many milliseconds the guard has to
  answer (#{@guard_timeout}). `{:error, :guard_timeout}` means that it didn't. Nothing was
  started then, and trying again can work.
  """
  @spec start([String.t(), ...], keyword()) :: {:ok, t()} | {:error, term()}
  def start([executable | args], opts \\ []) do
    env = for {key, value} <- Keyword.get(opts, :env, []), do: {to_charlist(key), env(value)}
    options = [env: env] ++ if(opts[:cd], do: [cd: opts[:cd]], else: [])

    path = System.find_executable(executable)

    cond do
      path == nil -> {:error, {:not_found, executable}}
      opts[:cd] && not File.dir?(opts[:cd], [:raw]) -> {:error, {:not_found, opts[:cd]}}
      true -> start(:os.type(), path, args, options, opts[:guard_timeout] || @guard_timeout)
    end
  end

  defp env(false), do: false
  defp env(value), do: to_charlist(value)

  defp start({:unix, _name}, path, args, options, timeout) do
    name = "hob-surface-" <> Integer.to_string(:rand.uniform(2 ** 64), 36)
    dir = System.tmp_dir!() |> Path.expand() |> Path.join(name)
    tools = Enum.map(["rm", "cat", "rmdir"], &(System.find_executable(&1) || &1))
    guard = open("/bin/sh", ["-c", @unix_guard, dir], [])

    receive do
      {^guard, {:data, "ready\n"}} ->
        port = open("/bin/sh", ["-c", @unix_program, dir] ++ tools ++ [path | args], options)
        os_pid = os_pid(port)
        send(guard, {self(), {:command, "#{os_pid}\n"}})
        send(port, {self(), {:command, "\n"}})
        {:ok, %__MODULE__{port: port, guard: guard, os_pid: os_pid}}

      {^guard, {:exit_status, status}} ->
        {:error, {:guard_failed, status}}
    after
      timeout ->
        send(guard, {self(), :close})
        {:error, :guard_timeout}
    end
  end

  # `set /p` reads a line and fails when there is none, at the end of the input.
  defp start({:win32, _name}, path, args, options, _timeout) do
    port = open(path, args, options)
    os_pid = os_pid(port)
    command = "set /p _= || taskkill /F /T /PID #{os_pid} >nul 2>&1"
    guard = if os_pid, do: open(System.find_executable("cmd"), ["/d", "/c", command], [])
    {:ok, %__MODULE__{port: port, guard: guard, os_pid: os_pid}}
  end

  # `:hide` keeps Windows from opening a console window.
  defp open(path, args, options) do
    Port.open(
      {:spawn_executable, path},
      [:binary, :exit_status, :use_stdio, :hide, args: args] ++ options
    )
  end

  defp os_pid(port) do
    case Port.info(port, :os_pid) do
      {:os_pid, os_pid} -> os_pid
      nil -> nil
    end
  end

  @doc """
  Writes to the program's input without ever waiting for it. `:busy` means that it hasn't
  read what it was sent before, and `:closed` that it is gone, which its messages will say.
  """
  @spec write(t(), iodata()) :: :ok | :busy | :closed
  def write(%__MODULE__{port: port}, data) do
    if Port.command(port, data, [:nosuspend]), do: :ok, else: :busy
  rescue
    ArgumentError -> :closed
  end

  @doc """
  Lets the guard go, after the program has ended by itself. The processes it left behind are
  killed on macOS and Linux, and standard error is read to its end.
  """
  @spec ended(t()) :: :ok
  def ended(%__MODULE__{guard: guard}) do
    if guard, do: send(guard, {self(), {:command, "ended\r\n"}})
    :ok
  end
end
