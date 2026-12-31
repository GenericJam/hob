defmodule Hob.Maintainer.Readme do
  @moduledoc "Reads the code a new user copies from hob's README."

  @doc "The Elixir blocks of \"Your first window\": the dependencies, the app and the supervised children."
  @spec first_window(String.t()) :: [String.t()]
  def first_window(readme) do
    [_before, rest] = String.split(readme, "\n## Your first window\n")
    [section | _after] = String.split(rest, "\n## ")

    ~r/^```elixir\n(.*?)^```$/ms
    |> Regex.scan(section, capture: :all_but_first)
    |> List.flatten()
  end
end
