defmodule Hob.Maintainer.ControlAttributes do
  @moduledoc """
  Looks at the attributes of the controls of `Hob.UI` in the code of a guide, without running it: names a
  control doesn't have, and those it can't be without. What they are comes from the schema.

  It finds controls in templates, as `<UI.button>` and as `<.button>`, and in code, as `UI.button(%{...})`.
  """

  alias Hob.Components.Schema
  alias Hob.Event.Tag
  alias Phoenix.LiveView.TagEngine.Parser

  @components Map.new(Schema.components(), &{Atom.to_string(&1.tag), &1})
  # These show their label, and take it from between their tags too.
  @labelled ~w(button checkbox switch sidebar_item table_column separator)
  @directives ~w(:if :else :for :key)
  # `Hob.UI.field/1` draws nothing of its own, so it isn't in the schema.
  @field {~w(label help error required), ["label"], []}

  @doc "What is wrong with the controls in `code`, a template or Elixir."
  @spec problems(String.t()) :: [String.t()]
  def problems("<" <> _ = template), do: in_template(template)
  def problems(code), do: code |> Code.string_to_quoted!() |> in_code()

  defp in_code(ast) do
    {_ast, found} = Macro.prewalk(ast, [], &{&1, in_node(&1) ++ &2})
    found
  end

  defp in_node({:sigil_HOB, _meta, [{:<<>>, _bytes, [template]}, _modifiers]}),
    do: in_template(template)

  defp in_node(
         {{:., _dot, [{:__aliases__, _alias, aliases}, name]}, _meta, [{:%{}, _map, pairs}]}
       ) do
    if List.last(aliases) == :UI,
      do: check(Atom.to_string(name), for({key, _value} <- pairs, do: to_string(key)), false),
      else: []
  end

  defp in_node(_other), do: []

  defp in_template(template) do
    %Parser{nodes: nodes} =
      Parser.parse!(template,
        caller: __ENV__,
        file: "guide",
        tag_handler: Hob.Template.Engine,
        strip_eex_comments: true
      )

    Enum.flat_map(nodes, &in_element/1)
  end

  defp in_element({:block, type, name, attrs, children, _open, _close}),
    do: element(type, name, attrs, children != []) ++ Enum.flat_map(children, &in_element/1)

  defp in_element({:self_close, type, name, attrs, _meta}), do: element(type, name, attrs, false)
  defp in_element({:body_expr, code, _meta}), do: in_expression(code)
  defp in_element(_text), do: []

  defp element(type, name, attrs, children?) do
    names = for {name, _value, _meta} <- attrs, do: name

    values =
      for {_name, {:expr, code, _meta}, _attr_meta} <- attrs, do: in_expression(code)

    checked =
      case {type, name |> String.split(".") |> Enum.reverse()} do
        {:remote_component, [name, module | _rest]} when module in ["UI", "Overlay"] ->
          check(name, names, children?)

        {:local_component, [name | _rest]} ->
          check(name, names, children?)

        _another ->
          []
      end

    checked ++ Enum.concat(values)
  end

  # `:for={a <- b}` and the like are code too.
  defp in_expression(code) do
    case Code.string_to_quoted(code) do
      {:ok, ast} -> in_code(ast)
      {:error, _syntax} -> []
    end
  end

  # A function that no control has the name of is the app's own.
  defp check(control, names, children?) do
    case rules(control) do
      nil ->
        []

      {known, required, events} ->
        given = given(control, names, children?)
        unheard = for event <- events, Atom.to_string(event) not in given, do: on(event)

        for(
          name <- names -- ["class", "style", "children" | @directives],
          name not in known,
          do: "has no #{name}"
        )
        |> Enum.concat(for name <- (required ++ unheard) -- given, do: "needs #{name}")
        |> Enum.map(&"UI.#{control} #{&1}")
    end
  end

  # `:key` is the id, and a label may stand between the tags.
  defp given(control, names, children?) do
    id = if ":key" in names, do: ["id"], else: []
    label = if children? and control in @labelled, do: ["label"], else: []
    id ++ label ++ names
  end

  defp rules("field"), do: @field

  defp rules(control) do
    with %{} = component <- @components["ui_" <> control] do
      attrs = Keyword.drop(component.attrs, component.public_hidden_attrs)
      events = Keyword.values(component.events)
      known = Keyword.keys(attrs) ++ events

      required =
        for({name, :required_string} <- attrs, do: name) ++ component.public_required_attrs

      {Enum.map(known, &Atom.to_string/1) ++ Enum.map(events, &on/1),
       Enum.uniq(["id" | Enum.map(required, &Atom.to_string/1)]), component.required_events}
    end
  end

  defp on(event), do: event |> Tag.attribute() |> to_string()
end
