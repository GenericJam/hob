defmodule Hob.Maintainer.Readme do
  @moduledoc "Reads the code a new user copies from a README or a guide."

  @doc "The Elixir blocks of hob's README under \"Your first window\": the dependencies, the window, the app's windows and the application."
  @spec first_window(String.t()) :: [String.t()]
  def first_window(readme), do: elixir_blocks(readme, "Your first window")

  @doc "The Elixir blocks under the second-level heading `heading`."
  @spec elixir_blocks(String.t(), String.t()) :: [String.t()]
  def elixir_blocks(markdown, heading) do
    [_before, rest] = String.split(markdown, "\n## #{heading}\n")
    [section | _after] = String.split(rest, "\n## ")
    elixir_blocks(section)
  end

  @doc "All Elixir blocks, those in a list too."
  @spec elixir_blocks(String.t()) :: [String.t()]
  def elixir_blocks(markdown) do
    for [indent, block] <-
          Regex.scan(~r/^( *)```elixir\n(.*?)^ *```$/ms, markdown, capture: :all_but_first),
        do: String.replace(block, ~r/^#{indent}/m, "")
  end

  @doc "What a guide about controls says of a `Hob.Window`: all above its part \"In a `Hob.View`\"."
  @spec about_windows(String.t()) :: String.t()
  def about_windows(guide) do
    [windows, _views] = String.split(guide, "\n## In a `Hob.View`\n")
    windows
  end

  @doc "Compiles `blocks`, the text of `file`. Raises on a warning too."
  @spec compile!([String.t()], Path.t()) :: :ok
  def compile!(blocks, file) do
    {_modules, diagnostics} =
      Code.with_diagnostics(fn -> Enum.map(blocks, &Code.compile_string(&1, file)) end)

    if diagnostics != [],
      do: raise("#{file}: " <> Enum.map_join(diagnostics, "\n", & &1.message))

    :ok
  end
end
