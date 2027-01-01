defmodule Hob.Template.Classes do
  @moduledoc """
  Looks at the classes that stand in a template while it compiles, and warns of those hob doesn't know.

  A warning and no error, because hob's list of classes grows. `config :hob, :unknown_classes` can make
  it an error, or `:keep` them in silence. A class that is put together from parts, or comes from an
  assign, is known only when the window is drawn, and is looked at there.
  """

  alias Hob.Tailwind
  alias Hob.Tailwind.UnknownClass

  @doc "Takes the attributes as the parser gives them."
  @spec check([tuple()], Macro.Env.t()) :: :ok
  def check(attrs, caller) do
    for {"class", value, meta} <- attrs,
        {text, line} <- written(value, meta[:line] || caller.line),
        {row, offset} <- Enum.with_index(String.split(text, "\n")),
        class <- Tailwind.normalize(row).unknown,
        do: tell(Tailwind.policy(true), class, %{caller | line: line + offset})

    :ok
  end

  defp tell(:keep, _class, _env), do: :ok
  defp tell(:warn, class, env), do: IO.warn(UnknownClass.message(class), env)

  defp tell(:error, class, env) do
    raise CompileError,
      file: env.file,
      line: env.line,
      description: UnknownClass.message(class)
  end

  # Each text that is a class attribute, or an entry of its list, as a whole.
  defp written({:string, text, _meta}, line), do: [{text, line}]

  defp written({:expr, code, meta}, line) do
    encoder = fn literal, meta -> {:ok, {:__block__, meta, [literal]}} end

    case Code.string_to_quoted(code, line: meta[:line] || line, literal_encoder: encoder) do
      {:ok, ast} -> texts(ast)
      {:error, _told_when_it_is_compiled} -> []
    end
  end

  defp written(_none, _line), do: []

  # Only where the value of the whole expression can come from. What is compared, matched or handed to
  # a function is no class.
  defp texts({:__block__, meta, [text]}) when is_binary(text), do: [{text, meta[:line]}]

  defp texts({:__block__, _meta, [entries]}) when is_list(entries),
    do: Enum.flat_map(entries, &texts/1)

  defp texts({:__block__, _meta, [_ | _] = several}), do: several |> List.last() |> texts()

  defp texts({:sigil_w, _sigil, [{:<<>>, meta, [text]}, modifiers]})
       when is_binary(text) and modifiers in [[], ~c"s"],
       do: [{text, meta[:line]}]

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
