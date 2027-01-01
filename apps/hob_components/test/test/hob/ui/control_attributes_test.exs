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
        # A name that drawing takes and then loses: no window is another for it.
        lost? = name in @component.public_hidden_attrs
        if lost?, do: refute(changes?(@module, @name, @component, [{name, "b"}]))
        attributes = Enum.uniq(required(@component) ++ [name])
        problem = compile(@module, @name, attributes, @component)

        if drawn? and not lost?,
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

      assert draw(@module, @name, assigns).type == @component.tag
      assert compile(@module, @name, required, @component) == nil

      for name <- required do
        assert compile(@module, @name, required -- [name], @component) =~ "needs #{said(name)}"
        assert_raise_any(fn -> draw(@module, @name, Map.delete(assigns, name)) end)
      end

      for {slot, needed} <- @component.public_slots, needed != :optional do
        others = Keyword.delete(@component.public_slots, slot)
        without = %{@component | public_slots: others}
        assert compile(@module, @name, required, without) =~ "needs <:#{slot}>"
        assert_raise_any(fn -> draw(@module, @name, Map.delete(assigns, slot)) end)
      end
    end
  end

  for {module, name, component} <- @controls, component.public_slots != [] do
    @module module
    @name name
    @component component

    test "#{inspect(module)}.#{name}: a slot has the names that do something when it is drawn" do
      for {slot, _needed} <- @component.public_slots, name <- @names -- [:class, :style, :id] do
        # The native side reads what the schema has for the element that the slot becomes.
        part = Enum.find(@components, &(&1.tag == :"#{@component.tag}_#{slot}"))
        read = if part, do: Keyword.keys(part.attrs) ++ Keyword.values(part.events), else: []
        changes? = &changes_slot?(@module, @name, @component, slot, {name, &1})
        does_something? = name in read and Enum.any?(["b", true, 1, "trash"], changes?)

        written = ~s(#{name}={@value})
        problem = compile(@module, @name, required(@component), @component, %{slot => written})

        if does_something?,
          do: assert(problem == nil, "<:#{slot} #{name}>: #{problem}"),
          else: assert(problem =~ "a <:#{slot}> of <#{inspect(@module)}.#{@name}> has no #{name}")
      end

      # Some have an id in the tree, for tests, so all take one.
      for {slot, _needed} <- @component.public_slots do
        written = %{slot => "id={@value} class={@value} style={@value}"}
        assert compile(@module, @name, required(@component), @component, written) == nil
      end
    end

    test "#{inspect(module)}.#{name}: a slot it takes once is refused twice, as by drawing" do
      for {slot, needed} <- @component.public_slots do
        problem = compile(@module, @name, required(@component), @component, %{}, [slot])
        twice = Map.update!(assigns(@component), slot, fn [one] -> [one, other(one)] end)

        if needed == :one_or_more do
          assert problem == nil
          assert %Element{} = apply(@module, @name, [twice])
        else
          assert problem =~ "takes one <:#{slot}>"
          assert_raise_any(fn -> apply(@module, @name, [twice]) end)
        end
      end
    end
  end

  test "what stands between the tags is refused if it would show nothing, as by drawing" do
    for {module, name, component} <- @controls,
        {inside, children} <- [
          {"", []},
          {"text", ["text"]},
          {"<div />", [%Element{type: :div, children: []}]}
        ],
        # With text for a label there is none beside it.
        dropped <- [[], [:label]] do
      # Without its schema nothing is filled in for it.
      bare = Map.take(component, [:public_slots])
      drawn = component |> assigns() |> Map.drop(dropped) |> Map.put(:children, children)

      if compile(module, name, required(component) -- dropped, bare, %{}, [], inside),
        do: assert_raise_any(fn -> apply(module, name, [drawn]) end)
    end

    for {module, name, component} <- @controls do
      problem = compile(module, name, required(component), component, %{}, [], "text")
      shows? = component.children and component.public_slots == []
      label? = module.__controls__()[name].label_between_tags
      if shows? or label?, do: assert(problem == nil), else: assert(problem =~ "shows nothing")
    end
  end

  test "a field needs its control" do
    bare = %{public_slots: []}
    assert compile(UI, :field, [:label], bare) =~ "needs something between its tags"
    assert_raise_any(fn -> UI.field(%{label: "a"}) end)
    assert compile(UI, :field, [:label], bare, %{}, [], "<text>a</text>") == nil
  end

  test "both names of an event are refused where a window refuses them" do
    for {module, name, component} <- @controls, {_kind, event} <- component.events do
      on = Tag.attribute(event)
      both = ~s(#{on}={:a} #{event}="a")
      others = required(component) -- [event]

      assert compile(module, name, others, component, %{nil => both}) =~
               "has both #{on} and #{event}"

      assert compile(module, name, others, component, %{nil => ~s(#{on}={@a} #{event}={@b})}) ==
               nil

      tree = apply(module, name, [Map.merge(assigns(component), %{on => :a, event => "a"})])
      assert_raise Element.RefusedError, fn -> Hob.Window.Tree.encode(tree) end
    end
  end

  # ── Drawing ───────────────────────────────────────────────────────────────

  defp assigns(component) do
    component
    |> required()
    |> Map.new(&{&1, value(component, &1)})
    |> Map.merge(inside(component))
  end

  # Whether what reaches the native side is another with these assigns.
  defp changes?(module, name, component, more) do
    assigns = assigns(component)
    drawn(module, name, Map.merge(assigns, Map.new(more))) != drawn(module, name, assigns)
  end

  defp changes_slot?(module, name, component, slot, {attr, value}) do
    assigns = assigns(component)

    with_attrs =
      Map.update!(assigns, slot, fn [one] ->
        [%{one | attrs: Keyword.put(one.attrs, attr, value)}]
      end)

    drawn(module, name, with_attrs) not in [:refused, drawn(module, name, assigns)]
  end

  # As far as the native side. Calling the function alone lets an id be missing.
  defp draw(module, name, assigns), do: module |> apply(name, [assigns]) |> Element.to_payload()

  defp drawn(module, name, assigns) do
    draw(module, name, assigns)
  rescue
    _error in [ArgumentError, Element.RefusedError] -> :refused
  end

  # Items have to have different values.
  defp other(slot),
    do: %{slot | attrs: Enum.map(slot.attrs, fn {:value, _a} -> {:value, "b"} end)}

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
    do: %{children: [UI.table_column(%{id: "column", label: "a"})]}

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
  # `more` is written in a slot, by its name, or under nil in the control; `twice` are slots to repeat, and
  # `inside` stands beside the slots.
  defp compile(module, name, attributes, component, more \\ %{}, twice \\ [], inside \\ "") do
    tag = "#{inspect(module)}.#{name}"
    written = Enum.map_join(attributes, " ", &"#{&1}={@value}") <> " #{more[nil]}"

    slots =
      for {slot, _needed} <- component.public_slots ++ Enum.map(twice, &{&1, nil}), into: "" do
        value =
          if slot == :item and not String.contains?(more[slot] || "", "value="), do: ~s(value="a")

        "<:#{slot} #{value} #{more[slot]}>a</:#{slot}>"
      end

    control = module.__controls__()[name]

    filled =
      if control.inside == :required and inside == "" and Map.has_key?(component, :tag),
        do: "{@inside}",
        else: inside

    Hob.Template.compile("<#{tag} #{written}>#{filled}#{slots}</#{tag}>", env())
    nil
  rescue
    error in CompileError -> error.description
  end

  defp env do
    assigns = %{}
    _used = assigns

    # No module: an async test may run while its own is still being closed, and a template looks into it.
    %{__ENV__ | module: nil}
  end
end
