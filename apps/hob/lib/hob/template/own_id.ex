defmodule Hob.Template.OwnId do
  @moduledoc """
  The id of a control that has an event and was written without one.

  It is where the control stands in the templates: the function, and its number among those without an id
  there, as `Hob.Element.Places` has it. Not its line, which changes with every line above it: a field
  would lose the focus while somebody types in it and the code is reloaded.

  Directly in the `c:Hob.Window.render/1` of a window that is enough, so the tag may change with the
  state. What stands in a `:for`, in a function component, or where else the same lines may be drawn more
  than once, has the tag of its event in it too. That is decided while compiling, so a list that grows from
  one row to two changes no id.

  Nobody can write such an id by hand (`Hob.Element.Name`), and nothing a person typed is in it.
  """

  alias Hob.Element
  alias Hob.Element.Name
  alias Hob.Element.Places
  alias Hob.Event.Tag
  alias Hob.Template.Events

  @enforce_keys [:place, :event]
  defstruct [:place, :event]

  @typedoc "`:event` is the one whose tag is in the id, or `nil` if the place is enough."
  @type t :: %__MODULE__{place: String.t(), event: atom() | nil}

  @doc "The place of the `number`th control without an id in a function."
  @spec place(Macro.Env.t(), pos_integer()) :: String.t()
  def place(%Macro.Env{module: nil}, number), do: "#{number}"

  def place(%Macro.Env{module: module, function: nil}, number),
    do: "#{inspect(module)}:#{number}"

  def place(%Macro.Env{module: module, function: {name, arity}}, number),
    do: "#{Exception.format_mfa(module, name, arity)}:#{number}"

  @doc """
  Whether what stands here is drawn once at most. A macro's caller knows the variables: each row of a list
  has one, whether it comes from a `:for` or from a `for` in the code.
  """
  @spec once?(Macro.Env.t()) :: boolean()
  def once?(%Macro.Env{function: {:render, 1}, versioned_vars: variables} = caller) do
    Events.drawn_by(caller) == :window and
      Enum.all?(Map.keys(variables), fn {name, context} -> context != nil or name == :assigns end)
  end

  def once?(_caller), do: false

  @doc "The assigns with the id in place of what the template gave."
  @spec put(map()) :: map()
  def put(%{id: %__MODULE__{} = own} = assigns), do: %{assigns | id: id(own, assigns)}
  def put(assigns), do: assigns

  defp id(%{place: place, event: nil}, _assigns), do: Name.own(place)

  defp id(%{place: place, event: event}, assigns) do
    case assigns[event] do
      nil -> Name.own(place)
      tag -> Name.own("#{place}:#{hash(tag)}")
    end
  end

  # Long enough that no two rows of any list have the same.
  defp hash(tag) do
    <<hash::binary-size(8), _rest::binary>> =
      :crypto.hash(:sha256, :erlang.term_to_binary(tag, [:deterministic]))

    Base.encode16(hash, case: :lower)
  end

  @doc "Keeps where the control is written, for a message about it. In a release there is nothing to keep."
  @spec written_at(term(), Places.place()) :: term()
  def written_at(%Element{place: nil} = element, place), do: %{element | place: place}
  def written_at(other, _place), do: other

  @doc "What to say of a second control with the same id."
  @spec twice(Element.t()) :: String.t()
  def twice(%Element{type: type, attrs: attrs, place: place}) do
    "two controls have no id, and hob can't tell them apart: a #{type}" <>
      with_tag(attrs) <>
      where(place) <>
      " is in the window twice. Give it an id. In a list or a component it is enough if its tag says which " <>
      "it is, as on_click={{:delete, item.id}} does"
  end

  defp with_tag(attrs) do
    Enum.find_value(attrs, "", fn {name, value} ->
      on = Tag.attribute(name)
      if on && is_binary(value), do: " with #{on}={#{inspect(tag(value))}}"
    end)
  end

  defp tag(value) do
    {_kind, tag} = Tag.decode(value)
    tag
  end

  defp where({_hash, source}) when is_binary(source), do: " in #{source},"
  defp where(_release), do: ""
end
