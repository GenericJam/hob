defmodule GPUI.Maintainer.Release.Unpacked do
  @moduledoc "A native release archive's files, in a directory that lives as long as the check."

  @doc "Unpacks `archive` and calls `callback` with the directory, removing it afterwards."
  @spec with_directory!(Path.t(), (Path.t() -> result)) :: result when result: term()
  def with_directory!(archive, callback) do
    directory = Path.join(System.tmp_dir!(), "gpui-archive-#{System.unique_integer([:positive])}")
    File.mkdir_p!(directory)

    try do
      extract!(archive, directory)
      callback.(directory)
    after
      File.rm_rf!(directory)
    end
  end

  defp extract!(archive, directory) do
    case :erl_tar.extract(String.to_charlist(Path.expand(archive)), [
           :compressed,
           {:cwd, String.to_charlist(directory)}
         ]) do
      :ok -> :ok
      {:error, reason} -> Mix.raise("failed to extract native archive: #{inspect(reason)}")
    end
  end
end
