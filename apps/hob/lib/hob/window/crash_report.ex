defmodule Hob.Window.CrashReport do
  @moduledoc """
  Reduces crashes, messages and OTP's status reports to what can't hold assigns.

  In production, that is. In development and tests nobody is protected by it, and whoever looks for
  the mistake needs the words. So a process that has called `show_reasons/1` with `true` reports
  failures, tags and windows' names as they are. The switch is the `:dev_warnings` of
  `Hob.Windows.start_link/1`. Assigns, messages and the values of events stay out of logs either way,
  unless an exception quotes them.

  What an app's code is given, by `returned/1`, is reduced in every mode. Otherwise code that matches on
  it would work in tests and not in a release. Only an exception's message is filled in outside
  production.

  Adapted from `Mob.CrashReport`. Exceptions carry the terms they failed on: a `KeyError`'s
  message prints the map it searched, and a `FunctionClauseError`'s top stack frame holds
  the arguments. So of a crash the exception's module, the arities and the lines survive, not
  its message or arguments. `Hob.Element.RefusedError` and `Hob.Template.MissingAssignError` stay
  as they are: they only hold names from the app's code. An exit reason that isn't a crash
  keeps its atoms, so that `{:shutdown, :closed}` still says something. A message keeps its tag
  and loses its payload, atoms included: a toggle's `true` is the user's.

  The coordinator reports with this on windows that died, so it must take any term at all: if
  it raised, every window would go down with it.
  """

  import Kernel, except: [reraise: 3]

  alias Hob.Element.RefusedError
  alias Hob.Template.MissingAssignError

  defmodule RedactedError do
    @moduledoc """
    Stands in for a raised exception, so formatters still print a banner. `:exception` is its module,
    and `:message` what it said, which is `nil` in production.
    """

    defexception [:exception, :message]

    @impl true
    def message(%{exception: exception, message: nil}),
      do: "#{inspect(exception)} (message withheld: exception messages can carry assigns)"

    def message(%{exception: exception, message: message}),
      do: "#{inspect(exception)}: #{message}"
  end

  # What an element sends, and what comes from elsewhere or not yet.
  @ui_events Hob.Event.Tag.kinds() ++
               [
                 :command,
                 :menu,
                 :open_files,
                 :open_folders,
                 :save_file,
                 :open_url,
                 :open_file,
                 :show_file,
                 :window,
                 :appearance,
                 :ui_scale
               ]

  # `$` keeps it in `scrub_process/0`.
  @shown :"$hob_reasons_shown"

  @doc "Whether the calling process reports failures as they are. It doesn't until it is told to."
  @spec show_reasons(boolean()) :: :ok
  def show_reasons(show?) do
    Process.put(@shown, show? == true)
    :ok
  end

  @doc "What `show_reasons/1` was last given in this process."
  @spec reasons_shown?() :: boolean()
  def reasons_shown?, do: Process.get(@shown, false)

  @doc """
  Runs `fun`, in which failures are reported as in production: for what a person typed into a masked
  field, which nobody may read, the developer included.
  """
  @spec without_reasons((-> result)) :: result when result: term()
  def without_reasons(fun) do
    shown? = reasons_shown?()
    show_reasons(false)

    try do
      fun.()
    after
      show_reasons(shown?)
    end
  end

  @doc """
  What `format` returns, for a log, and the metadata to log it with. The metadata says how the reason
  reads in production, for what is kept in files (`Hob.Inspector.Log.for_files/1`).
  """
  @spec report((-> String.t())) :: {String.t(), Logger.metadata()}
  def report(format) do
    reason = format.()
    in_files = without_reasons(format)
    {reason, if(in_files == reason, do: [], else: [hob_reason: {reason, in_files}])}
  end

  @doc "A window's name for a log. In production its atoms only: the rest can be what a person typed."
  @spec name(term()) :: term()
  def name(name), do: if(reasons_shown?(), do: name, else: keep_atoms(name))

  @doc "Re-raises a callback's failure redacted, before it becomes the process's exit reason."
  @spec reraise(:error | :exit | :throw, term(), Exception.stacktrace()) :: no_return()
  def reraise(:error, error, stacktrace) do
    {exception, stacktrace} = caught(:error, error, stacktrace)
    :erlang.raise(:error, exception, stacktrace)
  end

  def reraise(kind, value, stacktrace) do
    :erlang.raise(:exit, caught(kind, value, stacktrace), shown(stacktrace))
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
  def reason(raw), do: if(reasons_shown?(), do: raw, else: reduce(raw))

  @doc "The reason an app's code is given: the same term in every mode, but for an exception's message."
  @spec returned(term()) :: term()
  def returned(raw), do: reduce(raw)

  defp reduce(exception) when is_exception(exception), do: wrap(exception, [])

  # `:mount` is hob's own: the callback that returned it.
  defp reduce({:bad_return_value, :mount} = reason), do: reason
  defp reduce({:bad_return_value, value}), do: {:bad_return_value, thrown(value)}

  defp reduce({error, [_ | _] = stacktrace} = raw) do
    if stacktrace?(stacktrace) do
      {wrap(error, stacktrace), strip(stacktrace)}
    else
      keep_atoms(raw)
    end
  end

  defp reduce({inner, {module, function, args}} = raw)
       when is_atom(module) and is_atom(function) do
    # A number if it was reduced before, by the process that crashed.
    arity = if proper_list?(args), do: length(args), else: args

    # A name that is no function is data.
    if arity in 0..255 and function_exported?(module, function, arity),
      do: {reduce(inner), {module, function, arity}},
      else: keep_atoms(raw)
  end

  defp reduce(raw), do: keep_atoms(raw)

  @doc "Reduces a caught failure to a reason `format/1` can log and a caller can be given."
  @spec caught(:error | :exit | :throw, term(), Exception.stacktrace()) :: term()
  def caught(:error, error, stacktrace),
    do: reason({Exception.normalize(:error, error, stacktrace), stacktrace})

  def caught(:exit, exit_reason, _stacktrace), do: reason(exit_reason)
  def caught(:throw, value, _stacktrace), do: reason({:bad_return_value, value})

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
  def format(exit_reason), do: formatted(fn -> exit_reason |> reason() |> text() end)

  defp text({error, stacktrace} = other) when is_list(stacktrace) do
    if stacktrace?(stacktrace) and (stacktrace != [] or is_exception(error)),
      do: Exception.format(:error, error, stacktrace),
      else: inspect(other)
  end

  defp text(other), do: inspect(other)

  # An unreduced term can be anything, and what looks like a stacktrace can fail to print.
  defp formatted(fun) do
    if reasons_shown?() do
      try do
        fun.()
      catch
        _kind, _reason -> formatted_reduced(fun)
      end
    else
      fun.()
    end
  end

  defp formatted_reduced(fun) do
    show_reasons(false)
    fun.()
  after
    show_reasons(true)
  end

  @doc "Formats a caught `{kind, raw_reason, stacktrace}` failure safely for logging."
  @spec format_caught(:error | :exit | :throw, term(), Exception.stacktrace()) :: String.t()
  def format_caught(:error, error, stacktrace) do
    formatted(fn ->
      {exception, stacktrace} = caught(:error, error, stacktrace)
      Exception.format(:error, exception, stacktrace)
    end)
  end

  def format_caught(:exit, exit_reason, stacktrace) do
    formatted(fn -> Exception.format(:exit, reason(exit_reason), shown(stacktrace)) end)
  end

  def format_caught(:throw, value, stacktrace) do
    formatted(fn ->
      {:bad_return_value, value} = caught(:throw, value, stacktrace)
      Exception.format(:throw, value, shown(stacktrace))
    end)
  end

  @doc "Redacts a message for logs, keeping only framework tags and atom UI event tags."
  @spec message(term()) :: term()
  def message(msg) when is_atom(msg), do: msg
  def message({:hob_events, id}) when is_integer(id), do: {:hob_events, id}
  def message({:"$gen_cast", request}), do: {:"$gen_cast", message(request)}
  def message({:"$gen_call", _from, request}), do: {:"$gen_call", :redacted, message(request)}

  def message({event, tag}) when event in @ui_events do
    {event, tag(tag)}
  end

  def message({event, tag, _payload}) when event in @ui_events do
    {event, tag(tag), :redacted}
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

  defp tag(tag), do: if(is_atom(tag) or reasons_shown?(), do: tag, else: :redacted)

  defp tag_only(msg) do
    [tag | rest] = Tuple.to_list(msg)
    List.to_tuple([tag | Enum.map(rest, fn _ -> :redacted end)])
  end

  defp keep_atoms(term) when is_atom(term), do: term

  defp keep_atoms(term) when is_tuple(term) and tuple_size(term) > 0 and is_atom(elem(term, 0)) do
    term |> Tuple.to_list() |> Enum.map(&keep_atoms/1) |> List.to_tuple()
  end

  defp keep_atoms(_term), do: :redacted

  defp wrap(%RedactedError{} = redacted, _stacktrace), do: redacted

  # Their own words are safe.
  defp wrap(%RefusedError{} = refused, _stacktrace), do: refused
  defp wrap(%MissingAssignError{} = missing, _stacktrace), do: missing

  defp wrap(error, stacktrace) do
    exception = Exception.normalize(:error, error, stacktrace)
    message = if reasons_shown?(), do: Exception.message(exception)
    %RedactedError{exception: exception.__struct__, message: message}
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

  defp shown(stacktrace), do: if(reasons_shown?(), do: stacktrace, else: strip(stacktrace))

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
      {:file, file} -> source_file?(file)
      {:line, line} -> is_integer(line)
      _other -> false
    end)
  end

  defp source_file?(file) do
    :io_lib.printable_unicode_list(file) and
      List.to_string(file) =~ ~r/\A\S+\.(ex|exs|eex|erl|hrl|yrl|xrl)\z/
  end

  defp arity(args) when is_list(args), do: length(args)
  defp arity(arity), do: arity
end
