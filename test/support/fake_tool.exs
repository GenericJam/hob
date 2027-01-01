defmodule Hob.TestSupport.FakeTool do
  @moduledoc "Stands in for a system tool (`objdump`, `dumpbin`) in a test, on every system."

  @doc """
  Writes a program called `name` into a folder of its own in `tmp`, the test's `:tmp_dir`, and returns
  its path.

  It prints `output`, or, for a map, the text under its first argument.
  """
  @spec create!(Path.t(), String.t(), String.t() | %{String.t() => String.t()}) :: Path.t()
  def create!(tmp, name, output) do
    directory = Path.join(tmp, "#{name}-#{System.unique_integer([:positive])}")
    File.mkdir!(directory)
    write!(directory, name, output)
  end

  defp write!(directory, name, output) when is_binary(output) do
    File.write!(Path.join(directory, "output"), output)
    program!(directory, name, "output", "output")
  end

  defp write!(directory, name, outputs) do
    for {argument, output} <- outputs,
        do: File.write!(Path.join(directory, Path.basename(argument)), output)

    program!(directory, name, ~S|$(basename "$1")|, "%~nx1")
  end

  # Windows starts no `#!` script, only programs and batch files.
  defp program!(directory, name, sh_file, batch_file) do
    case :os.type() do
      {:win32, _name} ->
        path = Path.join(directory, name <> ".bat")
        File.write!(path, ~s(@type "%~dp0#{batch_file}"\r\n))
        path

      _unix ->
        path = Path.join(directory, name)
        File.write!(path, ~s|#!/bin/sh\ncat "$(dirname "$0")/#{sh_file}"\n|)
        File.chmod!(path, 0o755)
        path
    end
  end
end
