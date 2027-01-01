defmodule Hob.Template.Control do
  @moduledoc """
  What a template has to know of a control to check it while it is compiled: the names of its attributes
  and slots, and which of them it can't be without.

  A module whose functions are controls says so in `c:__controls__/0`. From then on a mistake in
  `<HobDials.gauge ...>`, or in `<.gauge ...>` after an import, is a compile error in the app, at its
  line. `Hob.UI` does it, and a `hob_*` package with controls of its own can do the same:

      defmodule HobDials do
        @behaviour Hob.Template.Control

        alias Hob.Template.Control

        @controls %{
          gauge: %Control{
            attributes: [:id, :label, :value, :max, :on_change],
            required: [:id, :label, :value]
          }
        }

        @impl Control
        def __controls__, do: @controls

        def gauge(assigns) do
          ~HOB"..."
        end
      end

  An event is listed once, as `:on_change` or as `:"phx-change"`. The control then takes the name that a
  `Hob.Window` uses for it and the one that a `Hob.View` uses. In a module that is one of the two
  only its own name is right.

  Only what the template alone shows is checked: names, and what stands between the tags. A value can be
  known when the control is drawn, and not before, so the function still has to look at it. A function
  that isn't in the map is called as it is, unchecked.

  The functions of an app itself need none of this, and it has a price there. A template that calls such a
  module is compiled again whenever the module changes, or anything the module calls. The same goes for a
  package while it is being developed beside an app.
  """

  alias Hob.Event.Tag
  alias Hob.Schema.Component
  alias Hob.Schema.UnknownAttribute
  alias Hob.Template.Events

  defstruct attributes: [],
            required: [],
            slots: [],
            required_slots: [],
            inside: :optional,
            label_between_tags: false,
            once: false,
            icons: [],
            icon_files: []

  @typedoc """
  A control, or one of its slots.

    * `:attributes` - every attribute it takes. `class` and `style` are always among them, and the names of
      its slots, for a component that hands its own slots on.
    * `:required` - those it can't be without. A list among them means one of these: `[:value, :values]`.
    * `:slots` - its named slots, each with its attributes: `[item: %Hob.Template.Control{}]`.
    * `:required_slots` - the names of the slots it can't be without.
    * `:inside` - what stands between its tags, slots aside: `:optional`, `:required`, or `:none` if it
      would show nothing of it.
    * `:label_between_tags` - whether text between its tags is its `label`.
    * `:once` - of a slot: whether the control takes only one of it.
    * `:icons` - the attributes that are the name of an icon. One that stands in the template is looked up
      while it is compiled, and the function gets a `Hob.Icon` in place of the name.
    * `:icon_files` - the same for the path of an SVG file, which has to stand in the template.
  """
  @type t :: %__MODULE__{
          attributes: [atom()],
          required: [atom() | [atom()]],
          slots: [{atom(), t()}],
          required_slots: [atom()],
          inside: :optional | :required | :none,
          label_between_tags: boolean(),
          once: boolean(),
          icons: [atom()],
          icon_files: [atom()]
        }

  @typedoc false
  # What a template says of a control. `text?` and `element?` are of what is there in any case, and so
  # are `twice` and `fixed`: the slots written twice without a condition, and the attributes whose value
  # stands in the template.
  @type written :: %{
          drawn_by: Events.drawn_by(),
          attributes: [String.t()],
          fixed: [String.t()],
          slots: [String.t()],
          twice: [String.t()],
          inside?: boolean(),
          text?: boolean(),
          element?: boolean()
        }

  @doc "The controls among a module's functions, by the function's name. Asked while a template compiles."
  @callback __controls__() :: %{atom() => t()}

  @doc false
  # The control a component of the schema is for the author of a template. `slots` has the components of
  # its slots, and `opts` the fields that the schema doesn't know.
  @spec from_component(Component.t(), [{atom(), Component.t() | nil}], keyword()) :: t()
  def from_component(%Component{} = component, slots \\ [], opts \\ []) do
    once = for {name, needed} <- component.public_slots, needed != :one_or_more, do: name
    shows? = component.children and component.public_slots == []

    struct!(
      %__MODULE__{
        attributes:
          (Keyword.keys(component.attrs) -- component.public_hidden_attrs) ++
            Keyword.values(component.events),
        required: Component.required_attrs(component) ++ component.required_events,
        slots: for({name, slot} <- slots, do: {name, slot(slot, name in once)}),
        required_slots:
          for({name, needed} <- component.public_slots, needed != :optional, do: name),
        inside: if(shows?, do: :optional, else: :none),
        icons: for({:icon, _type} <- component.attrs, do: :icon)
      },
      opts
    )
  end

  # A slot is an element in the tree, so a test can find it by its id.
  defp slot(nil, once?), do: %__MODULE__{attributes: [:id], once: once?}

  defp slot(component, once?) do
    slot = from_component(component)
    %{slot | attributes: [:id | slot.attributes], inside: :optional, once: once?}
  end

  @doc false
  # What is wrong with a use of `control`: the name it is about, or `nil` if something is missing, and the
  # message. `others` are the controls it may have been taken for, by what they are called.
  @spec problem(t(), String.t(), written(), [{String.t(), t()}]) ::
          nil | {{:attribute | :slot, String.t()} | nil, String.t()}
  def problem(%__MODULE__{} = control, called, written, others \\ []) do
    unknown(control, called, written, others) || too_much(control, called, written) ||
      missing(control, called, written)
  end

  defp unknown(control, called, written, others) do
    all = names(control)
    known = Events.names(all, written.drawn_by)
    slots = slot_names(control)
    other = &Events.other_name(&1, called, all, written.drawn_by)

    cond do
      name = Enum.find(written.attributes, &(&1 not in known)) ->
        others =
          for {other, its} <- others, do: {other, Events.names(names(its), written.drawn_by)}

        {{:attribute, name},
         other.(name) || UnknownAttribute.message(name, called, known, others)}

      name = Enum.find(written.slots, &(&1 not in slots)) ->
        {{:slot, name}, no_slot(name, called, slots)}

      true ->
        nil
    end
  end

  # Both of two things that are given once, or something that wouldn't be shown.
  defp too_much(control, called, written) do
    twice(control, called, written) || both_names(called, written) ||
      two_labels(control, called, written) || hidden(control, called, written)
  end

  defp twice(control, called, written) do
    once = for {name, %{once: true}} <- control.slots, do: Atom.to_string(name)

    if name = Enum.find(written.twice, &(&1 in once)),
      do: {{:slot, name}, "a #{called} takes one <:#{name}>"}
  end

  defp both_names(called, %{fixed: fixed}) do
    Enum.find_value(Tag.names(), fn {on, native} ->
      if Atom.to_string(on) in fixed and Atom.to_string(native) in fixed,
        do: {{:attribute, "#{on}"}, "a #{called} has both #{on} and #{native}; give it one"}
    end)
  end

  defp two_labels(control, called, written) do
    if control.label_between_tags and written.text? and "label" in written.fixed,
      do: {{:attribute, "label"}, "a #{called} has label= and text between its tags; give it one"}
  end

  defp hidden(control, called, written) do
    if control.inside == :none and hidden?(control, written),
      do: {nil, shows_nothing(called, slot_names(control))}
  end

  defp hidden?(%{label_between_tags: true}, _written), do: false
  defp hidden?(_control, written), do: written.text? or written.element?

  defp shows_nothing(called, []), do: "a #{called} shows nothing that stands between its tags"

  defp shows_nothing(called, slots),
    do: "a #{called} shows nothing beside its slots. It has #{written_slots(slots)}"

  defp names(control) do
    Enum.map([:class, :style | spelled(control.attributes)], &Atom.to_string/1) ++
      slot_names(control)
  end

  # Each event under both of its names. `on_drop` has two in a `Hob.View`: if one is in the list, it is that.
  defp spelled(attributes), do: Enum.flat_map(attributes, &spellings(&1, attributes))

  defp spellings(name, attributes) do
    native = Keyword.get_values(Tag.names(), name)

    cond do
      on = Tag.attribute(name) -> [on, name]
      Enum.any?(native, &(&1 in attributes)) -> [name]
      true -> [name | native]
    end
  end

  defp slot_names(control), do: for({name, _slot} <- control.slots, do: Atom.to_string(name))

  defp written_slots(slots), do: Enum.map_join(slots, ", ", &"<:#{&1}>")

  defp no_slot(name, called, []), do: "a #{called} has no <:#{name}>. It takes none"

  defp no_slot(name, called, slots) do
    case Hob.Nearest.find(name, slots) do
      nil -> "a #{called} has no <:#{name}>. It has #{written_slots(slots)}"
      nearest -> "a #{called} has no <:#{name}>; did you mean <:#{nearest}>?"
    end
  end

  defp missing(control, called, written) do
    case missing_attributes(control, written) ++
           missing_slots(control, written) ++
           missing_inside(control, written) do
      [] -> nil
      [one] -> {nil, "a #{called} needs #{one}"}
      several -> {nil, "a #{called} needs #{in_words(several)}"}
    end
  end

  defp missing_attributes(control, written) do
    label = if written.inside? and control.label_between_tags, do: ["label"], else: []
    given = label ++ written.attributes

    for needed <- control.required,
        either = needed |> List.wrap() |> spelled() |> Enum.map(&Atom.to_string/1),
        either = Events.names(either, written.drawn_by),
        not Enum.any?(either, &(&1 in given)),
        do: Enum.join(either, " or ")
  end

  # A component hands its own slots on as attributes.
  defp missing_slots(control, written) do
    for name <- control.required_slots,
        Atom.to_string(name) not in (written.slots ++ written.attributes),
        do: "<:#{name}>"
  end

  defp missing_inside(%{inside: :required}, %{inside?: false}), do: ["something between its tags"]
  defp missing_inside(_control, _written), do: []

  defp in_words(names),
    do: "#{names |> Enum.drop(-1) |> Enum.join(", ")} and #{List.last(names)}"
end
