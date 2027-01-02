defmodule Hob.Maintainer.ControlsPageTest do
  use ExUnit.Case, async: true

  alias Hob.Event.Tag
  alias Hob.Maintainer.ControlsPage
  alias Hob.Maintainer.Paths

  setup_all do
    page = ControlsPage.generate()

    sections =
      for section <- page |> String.split("\n### ") |> tl(), into: %{} do
        [heading, body] = String.split(section, "\n", parts: 2)
        {heading, body}
      end

    %{page: page, sections: sections}
  end

  test "the page in the package is what the controls are", %{page: page} do
    assert File.read!(Path.join(Paths.root(), ControlsPage.path())) == page,
           "run mix hob.controls"
  end

  # An agent looks for a name, and has to find each one that the compiler takes in a window.
  test "every control has all its attributes, events and slots", %{sections: sections} do
    for {module, tag} <- [{Hob.UI, "."}, {Hob.UI.Overlay, "Overlay."}],
        {name, control} <- module.__controls__() do
      section = Map.fetch!(sections, "`<#{tag}#{name}>`")
      slots = Enum.flat_map(control.slots, fn {_slot, its} -> its.attributes end)

      for attribute <- control.attributes ++ slots,
          do: assert(section =~ "`#{Tag.attribute(attribute) || attribute}`")

      for {slot, _its} <- control.slots, do: assert(section =~ "Slot `<:#{slot}>`")
      refute section =~ "phx-"
    end
  end

  # What the page doesn't call needed can be left out. A table's columns aren't attributes.
  test "a control draws with only what is needed" do
    child = %Hob.Element{type: :div, attrs: [], children: []}
    values = %{options: ["x"], runs: [], sizes: [200, 200], content_width: 10, content_height: 10}

    for {name, control} <- Map.drop(Hob.UI.__controls__(), [:data_table, :icon]) do
      children = if control.inside == :required, do: %{children: children(name, child)}, else: %{}
      needed = Map.new(control.required, &{&1, Map.get(values, &1, "x")})
      assert %Hob.Element{} = apply(Hob.UI, name, [Map.merge(needed, children)])
    end
  end

  defp children(:split, child), do: [child, child]
  defp children(_name, child), do: [child]

  test "it says what is needed, what a value may be, and how an event arrives", %{
    sections: sections
  } do
    button = sections["`<.button>`"]
    assert button =~ ~r/\| \*\*`label`\*\* \| text \| needed \|/
    assert button =~ ~r/\| `variant` \| .*`"danger"`.* \|  \|/
    assert button =~ "| `disabled` | `true` or `false` | `false` |"
    assert button =~ "`{:click, tag, info}`"
    assert button =~ "Text between its tags is its `label`"

    assert sections["`<.input>`"] =~
             ~r/\*\*`on_change`\*\* \| a tag; arrives as `{:change, tag, value}`/

    assert sections["`<.slider>`"] =~ "| `max` | a number | `100.0` |"
    assert sections["`<.icon>`"] =~ "needed, or `file`"
    assert sections["`<Overlay.dropdown_menu>`"] =~ "Slot `<:item>`, needed, as many as you like:"
  end
end
