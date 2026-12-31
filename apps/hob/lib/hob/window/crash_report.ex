defmodule Hob.Window.CrashReport do
  @moduledoc """
  Reduces crashes, messages and OTP's status reports to what can't hold assigns.

  Adapted from `Mob.CrashReport`. Exceptions carry the terms they failed on: a `KeyError`'s
  message prints the map it searched, and a `FunctionClauseError`'s top stack frame holds
  the arguments. So of a crash the exception's module, the arities and the lines survive, not
  its message or arguments. `Hob.Element.RefusedError` and `Hob.Template.MissingAssignError` keep
  their messages, which only hold names from the app's code. An exit reason that isn't a crash
  keeps its atoms, so that `{:shutdown, :closed}` still says something. A message keeps its tag
  and loses its payload, atoms included: a toggle's `true` is the user's.

  The coordinator reports with this on windows that died, so it must take any term at all: if
  it raised, every window would go down with it.
  """

  import Kernel, except: [reraise: 3]

  alias Hob.Element.RefusedError
  alias Hob.Template.MissingAssignError

  defmodule RedactedError do
    @moduledoc "Stands in for a raised exception, so formatters still print a banner."

    defexception [:exception, :message]

    @impl true
    def message(%{message: message}) when message != nil, do: message

    def message(%{exception: exception}) do
      "#{inspect(exception)} (message withheld: exception messages can carry assigns)"
    end
  end

  @ui_events [
    :click,
    :change,
    :submit,
    :select,
    :focus,
    :blur,
    :keydown,
    :keyup,
    :drop,
    :command,
    :menu,
    :scroll,
    :pointer,
    :window,
    :appearance,
    :ui_scale
  ]

  @doc "Re-raises a callback's failure redacted, before it becomes the process's exit reason."
  @spec reraise(:error | :exit | :throw, term(), Exception.stacktrace()) :: no_return()
  def reraise(:error, error, stacktrace) do
    :erlang.raise(:error, redact_exception(error, stacktrace), strip(stacktrace))
  end

  def reraise(kind, value, stacktrace) do
    :erlang.raise(:exit, caught(kind, value, stacktrace), strip(stacktrace))
  end

  @doc """
  Empties the mailbox and deletes non-`$` dictionary keys before `proc_lib` reads them.

  `$`-keys such as `$logger_metadata$` and `$process_label` stay because OTP and the
  app explicitly placed them there for logging.
  """
  @spec scrub_process() :: :ok
  def scrub_process do
    flush()

    for {key, _value} <- Process.get(), not reserved_key?(key), do: Process.delete(key)
    :ok
  end

  @doc "Reduces an exit reason to terms that cannot carry assigns or call arguments."
  @spec reason(term()) :: term()
  def reason(exception) when is_exception(exception), do: redact_exception(exception, [])

  def reason({error, [_ | _] = stacktrace} = raw) do
    if stacktrace?(stacktrace) do
      {redact_exception(error, stacktrace), strip(stacktrace)}
    else
      keep_atoms(raw)
    end
  end

  def reason({inner, {module, function, args}} = raw)
      when is_atom(module) and is_atom(function) do
    cond do
      proper_list?(args) ->
        {reason(inner), {module, function, length(args)}}

      # Reduced before, by the process that crashed. A name that is no function is data.
      args in 0..255 and function_exported?(module, function, args) ->
        {reason(inner), {module, function, args}}

      true ->
        keep_atoms(raw)
    end
  end

  def reason(raw), do: keep_atoms(raw)

  @doc "Reduces a caught failure to a reason `format/1` can log and a caller can be given."
  @spec caught(:error | :exit | :throw, term(), Exception.stacktrace()) :: term()
  def caught(:error, error, stacktrace),
    do: {redact_exception(error, stacktrace), strip(stacktrace)}

  def caught(:exit, exit_reason, _stacktrace), do: reason(exit_reason)
  def caught(:throw, value, _stacktrace), do: {:bad_return_value, thrown(value)}

  @doc "Reduces the reason of an `{:error, reason}`; any other result is returned as it is."
  @spec error(term()) :: term()
  def error({:error, error_reason}), do: {:error, reason(error_reason)}
  def error(other), do: other

  @doc "Returns true for the reasons a process stops with on purpose, as OTP supervisors do."
  @spec stopped?(term()) :: boolean()
  def stopped?(exit_reason) when exit_reason in [:normal, :shutdown], do: true
  def stopped?({:shutdown, _detail}), do: true
  def stopped?(_exit_reason), do: false

  @doc "Formats a failure as a safe log string without leaking assigns or payloads."
  @spec format(term()) :: String.t()
  def format(exit_reason) do
    case reason(exit_reason) do
      {%RedactedError{} = exception, stacktrace} when is_list(stacktrace) ->
        Exception.format(:error, exception, stacktrace)

      other ->
        inspect(other)
    end
  end

  @doc "Formats a caught `{kind, raw_reason, stacktrace}` failure safely for logging."
  @spec format_caught(:error | :exit | :throw, term(), Exception.stacktrace()) :: String.t()
  def format_caught(:error, error, stacktrace) do
    Exception.format(:error, redact_exception(error, stacktrace), strip(stacktrace))
  end

  def format_caught(:exit, exit_reason, stacktrace) do
    Exception.format(:exit, reason(exit_reason), strip(stacktrace))
  end

  def format_caught(:throw, value, stacktrace) do
    Exception.format(:throw, thrown(value), strip(stacktrace))
  end

  @doc "Redacts a message for logs, keeping only framework tags and atom UI event tags."
  @spec message(term()) :: term()
  def message(msg) when is_atom(msg), do: msg
  def message({:hob_events, id}) when is_integer(id), do: {:hob_events, id}
  def message({:"$gen_cast", request}), do: {:"$gen_cast", message(request)}
  def message({:"$gen_call", _from, request}), do: {:"$gen_call", :redacted, message(request)}

  # The key itself, not a tag from the source.
  def message({event, _key}) when event in [:keydown, :keyup], do: {event, :redacted}

  def message({event, tag}) when event in @ui_events do
    {event, name(tag)}
  end

  def message({event, tag, _payload}) when event in @ui_events do
    {event, name(tag), :redacted}
  end

  def message(msg) when is_tuple(msg) and tuple_size(msg) > 0 and is_atom(elem(msg, 0)) do
    tag_only(msg)
  end

  def message(_msg), do: :redacted

  @doc "Returns true when `msg` has the shape of a native UI event."
  @spec ui_event?(term()) :: boolean()
  def ui_event?({event, _tag}) when event in @ui_events, do: true
  def ui_event?({event, _tag, _payload}) when event in @ui_events, do: true
  def ui_event?(_msg), do: false

  @doc """
  Redacts what OTP's crash report and `:sys.get_status/1` print of a server.

  `summary` is printed for the server's state. The caller builds it from what is safe
  rather than removing what isn't, so a new state field can't leak by being forgotten.
  """
  @spec format_status(map(), map()) :: map()
  def format_status(status, summary) do
    Map.new(status, fn
      {:state, _state} -> {:state, summary}
      {:message, msg} -> {:message, message(msg)}
      {:reason, exit_reason} -> {:reason, reason(exit_reason)}
      {:log, _log} -> {:log, []}
      {:queue, queue} when is_list(queue) -> {:queue, Enum.map(queue, &message/1)}
      other -> other
    end)
  end

  defp flush do
    receive do
      _msg -> flush()
    after
      0 -> :ok
    end
  end

  defp reserved_key?(key) when is_atom(key), do: String.starts_with?(Atom.to_string(key), "$")
  defp reserved_key?(_key), do: false

  defp thrown(value) when is_tuple(value) and tuple_size(value) > 0 and is_atom(elem(value, 0)),
    do: tag_only(value)

  defp thrown(_value), do: :redacted

  defp name(tag) when is_atom(tag), do: tag
  defp name(_tag), do: :redacted

  defp tag_only(msg) do
    [tag | rest] = Tuple.to_list(msg)
    List.to_tuple([tag | Enum.map(rest, fn _ -> :redacted end)])
  end

  defp keep_atoms(term) when is_atom(term), do: term

  defp keep_atoms(term) when is_tuple(term) and tuple_size(term) > 0 and is_atom(elem(term, 0)) do
    term |> Tuple.to_list() |> Enum.map(&keep_atoms/1) |> List.to_tuple()
  end

  defp keep_atoms(_term), do: :redacted

  defp redact_exception(%RedactedError{} = redacted, _stacktrace), do: redacted

  # Their own words are safe.
  defp redact_exception(%RefusedError{message: message}, _stacktrace),
    do: %RedactedError{exception: RefusedError, message: message}

  defp redact_exception(%MissingAssignError{} = error, _stacktrace),
    do: %RedactedError{exception: MissingAssignError, message: Exception.message(error)}

  defp redact_exception(error, stacktrace) do
    exception = Exception.normalize(:error, error, stacktrace)
    %RedactedError{exception: exception.__struct__}
  end

  defp stacktrace?([]), do: true
  defp stacktrace?([frame | rest]), do: frame?(frame) and stacktrace?(rest)
  defp stacktrace?(_improper_tail), do: false

  defp frame?({module, function, arity_or_args, location})
       when is_atom(module) and is_atom(function),
       do: arity?(arity_or_args) and Keyword.keyword?(location)

  defp frame?({fun, arity_or_args, location}) when is_function(fun),
    do: arity?(arity_or_args) and Keyword.keyword?(location)

  defp frame?(_frame), do: false

  defp arity?(arity), do: is_integer(arity) or proper_list?(arity)

  defp proper_list?(term), do: is_list(term) and not List.improper?(term)

  defp strip(stacktrace), do: Enum.map(stacktrace, &strip_frame/1)

  defp strip_frame({module, function, arity_or_args, location}) do
    {module, function, arity(arity_or_args), location(location)}
  end

  defp strip_frame({fun, arity_or_args, location}) do
    {fun, arity(arity_or_args), location(location)}
  end

  # An app can exit with a stacktrace of its own making, holding anything.
  defp location(location) do
    Enum.filter(location, fn
      {:file, file} -> :io_lib.printable_unicode_list(file)
      {:line, line} -> is_integer(line)
      _other -> false
    end)
  end

  defp arity(args) when is_list(args), do: length(args)
  defp arity(arity), do: arity
end
