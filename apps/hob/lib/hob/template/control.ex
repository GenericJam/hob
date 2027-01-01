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

  Only names are checked. A value can be known when the control is drawn, and not before, so the function
  still has to look at it. A function that isn't in the map is called as it is, unchecked. The functions
  of an app itself need none of this.
  """

  alias Hob.Event.Tag
  alias Hob.Schema.Component
  alias Hob.Schema.UnknownAttribute

  defstruct attributes: [], required: [], slots: [], required_slots: [], label_between_tags: false

  @typedoc """
  A control, or one of its slots.

    * `:attributes` - every attribute it takes. `class` and `style` are always among them, and the names of
      its slots, for a component that hands its own slots on.
    * `:required` - those it can't be without. A list among them means one of these:
      `[:on_change, :"phx-change"]`.
    * `:slots` - its named slots, each with its attributes: `[item: %Hob.Template.Control{}]`.
    * `:required_slots` - the names of the slots it can't be without.
    * `:label_between_tags` - whether what stands between its tags does for `label`.
  """
  @type t :: %__MODULE__{
          attributes: [atom()],
          required: [atom() | [atom()]],
          slots: [{atom(), t()}],
          required_slots: [atom()],
          label_between_tags: boolean()
        }

  @doc "The controls among a module's functions, by the function's name. Asked while a template compiles."
  @callback __controls__() :: %{atom() => t()}

  @doc """
  The control a component of the schema is for the author of a template. `slots` has the components of
  its slots, and `label_between_tags` is as in `t:t/0`.
  """
  @spec from_component(Component.t(), [{atom(), Component.t() | nil}], boolean()) :: t()
  def from_component(%Component{} = component, slots \\ [], label_between_tags \\ false) do
    attributes = Keyword.keys(component.attrs) -- component.public_hidden_attrs
    events = Keyword.values(component.events)

    %__MODULE__{
      attributes: attributes ++ Enum.flat_map(events, &spellings/1),
      required:
        Component.required_attrs(component) ++ Enum.map(component.required_events, &spellings/1),
      slots: for({name, slot} <- slots, do: {name, slot(slot)}),
      required_slots:
        for({name, needed} <- component.public_slots, needed != :optional, do: name),
      label_between_tags: label_between_tags
    }
  end

  defp slot(nil), do: %__MODULE__{}
  defp slot(component), do: from_component(component)

  # `on_change` in a `Hob.Window`, `phx-change` in a `Hob.View`.
  defp spellings(event), do: [Tag.attribute(event), event]

  @doc """
  What is wrong with a use of `control`: the name that is too much, or `nil` if one is missing, and the
  message. `attributes` and `slots` are the names written, and `inside?` says whether something stands
  between the tags. `others` are the controls it may have been taken for, by what they are called.
  """
  @spec problem(t(), String.t(), {[String.t()], [String.t()], boolean()}, [{String.t(), t()}]) ::
          nil | {{:attribute | :slot, String.t()} | nil, String.t()}
  def problem(%__MODULE__{} = control, called, {attributes, slots, inside?}, others \\ []) do
    known = names(control)

    cond do
      name = Enum.find(attributes, &(&1 not in known)) ->
        others = for {other, its} <- others, do: {other, names(its)}
        {{:attribute, name}, UnknownAttribute.message(name, called, known, others)}

      name = Enum.find(slots, &(&1 not in slot_names(control))) ->
        {{:slot, name}, no_slot(name, called, slot_names(control))}

      missing = missing(control, attributes ++ slots, inside?) ->
        {nil, "a #{called} needs #{missing}"}

      true ->
        nil
    end
  end

  defp names(control) do
    Enum.map([:class, :style | control.attributes], &Atom.to_string/1) ++ slot_names(control)
  end

  defp slot_names(control), do: for({name, _slot} <- control.slots, do: Atom.to_string(name))

  defp no_slot(name, called, []), do: "a #{called} has no <:#{name}>. It takes none"

  defp no_slot(name, called, slots) do
    case Hob.Nearest.find(name, slots) do
      nil -> "a #{called} has no <:#{name}>. It has #{Enum.map_join(slots, ", ", &"<:#{&1}>")}"
      nearest -> "a #{called} has no <:#{name}>; did you mean <:#{nearest}>?"
    end
  end

  # In words, or nil.
  defp missing(control, given, inside?) do
    given = if inside? and control.label_between_tags, do: ["label" | given], else: given
    given? = &(Atom.to_string(&1) in given)

    attributes =
      for needed <- control.required,
          either = List.wrap(needed),
          not Enum.any?(either, given?),
          do: Enum.join(either, " or ")

    slots = for name <- control.required_slots, not given?.(name), do: "<:#{name}>"

    case attributes ++ slots do
      [] -> nil
      [one] -> one
      several -> "#{several |> Enum.drop(-1) |> Enum.join(", ")} and #{List.last(several)}"
    end
  end
end
