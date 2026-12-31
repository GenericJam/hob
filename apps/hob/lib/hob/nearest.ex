defmodule Hob.Nearest do
  @moduledoc "Finds the name somebody may have meant, for an error message."

  # How alike two names must be; what `KeyError` uses.
  @alike 0.77

  @doc "The one of `names` most like `name`, or `nil` when none is near."
  @spec find(atom(), Enumerable.t(atom())) :: atom() | nil
  def find(name, names) do
    {distance, nearest} =
      names
      |> Enum.map(&{String.jaro_distance(Atom.to_string(name), Atom.to_string(&1)), &1})
      |> Enum.max_by(&elem(&1, 0), fn -> {0.0, nil} end)

    if distance >= @alike, do: nearest
  end
end
