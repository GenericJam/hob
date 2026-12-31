defmodule Hob.Template.MissingAssignError do
  @moduledoc """
  `@name` in `~HOB` where the assigns have no `:name`.

  It holds the names of the assigns and never a value. So the log of a `Hob.Window` shows its message,
  as it does that of `Hob.Element.RefusedError`.
  """

  @type t :: %__MODULE__{name: atom(), keys: [atom()]}

  defexception [:name, keys: []]

  # How alike two names must be for one to be suggested; what `KeyError` uses.
  @alike 0.77

  @impl true
  def exception(options) do
    keys = options |> Keyword.fetch!(:assigns) |> Map.keys() |> Enum.filter(&is_atom/1)
    %__MODULE__{name: Keyword.fetch!(options, :name), keys: Enum.sort(keys)}
  end

  @impl true
  def message(%{name: name, keys: keys}) do
    "@#{name} is not in the assigns.#{suggestion(name, keys)} #{there_are(keys)}\n" <>
      "In ~HOB, @#{name} is assigns.#{name} and never a module attribute. A component has only " <>
      "the assigns its caller gives it."
  end

  defp suggestion(name, keys) do
    {distance, nearest} =
      keys
      |> Enum.map(&{String.jaro_distance(Atom.to_string(name), Atom.to_string(&1)), &1})
      |> Enum.max_by(&elem(&1, 0), fn -> {0.0, nil} end)

    if distance >= @alike, do: " Did you mean @#{nearest}?", else: ""
  end

  defp there_are([]), do: "There are none."
  defp there_are(keys), do: "There are #{Enum.map_join(keys, ", ", &inspect/1)}."
end
