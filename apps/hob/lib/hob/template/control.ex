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
  `Hob.Window` uses for it and the one that a `Hob.View` uses.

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

  defstruct attributes: [],
            required: [],
            slots: [],
            required_slots: [],
            inside: :optional,
            label_between_tags: false,
            once: false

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
  """
  @type t :: %__MODULE__{
          attributes: [atom()],
          required: [atom() | [atom()]],
          slots: [{atom(), t()}],
          required_slots: [atom()],
          inside: :optional | :required | :none,
          label_between_tags: boolean(),
          once: boolean()
        }

  @typedoc false
  # What a template says of a control. `text?` and `element?` are of what is there in any case, and so
  # are `twice` and `fixed`: the slots written twice without a condition, and the attributes whose value
  # stands in the template.
  @type written :: %{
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
        inside: if(shows?, do: :optional, else: :none)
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
    known = names(control)
    slots = slot_names(control)

    cond do
      name = Enum.find(written.attributes, &(&1 not in known)) ->
        others = for {other, its} <- others, do: {other, names(its)}
        {{:attribute, name}, UnknownAttribute.message(name, called, known, others)}

      name = Enum.find(written.slots, &(&1 not in slots)) ->
        {{:slot, name}, no_slot(name, called, slots)}

      true ->
        nil
    end
  end

  # Both of two things that are given once, or something that wouldn't be shown.
  defp too_much(control, called, written) do
    once = for {name, %{once: true}} <- control.slots, do: Atom.to_string(name)

    cond do
      name = Enum.find(written.twice, &(&1 in once)) ->
        {{:slot, name}, "a #{called} takes one <:#{name}>"}

      both = Enum.find_value(written.fixed, &both(&1, written.fixed)) ->
        {name, other} = both
        {{:attribute, name}, "a #{called} has both #{name} and #{other}; give it one"}

      control.label_between_tags and written.text? and "label" in written.fixed ->
        {{:attribute, "label"}, "a #{called} has label= and text between its tags; give it one"}

      control.inside == :none and hidden?(control, written) ->
        {nil, shows_nothing(called, slot_names(control))}

      true ->
        nil
    end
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
  defp spelled(attributes) do
    Enum.flat_map(attributes, fn name ->
      case {Tag.attribute(name), Keyword.get_values(Tag.names(), name)} do
        {nil, []} ->
          [name]

        {nil, native} ->
          if Enum.any?(native, &(&1 in attributes)), do: [name], else: [name | native]

        {on, []} ->
          [on, name]
      end
    end)
  end

  # An event under both of its names.
  defp both(name, fixed) do
    Enum.find_value(Tag.names(), fn {on, native} ->
      if name == Atom.to_string(on) and Atom.to_string(native) in fixed,
        do: {name, Atom.to_string(native)}
    end)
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
    label = if written.inside? and control.label_between_tags, do: ["label"], else: []
    given = label ++ written.attributes ++ written.slots
    given? = &(Atom.to_string(&1) in given)

    attributes =
      for needed <- control.required,
          either = needed |> List.wrap() |> spelled(),
          not Enum.any?(either, given?),
          do: Enum.join(either, " or ")

    slots = for name <- control.required_slots, not given?.(name), do: "<:#{name}>"

    inside =
      if control.inside == :required and not written.inside?, do: ["something between its tags"]

    case attributes ++ slots ++ List.wrap(inside) do
      [] -> nil
      [one] -> {nil, "a #{called} needs #{one}"}
      several -> {nil, "a #{called} needs #{in_words(several)}"}
    end
  end

  defp in_words(names),
    do: "#{names |> Enum.drop(-1) |> Enum.join(", ")} and #{List.last(names)}"
end
