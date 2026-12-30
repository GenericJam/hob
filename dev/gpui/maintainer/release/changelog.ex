defmodule GPUI.Maintainer.Release.Changelog do
  @moduledoc "Extracts canonical release notes from Markdown changelogs."

  # The project hob comes from had versions of the same numbers. Its releases are below this.
  @before_hob "# Before hob"

  @spec release_notes!(Path.t(), String.t()) :: String.t()
  def release_notes!(path, version) do
    heading = "## #{version}"
    dated_heading = "## #{version} - "

    path
    |> File.stream!(:line, [])
    |> Stream.take_while(&(String.trim_trailing(&1) != @before_hob))
    |> Stream.drop_while(fn line ->
      trimmed = String.trim_trailing(line)
      trimmed != heading and not String.starts_with?(trimmed, dated_heading)
    end)
    |> Enum.to_list()
    |> notes!(version, path)
  end

  defp notes!([_heading | lines], version, path) do
    notes =
      lines
      |> Enum.take_while(&(not String.starts_with?(String.trim_trailing(&1), "## ")))
      |> IO.iodata_to_binary()
      |> String.trim()

    if notes == "" do
      raise ArgumentError, "empty changelog section for #{version} in #{path}"
    end

    notes <> "\n"
  end

  defp notes!([], version, path) do
    raise ArgumentError, "missing changelog section for #{version} in #{path}"
  end
end
