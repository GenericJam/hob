defmodule Hob.UI.ControlAttributesTest do
  @moduledoc """
  A template knows the attributes of every control when it is compiled. Here each control of `Hob.UI` and
  `Hob.UI.Overlay` is compiled with every name there is, as the schema has them, and the answer compared
  with what drawing it would say. No name is written by hand, so a new control is tested too.
  """
  use ExUnit.Case, async: true

  alias Hob.Components.Schema
  alias Hob.Element
  alias Hob.Event.Tag
  alias Hob.Schema.Component
  alias Hob.Template.Component.Slot
  alias Hob.UI
  alias Hob.UI.Overlay

  @components Hob.Schema.Surfaces.components() ++ Schema.components()

  @controls for module <- [UI, Overlay],
                component <- @components,
                "ui_" <> name = Atom.to_string(component.tag),
                Code.ensure_loaded!(module) &&
                  function_exported?(module, String.to_atom(name), 1),
                do: {module, String.to_atom(name), component}

  @names @components
         |> Enum.flat_map(&(Keyword.keys(&1.attrs) ++ Keyword.values(&1.events)))
         |> Enum.concat(Keyword.keys(Tag.names()))
         |> Enum.concat([:class, :style, :colour])
         |> Enum.uniq()

  test "every control of the schema is checked" do
    drawn = for {_module, _name, component} <- @controls, do: component.tag
    parts = for tag <- drawn, slot <- [:trigger, :content, :item], do: :"#{tag}_#{slot}"
    assert Enum.map(@components, & &1.tag) -- (drawn ++ parts) == []

    for {module, name, _component} <- @controls, do: assert(module.__controls__()[name])
  end

  for {module, name, component} <- @controls do
    @module module
    @name name
    @component component

    test "#{inspect(module)}.#{name}: a name is refused exactly when drawing would refuse it" do
      slots = Keyword.keys(@component.public_slots)

      for name <- @names do
        drawn? = not unsupported?(@component.tag, name, slots)
        hidden? = name in @component.public_hidden_attrs
        attributes = Enum.uniq(required(@component) ++ [name])
        problem = compile(@module, @name, attributes, @component)

        if drawn? and not hidden?,
          do: assert(problem == nil, "#{name}: #{problem}"),
          else: assert(problem =~ "has no #{name}")
      end
    end

    test "#{inspect(module)}.#{name}: with all it can have, it compiles" do
      events = Keyword.values(@component.events)
      attributes = Keyword.keys(@component.attrs) -- @component.public_hidden_attrs
      assert compile(@module, @name, attributes ++ events, @component) == nil
      on = Enum.map(events, &Tag.attribute/1)
      assert compile(@module, @name, attributes ++ on, @component) == nil
    end

    test "#{inspect(module)}.#{name}: what it needs is what drawing needs" do
      required = required(@component)
      assigns = Map.new(required, &{&1, value(@component, &1)}) |> Map.merge(inside(@component))

      assert %Element{} = apply(@module, @name, [assigns])
      assert compile(@module, @name, required, @component) == nil

      for name <- required do
        assert compile(@module, @name, required -- [name], @component) =~ "needs #{said(name)}"
        assert_raise_any(fn -> apply(@module, @name, [Map.delete(assigns, name)]) end)
      end

      for {slot, needed} <- @component.public_slots, needed != :optional do
        others = Keyword.delete(@component.public_slots, slot)
        without = %{@component | public_slots: others}
        assert compile(@module, @name, required, without) =~ "needs <:#{slot}>"
        assert_raise_any(fn -> apply(@module, @name, [Map.delete(assigns, slot)]) end)
      end
    end
  end

  # ── Drawing ───────────────────────────────────────────────────────────────

  defp unsupported?(tag, name, slots) do
    Schema.validate_component_assigns!(%{name => nil}, tag, slots)
    false
  rescue
    error in ArgumentError -> Exception.message(error) =~ "unsupported attributes"
    error in Element.RefusedError -> Exception.message(error) =~ " on a "
  end

  defp assert_raise_any(draw) do
    draw.()
    flunk("it was drawn")
  rescue
    error in [ArgumentError, Element.RefusedError, KeyError] -> error
  end

  # ── What a control needs, from its schema ─────────────────────────────────

  defp required(component),
    do: Component.required_attrs(component) ++ component.required_events

  defp said(name), do: if(on = Tag.attribute(name), do: "#{on} or #{name}", else: name)

  defp value(component, name) do
    case component.attrs[name] do
      {:default, _type, default} -> default
      type when type in [:radio_options, :select_options] -> ["one"]
      :rich_text_runs -> []
      _text_or_event -> if name == :value, do: "one", else: "a"
    end
  end

  defp inside(%{tag: :ui_split}), do: %{children: [text(), text()], sizes: [100, 100]}

  defp inside(%{tag: :ui_data_table}),
    do: %{children: [UI.table_column(%{id: "a", label: "a"})]}

  defp inside(%{tag: :ui_pan_zoom}), do: %{children: [text()]}

  defp inside(%{public_slots: slots}) do
    for {name, _needed} <- slots, into: %{} do
      attrs = if name == :item, do: [value: "a"], else: []
      {name, [%Slot{attrs: attrs, children: ["a"]}]}
    end
  end

  defp text, do: %Element{type: :text, children: ["a"]}

  # ── Compiling ─────────────────────────────────────────────────────────────

  # The message of the compile error, or nil.
  defp compile(module, name, attributes, component) do
    tag = "#{inspect(module)}.#{name}"
    written = Enum.map_join(attributes, " ", &"#{&1}={@value}")

    slots =
      for {slot, _needed} <- component.public_slots, into: "" do
        value = if slot == :item, do: ~s( value="a"), else: ""
        "<:#{slot}#{value}>a</:#{slot}>"
      end

    Hob.Template.compile("<#{tag} #{written}>#{slots}</#{tag}>", env())
    nil
  rescue
    error in CompileError -> error.description
  end

  defp env do
    assigns = %{}
    _used = assigns
    __ENV__
  end
end
