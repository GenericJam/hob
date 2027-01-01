defmodule Hob.Template.Classes do
  @moduledoc """
  Looks at the classes that stand in a template while it compiles, and warns of those hob doesn't know.

  A warning and no error, because hob's list of classes grows. `config :hob, :unknown_classes` can make
  it an error, or `:keep` them in silence. A class that is put together from parts, or comes from an
  assign, is known only when the window is drawn, and is looked at there.
  """

  alias Hob.Element.Places
  alias Hob.Tailwind
  alias Hob.Tailwind.UnknownClass

  @doc "Takes the attributes as the parser gives them."
  @spec check([tuple()], Macro.Env.t()) :: :ok
  def check(attrs, caller) do
    for {"class", value, meta} <- attrs,
        {text, line, column} <- written(value, meta),
        {class, row, at} <- unknown(text),
        do:
          tell(
            Tailwind.policy(true),
            UnknownClass.message(class),
            place(caller, line + row, column, row, at)
          )

    :ok
  end

  @doc "Whether one of the classes written there makes the element scroll."
  @spec scrolls?([tuple()]) :: boolean()
  def scrolls?(attrs) do
    Enum.any?(
      for(
        {"class", value, meta} <- attrs,
        {text, _line, _column} <- written(value, meta),
        do: text
      ),
      fn
        text -> Places.scrolls?(Tailwind.normalize(text).style)
      end
    )
  end

  @doc """
  Warns of a class that makes an element scroll where it does nothing. `inside` says what is in the one that
  is `called` so: `:scrolls` by itself, something `:inside` that can, or `nil`.
  """
  @spec refuse_scrolling([tuple()], {String.t(), :scrolls | :inside | nil}, Macro.Env.t()) :: :ok
  def refuse_scrolling(attrs, {called, inside}, caller) do
    for {"class", value, meta} <- attrs,
        {text, line, _column} <- written(value, meta),
        class <- String.split(text, ~r/\s+/, trim: true),
        Places.scrolls?(Tailwind.normalize(class).style) do
      instead =
        case inside do
          :scrolls -> ": it scrolls by itself"
          :inside -> ~s(: put what is in it into a <div class="#{class}">)
          nil -> ""
        end

      tell(Tailwind.policy(true), "#{class} does nothing on a #{called}#{instead}",
        file: caller.file,
        line: line,
        module: caller.module
      )
    end

    :ok
  end

  defp tell(:keep, _message, _place), do: :ok
  defp tell(:warn, message, place), do: IO.warn(message, place)

  defp tell(:error, message, place),
    do: raise(CompileError, file: place[:file], line: place[:line], description: message)

  # Each once, with the line of the text it is in and how far into that line.
  defp unknown(text) do
    rows = text |> String.split("\n") |> Enum.with_index()

    for class <- Enum.uniq(Tailwind.normalize(text).unknown) do
      {line, row} = Enum.find(rows, fn {line, _row} -> class in String.split(line, ~r/\s+/) end)
      [before | _rest] = Regex.split(~r/(?<!\S)#{Regex.escape(class)}(?!\S)/, line, parts: 2)
      {class, row, String.length(before)}
    end
  end

  # How far the later lines of a text are indented in the file isn't known here.
  defp place(caller, line, column, row, at) do
    place = [
      file: caller.file,
      line: line,
      module: caller.module,
      function: caller.function,
      column: if(column && row == 0, do: column + at)
    ]

    Enum.reject(place, &match?({_name, nil}, &1))
  end

  # Each text that is a class attribute, or an entry of its list, as a whole.
  defp written({:string, text, _meta}, meta),
    do: [{text, meta[:line], meta[:column] && meta[:column] + String.length(~s(class="))}]

  defp written({:expr, code, meta}, _attribute) do
    options = [
      line: meta[:line],
      column: meta[:column],
      columns: true,
      # It is parsed again when it is compiled.
      emit_warnings: false,
      literal_encoder: fn literal, meta -> {:ok, {:__block__, meta, [literal]}} end
    ]

    case Code.string_to_quoted(code, options) do
      {:ok, ast} -> texts(ast)
      {:error, _told_when_it_is_compiled} -> []
    end
  end

  defp written(_none, _meta), do: []

  # Only where the value of the whole expression can come from. What is compared, matched or handed to
  # a function is no class.
  defp texts({:__block__, meta, [text]}) when is_binary(text),
    do: [{text, meta[:line], meta[:column] && meta[:column] + 1}]

  defp texts({:__block__, _meta, [entries]}) when is_list(entries),
    do: Enum.flat_map(entries, &texts/1)

  defp texts({:__block__, _meta, [_ | _] = several}), do: several |> List.last() |> texts()

  defp texts({:sigil_w, _sigil, [{:<<>>, meta, [text]}, modifiers]})
       when is_binary(text) and modifiers in [[], ~c"s"],
       do: [{text, meta[:line], meta[:column] && meta[:column] + String.length("~w(")}]

  defp texts({operator, _meta, [_condition, value]}) when operator in [:&&, :and],
    do: texts(value)

  defp texts({operator, _meta, [left, right]}) when operator in [:||, :or, :++],
    do: Enum.flat_map([left, right], &texts/1)

  defp texts({name, _meta, [_condition, branches]}) when name in [:if, :unless, :case],
    do: branches(branches)

  defp texts({:cond, _meta, [branches]}), do: branches(branches)
  defp texts(_known_when_it_runs), do: []

  defp branches(branches) when is_list(branches) do
    Enum.flat_map(branches, fn
      {_do_or_else, clauses} when is_list(clauses) ->
        for {:->, _meta, [_pattern, value]} <- clauses, text <- texts(value), do: text

      {_do_or_else, value} ->
        texts(value)
    end)
  end

  defp branches(_written_in_another_way), do: []
end
