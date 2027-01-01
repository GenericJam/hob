defmodule Mix.Tasks.Hob.Icons do
  use Mix.Task

  @shortdoc "Makes the set of Lucide icons"

  @version "1.43.0"
  @url "https://github.com/lucide-icons/lucide/archive/refs/tags/#{@version}.tar.gz"
  @set "apps/hob/priv/icons/lucide.etf"
  @tags "apps/hob/priv/icons/lucide-tags.etf"

  @moduledoc """
  Makes `#{@set}` and `#{@tags}` from the icons of a release of Lucide:

      curl -L #{@url} | tar xz
      mix hob.icons lucide-#{@version}

  The first has the drawing of each name (`Hob.Icon.SVG`), and which of them each older name means. The
  second has the words that Lucide files an icon under, for the message about a name that isn't there.

  Nothing else makes them, so a new release of Lucide is a commit that says so. Its licence goes into the
  notices with `mix hob.notices`.
  """

  alias Hob.Icon.SVG

  @impl Mix.Task
  def run([release]) do
    files = release |> Path.join("icons/*.svg") |> Path.wildcard()
    if files == [], do: Mix.raise("no icons in #{release}")

    icons = Map.new(files, &{Path.basename(&1, ".svg"), drawing!(&1)})
    about = Map.new(files, &{Path.basename(&1, ".svg"), &1 |> Path.rootname() |> about!()})

    older =
      for {name, %{"aliases" => aliases}} <- about,
          older <- aliases,
          older = if(is_map(older), do: older["name"], else: older),
          not is_map_key(icons, older),
          into: %{},
          do: {older, name}

    write!(@set, %{version: @version, icons: icons, older: older})
    write!(@tags, Map.new(about, fn {name, about} -> {name, about["tags"]} end))
    Mix.shell().info("#{map_size(icons)} icons, #{map_size(older)} older names")
  end

  def run(_args), do: Mix.raise("mix hob.icons DIRECTORY, that of an unpacked release of Lucide")

  defp drawing!(file) do
    case file |> File.read!() |> SVG.read() do
      {:ok, drawing} -> drawing
      {:error, {line, message}} -> Mix.raise("#{file}:#{line}: #{message}")
    end
  end

  defp about!(path), do: "#{path}.json" |> File.read!() |> Jason.decode!()

  defp write!(path, term),
    do: File.write!(path, :erlang.term_to_binary(term, [:deterministic, compressed: 9]))
end
