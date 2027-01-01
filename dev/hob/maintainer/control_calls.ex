defmodule Hob.Maintainer.ControlCalls do
  @moduledoc """
  Checks the controls of `Hob.UI` that the code of a guide calls as functions, as in
  `UI.table_row(%{id: row.id})`. Those written as tags the compiler checks (`Hob.Template.Control`), but to
  it these are calls like any other.
  """

  alias Hob.Template.Control

  @doc "What is wrong with the names in the calls in `code`, a template or Elixir."
  @spec problems(String.t()) :: [String.t()]
  def problems("<" <> _ = template), do: problems(~s(~HOB"""\n<div>\n#{template}\n</div>\n"""))

  def problems(code) do
    {_ast, found} = code |> Code.string_to_quoted!() |> Macro.prewalk([], &look/2)
    Enum.reverse(found)
  end

  # What stands in the braces of a template is code too.
  defp look({:sigil_HOB, _meta, [{:<<>>, _bytes, [template]}, _modifiers]}, found) do
    env = %{__ENV__ | module: nil, versioned_vars: %{{:assigns, nil} => 1}}
    {Hob.Template.compile(template, env), found}
  end

  defp look(
         {{:., _dot, [{:__aliases__, _alias, names}, function]}, _, [{:%{}, _, pairs}]} = call,
         found
       ) do
    with :UI <- List.last(names),
         %Control{} = control <- Hob.UI.__controls__()[function],
         {_name, message} <- Control.problem(control, "UI.#{function}/1", written(pairs)) do
      {call, [message | found]}
    else
      _right -> {call, found}
    end
  end

  defp look(node, found), do: {node, found}

  defp written(pairs) do
    %{
      drawn_by: nil,
      attributes: for({name, _value} <- pairs, name != :children, do: to_string(name)),
      fixed: [],
      slots: [],
      twice: [],
      inside?: List.keymember?(pairs, :children, 0),
      text?: false,
      element?: false
    }
  end
end
