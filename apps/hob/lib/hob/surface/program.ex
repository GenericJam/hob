defmodule Hob.Surface.Program do
  @moduledoc """
  A surface an outside program draws, in Python or anything else that can read and write its
  standard input and output. The guide is [Surfaces](surfaces.md).

      {:ok, plot} =
        Hob.Surface.Program.start_link(
          script: "priv/plot.py",
          label: "Revenue",
          to: &Hob.Stream.push(stream, &1, &2)
        )

      Hob.Surface.Program.tell(plot, {:resize, Hob.Surface.geometry(640, 360, 2.0)})

  Things that may surprise you:

  - Nothing queues. The program sends a frame only when it is told to, once the frame before
    has been taken by `:to`; one it wasn't told to send is refused. What the window tells a
    busy program is merged.
  - The app gets one `{:hob_surface, surface}` message and nothing more until it calls
    `drain/1`, as with a window's native events.
  - A program that sends what it shouldn't, or takes too long, is killed, not asked. It
    starts again, up to `:max_restarts` times a minute. Meanwhile nothing is sent to `:to`,
    so the last picture stays, and `describe/1` says that the program isn't running.
  - Each run starts from nothing. Messages aren't sent again: send what the program needs
    whenever `drain/1` returns `{:status, :running}`.
  - A program that ends by itself with status 0 has finished, and so has one that says bye. It
    isn't started again.
  - The surface ends with its owner, and the program with the surface, also when the BEAM is
    killed.
  - Whatever the program does, the BEAM keeps no more of it than one picture arriving, one
    being shown, 4 MB of other packets and what `drain/1` returns.
  """

  use GenServer, restart: :temporary

  @behaviour Hob.Surface

  alias Hob.Surface
  alias Hob.Surface.{LogLines, Outbox, Protocol, Reader}

  require Logger

  @restart_window 60_000
  @restart_delay 200
  @max_unread 1_000

  @defaults [
    script: nil,
    program: nil,
    args: [],
    python: nil,
    env: [],
    cd: nil,
    label: nil,
    to: nil,
    owner: nil,
    timeout: 10_000,
    start_timeout: 60_000,
    close_timeout: 1_000,
    max_restarts: 3,
    max_frame_bytes: 64 * 1024 * 1024,
    max_message_bytes: 256 * 1024
  ]

  @typedoc """
  Why a program isn't running. `:hung` is one that didn't answer within `:timeout`, and
  `:no_hello` one that didn't say hello within `:start_timeout`. `:not_ended` is one that said
  it was done and had to be killed.
  """
  @type reason ::
          :finished
          | {:exit, pos_integer()}
          | {:signal, pos_integer()}
          | :hung
          | :not_ended
          | :no_hello
          | {:refused, term()}
          | {:unsupported_versions, [integer()]}
          | {:not_started, term()}
          | {:lost, term()}

  @type status :: :starting | :running | {:restarting, reason()} | {:stopped, reason()}

  @type event ::
          {:status, status()}
          | {:describe, Surface.description()}
          | {:message, term()}
          | {:error, String.t()}

  @doc """
  Starts a surface and its program, linked to the caller.

  - `:script`: a Python script, run with `:python` (an executable; by default the `python3` or
    `python` that is found), or `:program`: any other executable. Either takes `:args`.
  - `:to` (required): a function that takes a frame, given its bytes and its layout as the
    options of `Hob.Stream.push/3`, and returns `{:error, reason}` when it can't. It runs in
    a process of its own; while it runs, the program is not told to send the next.
  - `:label` (required): the surface's name until the program gives it one.
  - `:owner`: who gets `{:hob_surface, surface}` and whom the surface ends with. The caller by
    default, which under a supervisor is the supervisor.
  - `:timeout` (10,000 ms): how long the program may be busy with what it was sent, a draw
    included. `:start_timeout` (60,000), `:close_timeout` (1,000): the time it has to say
    hello, and to end when asked.
  - `:max_restarts` (3): how many times a minute it is started again.
  - `:max_frame_bytes` (64 MB): the largest picture, as four bytes a pixel, for JPEG too.
    `:max_message_bytes` (256 KB): the longest message either way.
  - `:env`, a list of `{name, value}` (`false` removes a variable), and `:cd`.
  """
  @impl Surface
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    opts = Keyword.validate!(opts, @defaults) |> Map.new()
    Enum.each(opts, fn {key, value} -> check!(key, value) end)

    unless is_nil(opts.script) != is_nil(opts.program),
      do: raise(ArgumentError, "give either a :script or a :program")

    GenServer.start_link(__MODULE__, %{opts | owner: opts.owner || self()})
  end

  # Found later, these would end the surface or start the program again and again.
  defp check!(key, value) do
    unless valid?(key, value),
      do: raise(ArgumentError, "#{inspect(value)} can't be the surface's #{inspect(key)}")
  end

  defp valid?(:to, to), do: is_function(to, 2)
  defp valid?(:label, label), do: string?(label) and String.trim(label) != ""
  defp valid?(:owner, owner), do: is_nil(owner) or is_pid(owner)
  defp valid?(:args, args), do: is_list(args) and Enum.all?(args, &string?/1)
  defp valid?(:max_restarts, count), do: is_integer(count) and count >= 0

  defp valid?(:env, env) do
    is_list(env) and
      Enum.all?(env, fn variable ->
        match?({_name, _value}, variable) and string?(elem(variable, 0)) and
          (elem(variable, 1) == false or string?(elem(variable, 1)))
      end)
  end

  defp valid?(key, value) when key in [:script, :program, :python, :cd],
    do: is_nil(value) or string?(value)

  # Timers and packets have 32 bits for these.
  defp valid?(_time_or_size, value), do: is_integer(value) and value in 1..0xFFFFFFFF

  defp string?(value), do: is_binary(value) and not String.contains?(value, "\0")

  @impl Surface
  @spec tell(pid(), Surface.event()) :: :ok
  def tell(surface, event), do: GenServer.cast(surface, {:tell, Surface.event!(event)})

  @impl Surface
  @spec describe(pid()) :: Surface.description()
  def describe(surface), do: GenServer.call(surface, :describe)

  @doc """
  Sends the program a message: anything `JSON.encode!/1` takes. `{:error, :busy}` means that
  it hasn't read those before.
  """
  @spec send_message(pid(), term()) :: :ok | {:error, :not_running | :busy | :too_long}
  def send_message(surface, message),
    do: GenServer.call(surface, {:message, JSON.encode!(message)})

  @doc """
  Takes what happened since the last call, oldest first, and arms the next
  `{:hob_surface, surface}`. Of statuses and descriptions only the latest is there.
  """
  @spec drain(pid()) :: [event()]
  def drain(surface), do: GenServer.call(surface, :drain)

  @doc """
  The surface as data, for tests and for looking at a running app: its status, description
  and geometry, the program's `:os_pid`, and counts since it started: `:frames` taken,
  `:frames_refused` by `:to`, `:restarts`, `:events_dropped` that a busy program wasn't
  told and `:messages_dropped` that the owner didn't read in time.
  """
  @spec info(pid()) :: map()
  def info(surface), do: GenServer.call(surface, :info)

  @impl GenServer
  def init(opts) do
    Process.flag(:trap_exit, true)
    surface = self()

    state = %{
      opts: opts,
      name: Path.basename(opts.script || opts.program),
      owner: Process.monitor(opts.owner),
      painter: spawn_link(fn -> paint(surface, opts.to) end),
      painting?: false,
      status: :starting,
      described: %{label: opts.label, state: ""},
      region: %{},
      focused?: false,
      # Timers of an earlier run are ignored.
      run: 0,
      # The process that has the program, while there is one.
      reader: nil,
      os_pid: nil,
      # What each run's reader sent for the log, also one that is still sending its last.
      logs: %{},
      outbox: Outbox.new(4 * opts.max_message_bytes),
      sync: 0,
      waiting: nil,
      wait_step: 0,
      leaving?: false,
      ended_at: [],
      started?: false,
      # How many guards in a row didn't answer.
      unanswered: 0,
      unread: [],
      unread_bytes: 0,
      notified?: false,
      counts: %{
        frames: 0,
        frames_refused: 0,
        restarts: 0,
        events_dropped: 0,
        messages_dropped: 0
      }
    }

    {:ok, state, {:continue, :start}}
  end

  @impl GenServer
  def handle_continue(:start, state), do: {:noreply, start_program(state)}

  @impl GenServer
  def handle_cast({:tell, {:focus, on?} = event}, state),
    do: {:noreply, tell_region(%{state | focused?: on?}, event)}

  def handle_cast({:tell, {kind, _value} = event}, state)
      when kind in [:resize, :visible, :theme],
      do: {:noreply, tell_region(state, event)}

  def handle_cast({:tell, {:key, _key}}, %{focused?: false} = state), do: {:noreply, state}

  def handle_cast({:tell, event}, %{status: :running} = state) do
    case Outbox.put(state.outbox, event) do
      {:ok, outbox} -> {:noreply, flush(%{state | outbox: outbox})}
      :full -> {:noreply, count(state, :events_dropped)}
    end
  end

  def handle_cast({:tell, _input}, state), do: {:noreply, state}

  @impl GenServer
  def handle_call(:describe, _from, state), do: {:reply, description(state), state}

  def handle_call({:message, json}, _from, state) do
    cond do
      byte_size(json) > state.opts.max_message_bytes ->
        {:reply, {:error, :too_long}, state}

      state.status != :running or state.leaving? ->
        {:reply, {:error, :not_running}, state}

      true ->
        case Outbox.put(state.outbox, {:message, json}) do
          {:ok, outbox} -> {:reply, :ok, flush(%{state | outbox: outbox})}
          :full -> {:reply, {:error, :busy}, state}
        end
    end
  end

  def handle_call(:drain, _from, state) do
    events = Enum.reverse(state.unread)
    {:reply, events, %{state | unread: [], unread_bytes: 0, notified?: false}}
  end

  def handle_call(:info, _from, state) do
    info = %{
      status: state.status,
      description: description(state),
      geometry: with({:resize, geometry} <- state.region[:resize], do: geometry),
      os_pid: state.os_pid
    }

    {:reply, Map.merge(info, state.counts), state}
  end

  @impl GenServer
  def handle_info({reader, {:packet, raw}}, %{reader: reader} = state) do
    state = receive_raw(raw, state)
    Reader.handled(reader, raw)
    {:noreply, state}
  end

  def handle_info({reader, {:exited, status}}, %{reader: reader} = state) do
    # The reader still has the last of standard error to pass on, and ends by itself.
    state = %{state | reader: nil}

    {:noreply,
     case status do
       0 -> program_ended(state, :finished)
       # Windows has no signals, and larger numbers for a crash.
       status when status in 129..192 -> program_ended(state, {:signal, status - 128})
       status -> program_ended(state, {:exit, status})
     end}
  end

  def handle_info({reader, {:refused, reason}}, %{reader: reader} = state),
    do: {:noreply, program_ended(state, {:refused, reason})}

  def handle_info({reader, {:started, os_pid}}, %{reader: reader} = state),
    do: {:noreply, %{state | started?: true, os_pid: os_pid, unanswered: 0}}

  def handle_info({reader, {:not_started, :guard_timeout}}, %{reader: reader} = state),
    do: {:noreply, no_answer(state)}

  def handle_info({reader, {:not_started, reason}}, %{reader: reader} = state),
    do: {:noreply, give_up(state, {:not_started, reason})}

  # Also from the reader of a program that has ended.
  def handle_info({reader, {:stderr, bytes, left_out}}, state) do
    {lines, log} =
      state.logs |> Map.get_lazy(reader, &LogLines.new/0) |> LogLines.push(bytes, now())

    log_lines(state, lines)
    Reader.logged(reader)
    {:noreply, put_in(state.logs[reader], LogLines.leave_out(log, left_out))}
  end

  def handle_info({:EXIT, reader, reason}, %{reader: reader} = state),
    do: {:noreply, state |> last_lines(reader) |> program_ended({:lost, reason})}

  def handle_info({:EXIT, painter, reason}, %{painter: painter} = state),
    do: {:stop, reason, state}

  # The reader of a program that has ended, which passed on all there was.
  def handle_info({:EXIT, reader, _reason}, state), do: {:noreply, last_lines(state, reader)}

  def handle_info({:DOWN, owner, :process, _pid, _reason}, %{owner: owner} = state),
    do: {:stop, :normal, state}

  def handle_info({:painted, result}, state) do
    state = %{state | painting?: false} |> count(:frames) |> painted(result)
    {:noreply, if(state.status == :running, do: ready(state), else: state)}
  end

  def handle_info({:timeout, timer, {:late, steps}}, %{waiting: timer} = state) when steps > 0,
    do: {:noreply, wait_step(state, steps - 1)}

  # A `:start_timeout` shorter than the time the guard has: it isn't the program that is late.
  def handle_info({:timeout, timer, {:late, 0}}, %{waiting: timer, started?: false} = state),
    do: {:noreply, no_answer(state)}

  def handle_info({:timeout, timer, {:late, 0}}, %{waiting: timer} = state) do
    reason =
      cond do
        state.leaving? -> :not_ended
        state.status == :starting -> :no_hello
        true -> :hung
      end

    {:noreply, program_ended(state, reason)}
  end

  def handle_info({:check, run}, %{run: run, status: :running, leaving?: false} = state) do
    check_later(state)
    {:noreply, if(state.waiting, do: state, else: send_batch(state))}
  end

  def handle_info({:restart, run}, %{run: run} = state), do: {:noreply, start_program(state)}
  def handle_info(_about_an_earlier_run, state), do: {:noreply, state}

  # Killing the reader kills what is left of the program. It wouldn't end with this process
  # by itself: a link says nothing when the reason is `:normal`.
  @impl GenServer
  def terminate(_reason, state) do
    Process.exit(state.painter, :kill)

    # Without an ID there is no program yet that could be asked to end.
    if state.os_pid do
      Reader.write(state.reader, Protocol.close())
      await_exit(state.reader, :erlang.start_timer(state.opts.close_timeout, self(), :close))
    end

    if state.reader, do: Process.exit(state.reader, :kill)
  end

  defp await_exit(reader, timer) do
    receive do
      {^reader, {:exited, _status}} -> :ok
      {:EXIT, ^reader, _reason} -> :ok
      {:timeout, ^timer, :close} -> :ok
    end
  end

  ## The program

  defp start_program(state) do
    opts = [env: state.opts.env, cd: state.opts.cd]
    reader = Reader.start_link(command(state.opts), opts, limits(state))

    %{state | run: state.run + 1, reader: reader, started?: false, sync: 0, leaving?: false}
    |> wait(state.opts.start_timeout)
    |> put_status(:starting)
  end

  defp limits(state), do: Map.take(state.opts, [:max_frame_bytes, :max_message_bytes])

  defp command(%{program: nil} = opts) do
    runner = Application.app_dir(:hob, "priv/python/hob_surface.py")
    # Without a console there may be no standard error on Windows, so the runner sends it.
    stderr = if match?({:win32, _}, :os.type()), do: ["--send-stderr"], else: []

    # No .pyc files: written into an app's bundle, they would break its signature.
    [opts.python || python(), "-B", "-u", runner] ++ stderr ++ [opts.script | opts.args]
  end

  defp command(opts), do: [opts.program | opts.args]

  # Windows has a `python3` that only opens its app store.
  defp python do
    names = if match?({:win32, _}, :os.type()), do: ["python"], else: ["python3", "python"]
    Enum.find_value(names, hd(names), &System.find_executable/1)
  end

  defp receive_raw(raw, state) do
    case Protocol.read(raw, limits(state)) do
      {:ok, packet} -> receive_packet(packet, state)
      {:error, reason} -> program_ended(state, {:refused, reason})
    end
  end

  defp receive_packet({:frame, data, layout}, state) do
    send(state.painter, {:paint, data, layout})
    %{state | painting?: true}
  end

  defp receive_packet({:done, sync}, %{sync: sync, waiting: timer, leaving?: false} = state)
       when timer != nil,
       do: state |> stop_waiting() |> flush()

  defp receive_packet({:done, _sync}, state),
    do: program_ended(state, {:refused, :done_out_of_turn})

  defp receive_packet({:hello, hello}, %{status: :starting} = state) do
    if Protocol.version() in hello.versions do
      state = stop_waiting(state)
      Reader.write(state.reader, Protocol.hello(limits(state)))

      outbox =
        Enum.reduce(state.region, state.outbox, fn {_kind, event}, outbox ->
          {:ok, outbox} = Outbox.put(outbox, event)
          outbox
        end)

      check_later(state)

      %{state | outbox: outbox, described: Map.take(hello, [:label, :state])}
      |> put_status(:running)
      |> then(&if(&1.painting?, do: &1, else: ready(&1)))
      |> flush()
    else
      give_up(state, {:unsupported_versions, hello.versions})
    end
  end

  defp receive_packet(_packet, %{status: :starting} = state),
    do: program_ended(state, {:refused, :no_hello_first})

  defp receive_packet({:hello, _hello}, state),
    do: program_ended(state, {:refused, :second_hello})

  defp receive_packet({:describe, texts}, state) do
    state = %{state | described: Map.merge(state.described, texts)}
    notify(state, {:describe, description(state)}, 0)
  end

  defp receive_packet({:message, message, bytes}, state),
    do: notify(state, {:message, message}, bytes)

  defp receive_packet({:error, text}, state) do
    Logger.error("[#{state.name}] #{LogLines.escape(text)}")
    notify(state, {:error, text}, byte_size(text))
  end

  # The program is about to end. Writing to it now could lose what it wrote last, and its
  # exit status: ERTS closes the port as soon as a write fails.
  defp receive_packet(:bye, state) do
    Reader.write(state.reader, Protocol.close())
    wait(%{state | leaving?: true}, state.opts.close_timeout)
  end

  # The computer stood still, or was very busy. That passes, unlike other reasons not to start.
  # If it doesn't, the limit of restarts a minute may not notice: these can be half a minute
  # apart.
  defp no_answer(state) do
    state = %{state | unanswered: state.unanswered + 1}
    reason = {:not_started, :guard_timeout}

    if state.unanswered > state.opts.max_restarts,
      do: give_up(state, reason),
      else: program_ended(state, reason)
  end

  defp program_ended(state, :finished),
    do: state |> clear_run() |> put_status({:stopped, :finished})

  # It had done what it wanted, so there is no reason to start it again.
  defp program_ended(state, :not_ended), do: give_up(state, :not_ended)

  defp program_ended(state, reason) do
    since = now() - @restart_window
    ended_at = [now() | Enum.filter(state.ended_at, &(&1 > since))]
    state = %{state | ended_at: ended_at}

    if length(ended_at) > state.opts.max_restarts do
      give_up(state, reason)
    else
      Logger.warning("[#{state.name}] #{sentence(reason)}. Starting it again")
      state = state |> clear_run() |> count(:restarts)
      Process.send_after(self(), {:restart, state.run}, @restart_delay * length(ended_at))
      put_status(state, {:restarting, reason})
    end
  end

  defp give_up(state, reason) do
    Logger.error("[#{state.name}] #{sentence(reason)}. It isn't started again")
    state |> clear_run() |> put_status({:stopped, reason})
  end

  defp clear_run(state) do
    {_events, outbox} = Outbox.take(state.outbox)
    # Kills the program, if it hasn't ended.
    if state.reader, do: Process.exit(state.reader, :kill)
    stop_waiting(%{state | reader: nil, os_pid: nil, outbox: outbox})
  end

  ## Telling it things

  defp tell_region(state, {kind, _value} = event) do
    state = put_in(state.region[kind], event)

    if state.status == :running do
      {:ok, outbox} = Outbox.put(state.outbox, event)
      flush(%{state | outbox: outbox})
    else
      state
    end
  end

  # One batch at a time: the next goes when the program has answered that it handled this one.
  defp flush(%{waiting: nil, leaving?: false, outbox: %{count: count}} = state) when count > 0,
    do: send_batch(state)

  defp flush(state), do: state

  defp send_batch(state) do
    {events, outbox} = Outbox.take(state.outbox)
    sync = rem(state.sync + 1, 2 ** 32)

    packets =
      Enum.map(events, fn
        {:message, json} -> Protocol.message(json)
        event -> Protocol.event(event)
      end)

    Reader.write(state.reader, [packets, Protocol.sync(sync)])
    wait(%{state | outbox: outbox, sync: sync}, state.opts.timeout)
  end

  defp ready(%{leaving?: true} = state), do: state

  defp ready(state) do
    Reader.ready(state.reader)
    state
  end

  # In ten steps, because the clock may go on while the whole computer stands still, around a
  # sleep. That uses up one step, and the program has the others to answer in.
  defp wait(state, timeout),
    do: state |> stop_waiting() |> Map.put(:wait_step, ceil(timeout / 10)) |> wait_step(9)

  defp wait_step(state, left),
    do: %{state | waiting: :erlang.start_timer(state.wait_step, self(), {:late, left})}

  defp stop_waiting(%{waiting: nil} = state), do: state

  defp stop_waiting(state) do
    Process.cancel_timer(state.waiting)
    %{state | waiting: nil}
  end

  # A program with nothing to do is asked for an answer too, so a hang is noticed then.
  defp check_later(state),
    do: Process.send_after(self(), {:check, state.run}, div(state.opts.timeout, 2))

  ## Frames

  defp paint(surface, to) do
    receive do
      {:paint, data, layout} -> send(surface, {:painted, to.(data, layout)})
    end

    # The picture isn't needed any more, and waiting for a collection could keep several.
    :erlang.garbage_collect()
    paint(surface, to)
  end

  defp painted(state, {:error, reason}) do
    if state.counts.frames_refused == 0,
      do: Logger.warning("[#{state.name}] a frame was refused: #{inspect(reason)}")

    count(state, :frames_refused)
  end

  defp painted(state, _ok), do: state

  ## Telling the owner

  defp put_status(state, status), do: notify(%{state | status: status}, {:status, status}, 0)

  # The latest status and description are enough, and always fit.
  defp notify(state, {kind, _value} = event, _bytes) when kind in [:status, :describe],
    do: add_unread(%{state | unread: List.keydelete(state.unread, kind, 0)}, event)

  defp notify(state, event, bytes) do
    unread_bytes = state.unread_bytes + bytes

    cond do
      length(state.unread) < @max_unread and unread_bytes <= 4 * state.opts.max_message_bytes ->
        add_unread(%{state | unread_bytes: unread_bytes}, event)

      state.counts.messages_dropped == 0 ->
        Logger.warning("[#{state.name}] its messages aren't read, and some are dropped")
        count(state, :messages_dropped)

      true ->
        count(state, :messages_dropped)
    end
  end

  defp add_unread(state, event) do
    unless state.notified?, do: send(state.opts.owner, {:hob_surface, self()})
    %{state | unread: [event | state.unread], notified?: true}
  end

  defp description(%{status: :running, described: described}), do: described

  defp description(%{status: status, described: described}) do
    %{described | state: String.trim_trailing("#{status_text(status)}. #{described.state}")}
  end

  defp status_text(:starting), do: "Starting"
  defp status_text({:restarting, _reason}), do: "Starting again"
  defp status_text({:stopped, done}) when done in [:finished, :not_ended], do: "Finished"
  defp status_text({:stopped, _reason}), do: "Not running"

  ## The log

  defp last_lines(state, reader) do
    {log, logs} = Map.pop(state.logs, reader, LogLines.new())
    {lines, _log} = LogLines.flush(log)
    log_lines(state, lines)
    %{state | logs: logs}
  end

  defp log_lines(state, lines),
    do: for(line <- lines, line != "", do: Logger.info("[#{state.name}] #{line}"))

  defp sentence({:exit, status}), do: "It ended with status #{status}"
  defp sentence({:signal, signal}), do: "It was ended by signal #{signal}"
  defp sentence(:hung), do: "It didn't answer in time and was killed"
  defp sentence(:not_ended), do: "It said it was done, didn't end and had to be killed"
  defp sentence(:no_hello), do: "It didn't say hello in time and was killed"
  defp sentence({:refused, reason}), do: "It was killed for what it sent: #{inspect(reason)}"
  defp sentence({:lost, reason}), do: "It was lost: #{inspect(reason)}"

  defp sentence({:not_started, :guard_timeout}),
    do: "It couldn't be started: the shell that guards it didn't answer"

  defp sentence({:not_started, reason}), do: "It couldn't be started: #{inspect(reason)}"

  defp sentence({:unsupported_versions, versions}),
    do: "It speaks versions #{inspect(versions)} of the protocol, not #{Protocol.version()}"

  defp count(state, key), do: update_in(state.counts[key], &(&1 + 1))
  defp now, do: System.monotonic_time(:millisecond)
end
