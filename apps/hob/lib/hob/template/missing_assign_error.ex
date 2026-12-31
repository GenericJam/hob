defmodule Hob.Template.MissingAssignError do
  @moduledoc """
  `@name` in `~HOB` where the assigns have no `:name`, or aren't a map.

  It holds the names of the assigns and never a value. So the log of a `Hob.Window` shows its message,
  as it does that of `Hob.Element.RefusedError`.
  """

  @type t :: %__MODULE__{
          name: atom(),
          keys: [atom()],
          string_key?: boolean(),
          not_a_map: String.t() | nil
        }

  defexception [:name, :not_a_map, keys: [], string_key?: false]

  # How alike two names must be for one to be suggested; what `KeyError` uses.
  @alike 0.77

  @impl true
  def exception(options) do
    name = Keyword.fetch!(options, :name)
    assigns = Keyword.fetch!(options, :assigns)

    if is_map(assigns) do
      keys = for key <- Map.keys(assigns), is_atom(key), key != :__struct__, do: key
      string_key? = is_map_key(assigns, Atom.to_string(name))
      %__MODULE__{name: name, keys: Enum.sort(keys), string_key?: string_key?}
    else
      %__MODULE__{name: name, not_a_map: kind(assigns)}
    end
  end

  @impl true
  def message(%{name: name, not_a_map: kind}) when kind != nil do
    "@#{name} is assigns.#{name}, and the assigns must be a map, as %{#{name}: ...}. They are #{kind}."
  end

  def message(%{name: name, keys: keys} = error) do
    "@#{name} is not in the assigns.#{suggestion(name, keys)} #{there_are(keys)}#{string_key(error)}\n" <>
      "In ~HOB, @#{name} is assigns.#{name} and never a module attribute. A component has only " <>
      "the assigns its caller gives it."
  end

  defp kind(nil), do: "nil"
  defp kind([]), do: "an empty list"

  defp kind(list) when is_list(list),
    do: if(Keyword.keyword?(list), do: "a keyword list", else: "a list")

  defp kind(text) when is_binary(text), do: "text"
  defp kind(number) when is_number(number), do: "a number"
  defp kind(atom) when is_atom(atom), do: "an atom"
  defp kind(tuple) when is_tuple(tuple), do: "a tuple"
  defp kind(_other), do: "no map"

  defp suggestion(name, keys) do
    {distance, nearest} =
      keys
      |> Enum.filter(&(Macro.classify_atom(&1) == :identifier))
      |> Enum.map(&{String.jaro_distance(Atom.to_string(name), Atom.to_string(&1)), &1})
      |> Enum.max_by(&elem(&1, 0), fn -> {0.0, nil} end)

    if distance >= @alike, do: " Did you mean @#{nearest}?", else: ""
  end

  defp there_are([]), do: "There are none."
  defp there_are(keys), do: "There are #{Enum.map_join(keys, ", ", &inspect/1)}."

  defp string_key(%{string_key?: false}), do: ""

  defp string_key(%{name: name}),
    do: " There is a string key \"#{name}\"; @#{name} reads the atom :#{name}."
end
