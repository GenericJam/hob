defmodule Hob.Tree.Known do
  @moduledoc false
  # What an element can be called and have. A name that is none would match nothing, and a test that
  # says something isn't there would pass whatever is there.

  alias Hob.Event.Tag
  alias Hob.Nearest
  alias Hob.Schema
  alias Hob.Schema.Component

  # In hob_components, which an app may be without.
  @controls Hob.Components.Schema
  @compile {:no_warn_undefined, @controls}

  # Any value may be looked for: what a tag is, a style, and what `Hob.Test.tree/1` adds.
  @free [:style, :colors]

  @doc "Raises unless an element could have this, and returns it as a tree has it."
  @spec check!(keyword(), [map()]) :: keyword()
  def check!(selector, entries) do
    type = type!(selector, entries)

    for {name, value} <- selector do
      case name do
        :type -> {:type, value}
        :text -> {:text, text!(value)}
        :id -> {:id, id!(value)}
        _attribute -> {name, attribute!(name, value, type, entries)}
      end
    end
  end

  @doc "The value of an attribute an element has, or that it has where none is written."
  @spec value(map(), atom()) :: term()
  def value(%{type: type, attrs: attrs}, name) do
    case attrs[name] do
      nil -> components() |> Enum.find(&(&1.tag == type)) |> default(name)
      value -> plain(name, value)
    end
  end

  defp default(nil, _name), do: nil

  defp default(component, name) do
    case component.attrs[name] do
      {:default, _type, default} -> default
      :boolean -> false
      _none -> nil
    end
  end

  defp type!(selector, entries) do
    case Keyword.fetch(selector, :type) do
      :error ->
        nil

      {:ok, type} when is_atom(type) and type != nil ->
        unless type?(type, entries), do: raise(ArgumentError, no_type(type, entries))
        type

      {:ok, other} ->
        raise ArgumentError,
              "type: is an atom, such as :text or :ui_button, not #{inspect(other)}"
    end
  end

  defp type?(type, entries) do
    Enum.any?(entries, &(&1.element.type == type)) or
      Enum.any?(components(), &(&1.tag == type)) or
      Enum.any?(extensions(), &(&1.tag == type))
  end

  defp no_type(type, entries) do
    there = Enum.map(entries, & &1.element.type) ++ Enum.map(components(), & &1.tag)
    "there is no type: #{inspect(type)}" <> meant(Nearest.find(type, Enum.uniq(there)))
  end

  defp meant(nil), do: ""
  defp meant(name), do: "; did you mean #{inspect(name)}?"

  defp text!(%Regex{} = text), do: text

  defp text!(text) do
    if is_binary(text) and String.trim(text) != "",
      do: text,
      else:
        raise(
          ArgumentError,
          "text: is a string with words in it or a regex, not #{inspect(text)}"
        )
  end

  defp id!(id) when is_integer(id), do: Schema.id_text(id)
  defp id!(id) when is_binary(id) and id != "", do: id

  defp id!(id) when is_atom(id) and id != nil do
    raise ArgumentError,
          "id: is a text or an integer: write id: #{inspect(Atom.to_string(id))}, not #{inspect(id)}"
  end

  defp id!(id), do: raise(ArgumentError, "id: is a text or an integer, not #{inspect(id)}")

  defp attribute!(:class, _value, _type, _entries) do
    raise ArgumentError,
          "an element isn't found by its class:, which the tree doesn't have. Name it by id:, text: or " <>
            "type:. What the classes say is in its attrs.style"
  end

  defp attribute!(:options, _value, _type, _entries) do
    raise ArgumentError,
          "an element isn't found by its options:. text: finds the label of one that is drawn, and " <>
            "find!(window, id: \"…\").attrs.options has them all"
  end

  defp attribute!(name, value, type, entries) do
    cond do
      name in @free ->
        value

      Tag.event?(name) ->
        event!(name, value, type, entries)

      true ->
        value = %{name => plain(name, value)} |> Schema.text_ids() |> Map.fetch!(name)
        check_value!(name, value, type, entries)
        value
    end
  end

  # An encoded tree has this one as text, and a template takes it as it is here.
  defp plain(:accessibility_checked, text) when text in ["true", "false", "mixed"],
    do: String.to_existing_atom(text)

  defp plain(_name, value), do: value

  # A window has `on_click`, and a view `phx-click`. Each finds nothing in the tree of the other.
  defp event!(name, value, type, entries) do
    on? = Keyword.has_key?(Tag.names(), name)
    has_attribute!(name, type, entries)

    other =
      entries
      |> Enum.flat_map(&Map.keys(&1.element.attrs))
      |> Enum.find(&(Tag.event?(&1) and Keyword.has_key?(Tag.names(), &1) != on?))

    if other && not written?(entries, name) do
      raise ArgumentError,
            "this tree has its events as #{inspect(other)}, and none as #{inspect(name)}: " <>
              if(on?, do: "it is that of a Hob.View", else: "it is that of a Hob.Window")
    end

    value
  end

  defp written?(entries, name), do: Enum.any?(entries, &is_map_key(&1.element.attrs, name))

  defp check_value!(name, value, type, entries) do
    of_type = has_attribute!(name, type, entries)

    # One that only this tree has is an app's own control, and `nil` is an attribute that isn't there.
    # Some values are encoded, and what an element here has is right as it is.
    if of_type != [] and value != nil and
         not Enum.any?(entries, &(&1.element.attrs[name] == value)) and
         not Enum.any?(of_type, &(problem(&1, name, value) == nil)),
       do: raise(ArgumentError, of_type |> hd() |> problem(name, value))
  end

  # As the keyword is written, and not for the component that happens to be asked.
  defp problem(component, name, value) do
    with said when is_binary(said) <- Schema.attribute_problem(component, name, value),
         do: String.replace_prefix(said, "#{component.tag} :#{name}", "#{name}:")
  end

  # The components with it. Raises if there are none, and no element here has it.
  defp has_attribute!(name, type, entries) do
    here = if type, do: Enum.filter(entries, &(&1.element.type == type)), else: entries

    case {with_attribute(components(), name, type), written?(here, name)} do
      {[], false} ->
        case with_attribute(extensions(), name, type) do
          [] -> raise ArgumentError, no_attribute(name, type)
          found -> found
        end

      {found, _written?} ->
        found
    end
  end

  defp with_attribute(components, name, type) do
    Enum.filter(components, &((type == nil or &1.tag == type) and name in names(&1)))
  end

  defp names(%Component{attrs: attrs, events: events}) do
    native = Keyword.values(events)
    on = for {on, name} <- Tag.names(), name in native, do: on
    Keyword.keys(attrs) ++ native ++ on
  end

  defp no_attribute(name, type) do
    of_type = Enum.filter(components(), &(type == nil or &1.tag == type))
    # The name somebody may have meant is one a template has.
    known = of_type |> Enum.flat_map(&names/1) |> Enum.reject(&phx?/1) |> Enum.uniq()
    who = if type, do: "a #{type} has no", else: "no element has an attribute"
    nearest = Nearest.find(name, [:id, :type, :text | known])
    "#{who} #{name}:" <> if(nearest, do: "; did you mean #{nearest}:?", else: "")
  end

  defp phx?(name), do: String.starts_with?(Atom.to_string(name), "phx-")

  defp components do
    if Code.ensure_loaded?(@controls),
      do: Schema.components() ++ @controls.components(),
      else: Schema.components()
  end

  # Those of other packages and of the app itself. Slow, so only asked before raising.
  defp extensions do
    for {app, _about, _version} <- Application.loaded_applications(),
        :hob in (Application.spec(app, :applications) || []),
        module <- Application.spec(app, :modules),
        module != @controls,
        Code.ensure_loaded?(module),
        function_exported?(module, :components, 0),
        Schema.Provider in List.flatten(
          Keyword.get_values(module.module_info(:attributes), :behaviour)
        ),
        component <- module.components(),
        do: component
  end
end
