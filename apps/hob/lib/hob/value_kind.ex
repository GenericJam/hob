defmodule Hob.ValueKind do
  @moduledoc """
  Says what kind of value something is, for an error message. The value itself can be the user's and
  doesn't belong in a log.
  """

  @doc "The kind of `value`, as in `They are a keyword list.`"
  @spec name(term()) :: String.t()
  def name(nil), do: "nil"
  def name(""), do: "empty text"
  def name(text) when is_binary(text), do: "text"
  def name(boolean) when is_boolean(boolean), do: "a boolean"
  def name(atom) when is_atom(atom), do: "an atom"
  def name(integer) when is_integer(integer), do: "an integer"
  def name(float) when is_float(float), do: "a float"
  def name([]), do: "an empty list"

  def name(list) when is_list(list),
    do: if(Keyword.keyword?(list), do: "a keyword list", else: "a list")

  def name(tuple) when is_tuple(tuple), do: "a tuple"
  def name(%module{}), do: "a #{inspect(module)}"
  def name(map) when is_map(map), do: "a map"
  def name(function) when is_function(function), do: "a function"
  def name(_pid_or_so), do: "a value that has no text"
end
