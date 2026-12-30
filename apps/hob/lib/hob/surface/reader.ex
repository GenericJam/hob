defmodule Hob.Surface.Reader do
  @moduledoc """
  The process that talks to an outside program, one for each time it is started.

  ERTS reads a port as fast as the program writes and puts all of it in the mailbox of the
  port's owner; nothing slows it down. An owner that ever does something slow, like decoding
  JSON or writing to the log, lets the program fill the memory. This process does nothing
  slow. It cuts the bytes into packets, passes them on, and counts what the surface hasn't
  handled yet. When that is too much, or this process itself falls behind, the program is
  killed. What is meant for the log is left out instead, when there is more than the log takes.

  The surface gets:

  - `{reader, {:started, os_pid}}`, with `nil` for a program that has ended already, or
    `{reader, {:not_started, reason}}`;
  - `{reader, {:packet, raw}}`, to be answered with `handled/2`;
  - `{reader, {:stderr, bytes, left_out}}` for standard error and packets for the log, to be
    answered with `logged/1`, also after the program has ended. `left_out` counts the bytes
    after these that couldn't be kept;
  - `{reader, {:refused, reason}}` for something the program may not send;
  - `{reader, {:exited, status}}`.

  The program lives no longer than this process: end it to kill the program.
  """

  alias Hob.Surface.{OSProcess, Protocol}

  # What the surface may be behind: packets, as `Protocol.cost/1` counts them, and stderr.
  @max_unhandled 4 * 1024 * 1024
  @max_stderr 64 * 1024

  @doc "Starts `command` for the calling process (options as for `OSProcess.start/2`)."
  @spec start_link([String.t(), ...], keyword(), Protocol.limits()) :: pid()
  def start_link(command, opts, limits) do
    surface = self()
    spawn_link(fn -> start(surface, command, opts, limits) end)
  end

  @doc "Writes packets to the program, which must have read those before."
  @spec write(pid(), iodata()) :: :ok
  def write(reader, packets), do: tell(reader, {:write, packets})

  @doc "Tells the program that it may send a frame."
  @spec ready(pid()) :: :ok
  def ready(reader), do: tell(reader, :ready)

  @doc "The surface is done with a packet."
  @spec handled(pid(), Protocol.raw()) :: :ok
  def handled(reader, raw), do: tell(reader, {:handled, Protocol.cost(raw)})

  @doc "The surface is done with what was on standard error."
  @spec logged(pid()) :: :ok
  def logged(reader), do: tell(reader, :logged)

  defp tell(reader, message) do
    send(reader, message)
    :ok
  end

  defp start(surface, command, opts, limits) do
    case OSProcess.start(command, opts) do
      {:ok, os} ->
        send(surface, {self(), {:started, os.os_pid}})

        loop(%{
          surface: surface,
          os: os,
          port: os.port,
          guard: os.guard,
          decoder: Protocol.decoder(limits),
          max_behind: limits.max_frame_bytes + @max_unhandled,
          chunk: 0,
          # Pieces to take before the mailbox is measured again.
          measured: 0,
          unhandled: 0,
          ready_owed?: false,
          logging?: false,
          stderr: "",
          left_out: 0
        })

      {:error, reason} ->
        send(surface, {self(), {:not_started, reason}})
    end
  end

  defp loop(%{port: port, guard: guard} = state) do
    receive do
      {^port, {:data, bytes}} -> state |> keep_up(bytes) |> decode(bytes) |> loop()
      {^port, {:exit_status, status}} -> state |> exited(status) |> loop()
      {^guard, {:data, bytes}} -> state |> stderr(bytes) |> loop()
      {^guard, {:exit_status, _status}} -> guard_ended(state)
      {:write, packets} -> state |> write_packets(packets) |> loop()
      :ready -> state |> write_ready() |> loop()
      {:handled, cost} -> loop(%{state | unhandled: state.unhandled - cost})
      :logged -> %{state | logging?: false} |> pass_stderr() |> loop()
    end
  end

  # How much of the program's output waits in the mailbox. One picture may, and with it as much
  # as the surface may be behind. Only a program that floods its output with tiny packets gets
  # there: they take longer to tell apart than to write.
  defp keep_up(%{measured: 0} = state, bytes) do
    chunk = div(7 * state.chunk + byte_size(bytes), 8)
    {:message_queue_len, waiting} = Process.info(self(), :message_queue_len)

    cond do
      waiting * chunk <= state.max_behind -> %{state | chunk: chunk}
      waiting_bytes(state.port) > state.max_behind -> refuse(state, :too_much_at_once)
      # Short lines for the log. Going through them all for every piece would take too long.
      true -> %{state | chunk: chunk, measured: div(waiting, 8)}
    end
  end

  defp keep_up(state, _bytes), do: %{state | measured: state.measured - 1}

  defp waiting_bytes(port) do
    {:messages, messages} = Process.info(self(), :messages)
    Enum.sum(for {^port, {:data, bytes}} <- messages, do: byte_size(bytes))
  end

  defp decode(state, bytes) do
    case Protocol.decode(state.decoder, bytes) do
      {:ok, packets, decoder} -> pass(%{state | decoder: decoder}, packets)
      {:error, reason, packets} -> state |> pass(packets) |> refuse(reason)
    end
  end

  defp pass(state, []), do: state

  defp pass(state, packets) do
    {for_log, packets} = Enum.split_with(packets, &Protocol.log/1)
    state = Enum.reduce(for_log, state, &stderr(&2, Protocol.log(&1)))

    for packet <- packets, do: send(state.surface, {self(), {:packet, packet}})
    cost = Enum.sum_by(packets, &Protocol.cost/1)
    unhandled = state.unhandled + cost

    # A picture. Its pieces are of no use now, and waiting for a collection keeps several.
    if packets != [] and cost == 0, do: :erlang.garbage_collect()

    if unhandled > @max_unhandled,
      do: refuse(state, :too_much_at_once),
      else: %{state | unhandled: unhandled}
  end

  @spec refuse(map(), term()) :: no_return()
  defp refuse(state, reason) do
    send(state.surface, {self(), {:refused, reason}})
    exit(:normal)
  end

  defp exited(state, status) do
    OSProcess.ended(state.os)
    send(state.surface, {self(), {:exited, status}})
    state = %{state | port: nil}
    # The guard still has the last of standard error to pass on; without one this is all.
    if state.guard, do: state, else: guard_ended(state)
  end

  defp guard_ended(%{port: nil} = state) do
    pass_stderr(%{state | logging?: false})
    exit(:normal)
  end

  # Somebody killed it, and without it the program could outlive the app.
  defp guard_ended(_state), do: exit(:guard_ended)

  defp write_packets(%{port: nil} = state, _packets), do: state

  defp write_packets(state, packets) do
    case OSProcess.write(state.os, packets) do
      :busy -> refuse(state, :not_reading)
      _ok_or_closed when state.ready_owed? -> write_ready(%{state | ready_owed?: false})
      _ok_or_closed -> state
    end
  end

  defp write_ready(%{port: nil} = state), do: state

  # It may still be reading something long. It has read that before the next `write/2`.
  defp write_ready(state) do
    if OSProcess.write(state.os, Protocol.ready()) == :busy,
      do: %{state | ready_owed?: true},
      else: %{state | decoder: Protocol.allow_frame(state.decoder)}
  end

  defp stderr(state, bytes) do
    if byte_size(state.stderr) + byte_size(bytes) > @max_stderr,
      do: %{state | left_out: state.left_out + byte_size(bytes)},
      else: pass_stderr(%{state | stderr: state.stderr <> bytes})
  end

  defp pass_stderr(%{logging?: false} = state) when state.stderr != "" or state.left_out > 0 do
    send(state.surface, {self(), {:stderr, state.stderr, state.left_out}})
    %{state | logging?: true, stderr: "", left_out: 0}
  end

  defp pass_stderr(state), do: state
end
