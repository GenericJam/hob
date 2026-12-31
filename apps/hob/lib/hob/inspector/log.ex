defmodule Hob.Inspector.Log do
  @moduledoc """
  A bounded buffer of recent `Logger` messages for `Hob.Inspector`: mark a point, act,
  then read what was logged since (`Hob.Inspector.Server` installs it with the endpoint).

  Each entry has a rising `seq`, `time`, `level`, `message` and, when known, `module`,
  `function` and `line`. The buffer keeps the last #{1_000} entries.

  In development the log says in full why a window failed, and an exception's message can quote what a
  person typed. That is for the one who reads it now. A trace, a flow's report and what is made of them
  are files, and people share files. So they go through `for_files/1`.
  """

  @table __MODULE__
  @handler :hob_inspector_log
  @limit 1_000

  @doc "Starts buffering log messages (idempotent); the buffer lives as long as the caller."
  @spec install() :: :ok
  def install do
    if :ets.whereis(@table) == :undefined do
      :ets.new(@table, [:ordered_set, :public, :named_table])
      :ets.insert(@table, {:seq, 0})
    end

    case :logger.add_handler(@handler, __MODULE__, %{level: :all}) do
      :ok -> :ok
      {:error, {:already_exist, @handler}} -> :ok
    end
  end

  @doc "Stops buffering and drops the buffer."
  @spec uninstall() :: :ok
  def uninstall do
    _ = :logger.remove_handler(@handler)
    if :ets.whereis(@table) != :undefined, do: :ets.delete(@table)
    :ok
  end

  @doc "The current position: entries logged after it have a greater `seq`."
  @spec mark() :: non_neg_integer()
  def mark do
    case :ets.whereis(@table) do
      :undefined -> 0
      _table -> :ets.lookup_element(@table, :seq, 2)
    end
  end

  @doc "Entries after `since` (a mark), at or above `level` (`:debug` by default), oldest first."
  @spec since(non_neg_integer(), Logger.level()) :: [map()]
  def since(since \\ 0, level \\ :debug) do
    case :ets.whereis(@table) do
      :undefined ->
        []

      _table ->
        :ets.select(@table, [{{{:entry, :"$1"}, :"$2"}, [{:>, :"$1", since}], [:"$2"]}])
        |> Enum.filter(&(Logger.compare_levels(&1.level, level) != :lt))
    end
  end

  @doc "Remembers how a reason that is shown in full reads in a file."
  @spec hide_in_files(String.t(), String.t()) :: :ok
  def hide_in_files(reason, in_files) do
    if :ets.whereis(@table) != :undefined, do: hide(next(), {reason, in_files})
    :ok
  end

  defp hide(seq, {_reason, _in_files} = pair), do: :ets.insert(@table, {{:reason, seq}, pair})

  # The place of a new entry. The oldest one goes for it.
  defp next do
    seq = :ets.update_counter(@table, :seq, 1)

    if seq > @limit do
      :ets.delete(@table, {:entry, seq - @limit})
      :ets.delete(@table, {:reason, seq - @limit})
    end

    seq
  end

  @doc """
  `term` as it may be written to a file: wherever it says in full why a window failed, the exception and
  the stacktrace, without the message.
  """
  @spec for_files(term()) :: term()
  def for_files(term) do
    case :ets.whereis(@table) != :undefined && :ets.match(@table, {{:reason, :_}, :"$1"}) do
      none when none in [false, []] ->
        term

      pairs ->
        in_files = Map.new(Enum.flat_map(pairs, fn [pair] -> [pair, quoted(pair)] end))
        replace(term, Map.keys(in_files), &Map.fetch!(in_files, &1))
    end
  end

  # As the answer of an `eval` has them, which is inspected.
  defp quoted({reason, in_files}), do: {quoted(reason), quoted(in_files)}

  defp quoted(text) do
    text = inspect(text, printable_limit: :infinity)
    binary_part(text, 1, byte_size(text) - 2)
  end

  defp replace(text, reasons, in_files) when is_binary(text),
    do: String.replace(text, reasons, in_files)

  defp replace(%{} = map, reasons, in_files) when not is_struct(map),
    do: Map.new(map, fn {key, value} -> {key, replace(value, reasons, in_files)} end)

  defp replace([_ | _] = list, reasons, in_files),
    do: Enum.map(list, &replace(&1, reasons, in_files))

  defp replace(other, _reasons, _in_files), do: other

  @doc false
  # :logger handler callback.
  def log(%{level: level, msg: msg, meta: meta}, _config) do
    if :ets.whereis(@table) != :undefined do
      seq = next()
      {module, function, line} = location(meta)
      with %{hob_reason: pair} <- meta, do: hide(seq, pair)

      :ets.insert(
        @table,
        {{:entry, seq},
         %{
           seq: seq,
           time: meta |> Map.get(:time, :os.system_time(:microsecond)) |> format_time(),
           level: level,
           message: message(msg),
           module: module,
           function: function,
           line: line
         }}
      )
    end

    :ok
  rescue
    # A handler that raises is removed by :logger; losing one entry is better. The table
    # can go between the check and the insert, and a message can be malformed chardata.
    _error in [ArgumentError, Protocol.UndefinedError] -> :ok
  end

  defp location(%{mfa: {module, function, arity}} = meta),
    do: {inspect(module), "#{function}/#{arity}", meta[:line]}

  defp location(meta), do: {nil, nil, meta[:line]}

  defp message({:string, chardata}), do: IO.chardata_to_string(chardata)
  defp message({:report, report}), do: inspect(report, limit: 50)

  defp message({format, args}) when is_list(args),
    do: format |> :io_lib.format(args) |> IO.chardata_to_string()

  defp message(other), do: inspect(other)

  defp format_time(microseconds) do
    microseconds
    |> DateTime.from_unix!(:microsecond)
    |> DateTime.to_iso8601()
  end
end
