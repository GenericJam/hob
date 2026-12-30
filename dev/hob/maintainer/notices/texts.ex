defmodule Hob.Maintainer.Notices.Texts do
  @moduledoc """
  Reads, normalizes, and deduplicates license, NOTICE, and patent texts from
  dependency directories.
  """

  @type text_kind :: :license | :notice
  @type raw_text :: %{
          kind: text_kind(),
          filename: String.t(),
          text: String.t(),
          fallback?: boolean(),
          license_id: String.t() | nil
        }

  @type pool :: %{
          by_hash: %{String.t() => %{text: String.t(), kind: text_kind(), labels: [String.t()]}},
          hash_order: [String.t()]
        }

  @type finalized :: %{
          id_by_hash: %{String.t() => String.t()},
          entries: [%{id: String.t(), kind: text_kind(), text: String.t(), labels: [String.t()]}]
        }

  @notice_pattern ~r/^(?:NOTICE|NOTICES|THIRD[-_]?PARTY|PATENTS?|COPYRIGHT|LICENSE[-_]?THIRD[-_]?PARTY)/i
  @license_pattern ~r/^(?:LICENSE|LICENCE|COPYING|UNLICENSE)/i

  # Generic MIT text used only when an upstream package omits its license file.
  @generic_mit_text """
  MIT License (generic text; upstream package omits a license file)

  Permission is hereby granted, free of charge, to any person obtaining a copy
  of this software and associated documentation files (the "Software"), to deal
  in the Software without restriction, including without limitation the rights
  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, subject to the following conditions:

  The above copyright notice and this permission notice shall be included in all
  copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  SOFTWARE.
  """

  @doc "Creates an empty deduplication pool."
  @spec new_pool() :: pool()
  def new_pool, do: %{by_hash: %{}, hash_order: []}

  @doc "Normalizes line endings and trims trailing whitespace for deduplication."
  @spec normalize(String.t()) :: String.t()
  def normalize(text) when is_binary(text) do
    text
    |> String.replace("\r\n", "\n")
    |> String.replace("\r", "\n")
    |> String.split("\n")
    |> Enum.map(&String.trim_trailing/1)
    |> drop_outer_blank_lines()
    |> Enum.join("\n")
  end

  @doc "Returns the SHA-256 hex digest of a normalized text."
  @spec hash(String.t()) :: String.t()
  def hash(text) when is_binary(text) do
    :sha256
    |> :crypto.hash(normalize(text))
    |> Base.encode16(case: :lower)
  end

  @doc "Adds a raw text to the deduplication pool and returns `{hash, updated_pool}`."
  @spec put(pool(), text_kind(), String.t(), String.t()) :: {String.t(), pool()}
  def put(%{} = pool, kind, text, label) do
    normalized = normalize(text)
    digest = hash(normalized)

    case Map.get(pool.by_hash, digest) do
      nil ->
        entry = %{text: normalized, kind: kind, labels: [label]}

        updated = %{
          by_hash: Map.put(pool.by_hash, digest, entry),
          hash_order: [digest | pool.hash_order]
        }

        {digest, updated}

      existing ->
        updated_entry = %{
          existing
          | kind: merge_kind(existing.kind, kind),
            labels: Enum.uniq([label | existing.labels])
        }

        {digest, %{pool | by_hash: Map.put(pool.by_hash, digest, updated_entry)}}
    end
  end

  @doc """
  Assigns deterministic IDs (`L-001`, `L-002`, ...) to all pooled texts.

  Order depends only on the normalized content and how many distinct entries
  share it, not on the order in which packages were inserted.
  """
  @spec finalize(pool()) :: finalized()
  def finalize(%{by_hash: by_hash}) do
    sorted =
      by_hash
      |> Enum.map(fn {digest, entry} ->
        {digest, %{entry | labels: Enum.sort(entry.labels)}}
      end)
      |> Enum.sort_by(fn {digest, entry} ->
        {kind_rank(entry.kind), -length(entry.labels), digest}
      end)

    {entries, id_by_hash} =
      sorted
      |> Enum.with_index(1)
      |> Enum.map_reduce(%{}, fn {{digest, entry}, index}, acc ->
        id = "L-" <> String.pad_leading(Integer.to_string(index), 3, "0")
        {Map.put(entry, :id, id), Map.put(acc, digest, id)}
      end)

    %{entries: entries, id_by_hash: id_by_hash}
  end

  @doc """
  Collects license and notice files for a package directory.

  When `dir` has no matching license file, `fallback_dirs` are checked in order
  (used for git workspace subcrates whose license lives at the repository root).
  """
  @spec collect_for_package(Path.t(), [String.t()], [Path.t()], %{String.t() => String.t()}) ::
          [raw_text()]
  def collect_for_package(dir, chosen_licenses, fallback_dirs \\ [], standard_fallbacks \\ %{}) do
    {license_files, notice_files} = scan_dirs([dir])

    selected_licenses = select_license_files(license_files, chosen_licenses)

    selected_licenses =
      if selected_licenses == [] and fallback_dirs != [] do
        {parent_licenses, _parent_notices} = scan_dirs(fallback_dirs)
        select_license_files(parent_licenses, chosen_licenses)
      else
        selected_licenses
      end

    license_entries =
      case selected_licenses do
        [] -> fallback_license_entries(chosen_licenses, standard_fallbacks)
        files -> Enum.map(files, &read_entry(&1, :license, nil))
      end

    notice_entries = Enum.map(notice_files, &read_entry(&1, :notice, nil))

    # Avoid emitting a standalone LICENSE entry identical to a notice file already included.
    license_entries ++ notice_entries
  end

  @doc "Builds fallback license texts from known repository files and generic templates."
  @spec standard_fallbacks(Path.t(), map()) :: %{String.t() => String.t()}
  def standard_fallbacks(repo_root, extra_sources \\ %{}) do
    apache_path = Path.join(repo_root, "apps/hob_native/native/compat/gpui/LICENSE-APACHE")

    base = %{"MIT" => @generic_mit_text}

    base =
      case File.read(apache_path) do
        {:ok, content} -> Map.put(base, "Apache-2.0", content)
        {:error, _reason} -> base
      end

    Map.merge(base, extra_sources)
  end

  @doc "Finds a sample `CC0-1.0` text among resolved packages so missing-file CC0 crates reuse it."
  @spec find_license_sample([Path.t()], String.t()) :: String.t() | nil
  def find_license_sample(dirs, pattern_text) do
    Enum.find_value(dirs, fn dir ->
      {licenses, _notices} = scan_dirs([dir])

      Enum.find_value(licenses, fn path ->
        with {:ok, content} <- File.read(path),
             true <- String.contains?(content, pattern_text) do
          content
        else
          _ -> nil
        end
      end)
    end)
  end

  defp scan_dirs(dirs) do
    dirs
    |> Enum.flat_map(&list_files/1)
    |> Enum.reduce({[], []}, fn path, {licenses, notices} ->
      name = Path.basename(path)

      cond do
        Regex.match?(@notice_pattern, name) -> {licenses, [path | notices]}
        Regex.match?(@license_pattern, name) -> {[path | licenses], notices}
        true -> {licenses, notices}
      end
    end)
    |> then(fn {l, n} -> {Enum.sort(l), Enum.sort(n)} end)
  end

  defp list_files(dir) do
    case File.ls(dir) do
      {:ok, entries} ->
        entries
        |> Enum.map(&Path.join(dir, &1))
        |> Enum.filter(&File.regular?/1)

      {:error, _reason} ->
        []
    end
  end

  defp select_license_files([], _chosen), do: []

  defp select_license_files(files, chosen) do
    matched =
      chosen
      |> Enum.flat_map(fn license_id ->
        Enum.filter(files, &filename_matches_license?(Path.basename(&1), license_id))
      end)
      |> Enum.uniq()

    cond do
      matched != [] ->
        Enum.sort(matched)

      length(files) == 1 ->
        files

      true ->
        # Avoid attaching a rejected GPL file when a crate bundles e.g. LICENSE-GPLv2 alongside
        # a single generic LICENSE file.
        non_gpl = Enum.reject(files, &gpl_filename?(Path.basename(&1)))
        if non_gpl != [], do: Enum.sort(non_gpl), else: []
    end
  end

  defp filename_matches_license?(filename, license_id) do
    upper = String.upcase(filename)

    case license_id do
      "MIT" ->
        String.contains?(upper, "MIT")

      "MIT-0" ->
        String.contains?(upper, "MIT-0") or String.contains?(upper, "MIT0")

      "Apache-2.0" ->
        String.contains?(upper, "APACHE")

      "Apache-2.0 WITH LLVM-exception" ->
        String.contains?(upper, "LLVM") or String.contains?(upper, "APACHE")

      "BSD-2-Clause" ->
        String.contains?(upper, "BSD")

      "BSD-3-Clause" ->
        String.contains?(upper, "BSD")

      "Zlib" ->
        String.contains?(upper, "ZLIB")

      "Unlicense" ->
        String.contains?(upper, "UNLICENSE")

      "CC0-1.0" ->
        String.contains?(upper, "CC0")

      "0BSD" ->
        String.contains?(upper, "0BSD")

      "BSL-1.0" ->
        String.contains?(upper, "BSL") or String.contains?(upper, "BOOST")

      "MPL-2.0" ->
        String.contains?(upper, "MPL")

      "Unicode-3.0" ->
        String.contains?(upper, "UNICODE")

      "ISC" ->
        String.contains?(upper, "ISC")

      "bzip2-1.0.6" ->
        String.contains?(upper, "BZIP")

      _ ->
        false
    end
  end

  defp gpl_filename?(filename) do
    upper = String.upcase(filename)
    String.contains?(upper, "GPL")
  end

  defp fallback_license_entries(chosen_licenses, standard_fallbacks) do
    Enum.map(chosen_licenses, fn license_id ->
      case Map.get(standard_fallbacks, license_id) do
        nil ->
          %{
            kind: :license,
            filename: "SPDX:#{license_id}",
            text:
              "Upstream package omits a license file; declared license is #{license_id} " <>
                "(https://spdx.org/licenses/#{license_id}.html).",
            fallback?: true,
            license_id: license_id
          }

        text ->
          %{
            kind: :license,
            filename: "SPDX:#{license_id}",
            text: text,
            fallback?: true,
            license_id: license_id
          }
      end
    end)
  end

  defp read_entry(path, kind, license_id) do
    %{
      kind: kind,
      filename: Path.basename(path),
      text: File.read!(path),
      fallback?: false,
      license_id: license_id
    }
  end

  defp merge_kind(:notice, _), do: :notice
  defp merge_kind(_, :notice), do: :notice
  defp merge_kind(_, _), do: :license

  defp kind_rank(:license), do: 0
  defp kind_rank(:notice), do: 1

  defp drop_outer_blank_lines(lines) do
    lines
    |> Enum.drop_while(&(&1 == ""))
    |> Enum.reverse()
    |> Enum.drop_while(&(&1 == ""))
    |> Enum.reverse()
  end
end
