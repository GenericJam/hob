defmodule Hob.Maintainer.ControlsPage do
  @moduledoc """
  Makes the guide "All controls" from what the compiler checks a template against
  (`c:Hob.Template.Control.__controls__/0`), and from the schema, which knows the values.

  An agent has the sources of its dependencies and no HexDocs. Without the page it reads the schema for the
  name of an attribute.
  """

  alias Hob.Event.Tag
  alias Hob.Template.Control

  @path "apps/hob/guides/ui/all-controls.md"

  # These are put together from elements, so the schema has no types for them.
  @by_hand %{
    field: %{label: :string, help: :string, error: :string, required: :boolean},
    icon: %{id: :string, name: :icon, file: :icon_file, label: :string}
  }

  @doc "Where the page is, from the root of the repository."
  @spec path() :: Path.t()
  def path, do: @path

  @doc "The page as it has to be."
  @spec generate() :: String.t()
  def generate do
    components =
      Map.new(
        Hob.Schema.Surfaces.components() ++ Hob.Components.Schema.components(),
        fn component ->
          {Atom.to_string(component.tag), component}
        end
      )

    for({module, heading, written} <- modules(), do: part(module, heading, written, components))
    |> then(&[intro() | &1])
    |> IO.iodata_to_binary()
  end

  defp modules do
    [
      {Hob.UI, "Hob.UI", "`import Hob.UI` lets you write `<.button>`."},
      {Hob.UI.Overlay, "Hob.UI.Overlay",
       "`alias Hob.UI.Overlay` lets you write `<Overlay.dialog>`. They have slots, which stand between " <>
         "their tags."}
    ]
  end

  defp intro do
    """
    # All controls

    <!-- Made by `mix hob.controls` from what the compiler knows. Don't edit it. -->

    Every control, each attribute it takes, and the values. The compiler refuses a name that isn't here. What
    they are for is in [Forms and controls](forms-and-controls.html),
    [Collections and data views](collections-and-data-views.html) and
    [Overlays and menus](overlays-and-menus.html).

    - **Needed** attributes are in bold. Every control takes `class` and `style` too. Where the last column
      is empty, nothing is set.
    - An event is written as `on_change={tag}`, and arrives in `handle_info/2` as it stands beside it. `tag` is
      any term of yours. What `value` and `info` are is in the table of
      [Events of a window](events.html). In a `Hob.View` it is `phx-change="name"`.
    - A list of **options** has `"Small"`, `{"Small", "s"}` or `%{label: "Small", value: "s"}`. A select
      and a radio group take `disabled: true` in the map as well.
    """
  end

  defp part(module, heading, written, components) do
    summaries = summaries(module)
    tag = if module == Hob.UI, do: ".", else: "Overlay."

    controls =
      for {name, control} <- Enum.sort(module.__controls__()) do
        types = @by_hand[name] || types(components["ui_#{name}"])
        control(tag, name, control, types, Map.fetch!(summaries, name), components)
      end

    ["\n## #{heading}\n\n", written, "\n" | controls]
  end

  defp control(tag, name, control, types, summary, components) do
    slots =
      for {slot, its} <- control.slots do
        types = types(components["ui_#{name}_#{slot}"])
        ["\n", slot(slot, its, slot in control.required_slots), table(its, types)]
      end

    ["\n### `<#{tag}#{name}>`\n\n", summary, inside(control), "\n", table(control, types) | slots]
  end

  defp inside(%Control{label_between_tags: true}),
    do: " Text between its tags is its `label`."

  defp inside(%Control{inside: :required}), do: " Something has to stand between its tags."
  defp inside(%Control{inside: :optional}), do: " Shows what stands between its tags."
  defp inside(%Control{slots: []}), do: " Nothing stands between its tags."
  defp inside(_with_slots), do: ""

  defp slot(name, control, needed?) do
    often =
      case {needed?, control.once} do
        {true, true} -> "needed, once"
        {false, true} -> "once at most"
        {true, false} -> "needed, as many as you like"
        {false, false} -> "as many as you like"
      end

    "Slot `<:#{name}>`, #{often}:\n"
  end

  defp table(%Control{attributes: []}, _types), do: ""

  defp table(control, types) do
    types = Map.merge(types, Map.new(control.icons, &{&1, :icon}))
    rows = for name <- control.attributes, do: row(name, needed(name, control.required), types)
    ["\n| Attribute | Takes | Without it |\n| --- | --- | --- |\n" | rows]
  end

  defp needed(name, required) do
    Enum.find_value(required, :no, fn
      ^name -> :yes
      [_ | _] = either -> if name in either, do: {:or, List.delete(either, name)}
      _other -> nil
    end)
  end

  defp row(name, needed, types) do
    {shown, takes, default} =
      if on = Tag.attribute(name) do
        {on, event(on), :none}
      else
        type = Map.fetch!(types, name)
        {name, takes(type), default(type)}
      end

    {shown, without} =
      case needed do
        :yes ->
          {"**`#{shown}`**", "needed"}

        {:or, others} ->
          {"**`#{shown}`**", "needed, or #{Enum.map_join(others, ", ", &"`#{&1}`")}"}

        :no ->
          {"`#{shown}`", without(default)}
      end

    "| #{shown} | #{takes} | #{without} |\n"
  end

  defp event(on) do
    "on_" <> kind = Atom.to_string(on)
    brings = if Tag.info?(String.to_existing_atom(kind)), do: "info", else: "value"
    "a tag; arrives as `{:#{kind}, tag, #{brings}}`"
  end

  # A slot without attributes of its own isn't in the schema. Every slot takes an `id`.
  defp types(nil), do: %{id: :string}
  defp types(component), do: Map.new([{:id, :string} | component.attrs])

  defp without(:none), do: ""
  defp without({:is, value}), do: "`#{inspect(value)}`"

  defp default({:default, _type, value}), do: {:is, value}
  defp default(:boolean), do: {:is, false}
  defp default(_type), do: :none

  # A type that isn't here stops the task, so that it gets its words.
  defp takes({:default, type}), do: takes(type)
  defp takes({:default, type, _value}), do: takes(type)
  defp takes({:enum, values}), do: Enum.map_join(values, ", ", &"`#{inspect(&1)}`")
  defp takes({:enum_list, values}), do: "a list of #{takes({:enum, values})}"
  defp takes(type) when type in [:string, :required_string], do: "text"
  defp takes(:accessibility_label), do: "text for screen readers, in place of the label"
  defp takes(:boolean), do: "`true` or `false`"
  defp takes(:number), do: "a number"
  defp takes(:non_negative_number), do: "a number, 0 or more"
  defp takes(:positive_number), do: "a number above 0"
  defp takes(:unit_number), do: "a number from 0 to 1"
  defp takes(:edge_fade_size), do: "a number from 1 to 256"
  defp takes(:positive_integer), do: "a whole number above 0"
  defp takes(:non_negative_integer), do: "a whole number, 0 or more"
  defp takes(:number_pair), do: "a list of two numbers"
  defp takes(:string_list), do: "a list of texts"
  defp takes(type) when type in [:select_options, :radio_options], do: "a list of options"
  defp takes(:rich_text_runs), do: "a list of `Hob.Text.RichRun`"
  defp takes(:paint_commands), do: "a list of rectangles and lines, 256 at most"
  defp takes(:icon), do: "the name of an icon of [Lucide's](icons.html)"
  defp takes(:icon_file), do: "the path of an SVG file of the app"

  # The first sentence of each function's documentation.
  defp summaries(module) do
    {:docs_v1, _, _, _, _, _, docs} = Code.fetch_docs(module)

    for {{:function, name, 1}, _, _, %{"en" => text}, _} <- docs,
        into: %{},
        do: {name, first(text)}
  end

  defp first(text) do
    [sentence | _rest] = String.split(text, ~r/(?<=\.)\s|\n\n/, parts: 2)

    Regex.replace(~r/phx-[a-z-]+/, String.replace(sentence, "\n", " "), fn name ->
      name |> String.to_existing_atom() |> Tag.attribute() |> to_string()
    end)
  end
end
