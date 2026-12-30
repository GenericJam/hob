defmodule Hob.Maintainer.Notices do
  @moduledoc """
  Generates and validates `THIRD_PARTY_NOTICES.md` from `cargo metadata --locked`,
  vendored crates, `gpui-component-assets`, bundled font checks, and Elixir
  runtime dependencies.
  """

  alias Hob.Maintainer.Notices.{Spdx, Texts}
  alias Hob.Maintainer.{NativeWorkspace, Paths}

  @default_output "THIRD_PARTY_NOTICES.md"

  # Published targets and feature sets from `.github/workflows/precompiled-nif.yml`
  # and `apps/hob_native/lib/hob/native/nif.ex`.
  @published_targets [
    "x86_64-unknown-linux-gnu",
    "aarch64-apple-darwin",
    "x86_64-pc-windows-msvc"
  ]

  @shipped_feature_sets [
    {"vanilla", "vanilla-host"},
    {"gpui-component", "gpui-component-host"},
    {"vanilla-inspect", "vanilla-host,inspect"},
    {"gpui-component-inspect", "gpui-component-host,inspect"}
  ]

  # Repository-owned Rust crates (not third-party).
  @workspace_crates MapSet.new(["hob_nif", "hob_core", "hob_components"])

  # Vendored crates under `apps/hob_native/native/compat/`.
  @vendored_crates [
    %{
      name: "gpui",
      dir: "apps/hob_native/native/compat/gpui",
      upstream:
        "https://github.com/zed-industries/zed/tree/1662f5f3f6497c5f80830ccdca1edfd1fc0c6c6a/crates/gpui",
      license: "Apache-2.0",
      notes: "PATCHES.md"
    },
    %{
      name: "gpui-component",
      dir: "apps/hob_native/native/compat/gpui-component",
      upstream:
        "https://github.com/longbridge/gpui-component/tree/5c5eb1db04dc1146bdec903a8ac74407bd6c2098/crates/ui",
      license: "Apache-2.0",
      notes: "README.md"
    },
    %{
      name: "gpui_linux",
      dir: "apps/hob_native/native/compat/gpui_linux",
      upstream:
        "https://github.com/zed-industries/zed/tree/1662f5f3f6497c5f80830ccdca1edfd1fc0c6c6a/crates/gpui_linux",
      license: "Apache-2.0",
      notes: "README.md"
    },
    %{
      name: "gpui_wgpu",
      dir: "apps/hob_native/native/compat/gpui_wgpu",
      upstream:
        "https://github.com/zed-industries/zed/tree/1662f5f3f6497c5f80830ccdca1edfd1fc0c6c6a/crates/gpui_wgpu",
      license: "Apache-2.0",
      notes: "README.md"
    },
    %{
      name: "taffy",
      dir: "apps/hob_native/native/compat/taffy",
      upstream: "https://crates.io/crates/taffy/0.13.0",
      license: "MIT",
      notes: "PATCHES.md"
    },
    %{
      name: "ztracing",
      dir: "apps/hob_native/native/compat/ztracing",
      upstream: "local stub standing in for Zed's crates/ztracing",
      license: "MIT OR Apache-2.0",
      notes: nil
    }
  ]

  # Zed crates that inherit their Apache-2.0 license via symlinked `LICENSE-APACHE`
  # in the Zed checkout while omitting `license` from their `Cargo.toml`.
  @verified_license_overrides %{
    {"gpui_shared_string", "0.1.0"} => "Apache-2.0",
    {"gpui_util", "0.1.0"} => "Apache-2.0"
  }

  # Runtime Hex roots of the shipped Elixir apps (`gpui`, `hob_components`, `hob_native`).
  # `hob_dev` is dev-only; `rustler` and `ex_doc` are `runtime: false`.
  @elixir_runtime_roots [
    {"file_system", true},
    {"req", true},
    {"phoenix_live_view", false},
    {"safe_rpc", false},
    {"rustler_precompiled", false}
  ]

  @font_extensions ~w(.ttf .otf .woff .woff2)

  @doc "Returns the default output path relative to the repository root."
  @spec default_output() :: String.t()
  def default_output, do: @default_output

  @doc "Returns the three published Rust targets."
  @spec published_targets() :: [String.t()]
  def published_targets, do: @published_targets

  @doc "Returns the shipped `{variant, cargo_features}` pairs."
  @spec shipped_feature_sets() :: [{String.t(), String.t()}]
  def shipped_feature_sets, do: @shipped_feature_sets

  @doc "Generates the full `THIRD_PARTY_NOTICES.md` binary from the current repository."
  @spec generate!() :: String.t()
  def generate! do
    root = Paths.root()
    rust_packages = collect_rust_packages!()
    assets_info = inspect_gpui_component_assets(rust_packages)
    fonts = find_bundled_fonts(root)
    elixir_packages = collect_elixir_packages!(root)

    render(root, rust_packages, assets_info, fonts, elixir_packages)
  end

  @doc "Checks whether `path` matches `expected`, raising with a clear message if stale or missing."
  @spec check!(Path.t(), String.t()) :: :ok
  def check!(path, expected) do
    case File.read(path) do
      {:ok, ^expected} ->
        :ok

      {:ok, _stale} ->
        Mix.raise("#{path} is out of date; run mix hob.notices")

      {:error, :enoent} ->
        Mix.raise("#{path} is missing; run mix hob.notices")

      {:error, reason} ->
        Mix.raise("could not read #{path}: #{:file.format_error(reason)}")
    end
  end

  @doc "Renders the Markdown document from already-collected package maps (also used in tests)."
  @spec render(Path.t(), [map()], map(), [String.t()], [map()]) :: String.t()
  def render(root, rust_packages, assets_info, bundled_fonts, elixir_packages) do
    vendored_names = MapSet.new(@vendored_crates, & &1.name)

    {vendored_pkgs, third_party_rust} =
      Enum.split_with(rust_packages, &MapSet.member?(vendored_names, &1.name))

    cc0_sample =
      rust_packages
      |> Enum.filter(&(&1.license == "CC0-1.0"))
      |> Enum.map(& &1.dir)
      |> Texts.find_license_sample("CC0 1.0")

    extra_fallbacks = if cc0_sample, do: %{"CC0-1.0" => cc0_sample}, else: %{}
    standard_fallbacks = Texts.standard_fallbacks(root, extra_fallbacks)

    pool = Texts.new_pool()

    {vendored_rows, pool} =
      resolve_entries(
        Enum.map(@vendored_crates, &merge_vendored_entry(&1, vendored_pkgs, root)),
        pool,
        standard_fallbacks
      )

    {rust_rows, pool} = resolve_entries(third_party_rust, pool, standard_fallbacks)
    {elixir_rows, pool} = resolve_entries(elixir_packages, pool, standard_fallbacks)

    finalized = Texts.finalize(pool)

    build_markdown(%{
      vendored_rows: vendored_rows,
      rust_rows: rust_rows,
      elixir_rows: elixir_rows,
      assets_info: assets_info,
      bundled_fonts: bundled_fonts,
      finalized: finalized
    })
  end

  @doc "Validates a package's license expression or raises with package details."
  @spec evaluate_license!(String.t(), String.t(), String.t() | nil) :: Spdx.choice()
  def evaluate_license!(name, version, license) do
    case Spdx.evaluate(license) do
      {:ok, choice} ->
        choice

      {:error, reason} ->
        Mix.raise("rejected license for #{name} #{version}: #{reason}")
    end
  end

  @doc "Finds any font files bundled outside test/fixture directories."
  @spec find_bundled_fonts(Path.t()) :: [String.t()]
  def find_bundled_fonts(root) do
    apps_dir = Path.join(root, "apps")

    apps_dir
    |> walk_files()
    |> Enum.filter(fn path ->
      ext = path |> Path.extname() |> String.downcase()
      rel = Path.relative_to(path, root)
      ext in @font_extensions and not ignored_font_path?(rel)
    end)
    |> Enum.map(&Path.relative_to(&1, root))
    |> Enum.sort()
  end

  @doc "Classifies SVG icons in a `gpui-component-assets` icons directory."
  @spec classify_icons(Path.t()) :: %{
          total: non_neg_integer(),
          lucide: [String.t()],
          other: [String.t()]
        }
  def classify_icons(icons_dir) do
    case File.ls(icons_dir) do
      {:ok, entries} ->
        svgs =
          entries
          |> Enum.filter(&String.ends_with?(&1, ".svg"))
          |> Enum.sort()

        {lucide, other} =
          Enum.split_with(svgs, fn name ->
            content = File.read!(Path.join(icons_dir, name))
            String.contains?(String.downcase(content), "lucide")
          end)

        %{total: length(svgs), lucide: lucide, other: other}

      {:error, _reason} ->
        %{total: 0, lucide: [], other: []}
    end
  end

  @doc "Reads runtime Hex package metadata from `mix.lock` and `deps/`."
  @spec collect_elixir_packages!(Path.t()) :: [map()]
  def collect_elixir_packages!(root) do
    lock = parse_mix_lock!(Path.join(root, "mix.lock"))
    resolved = walk_elixir_roots(@elixir_runtime_roots, lock, %{})

    resolved
    |> Enum.sort_by(fn {name, _opt?} -> name end)
    |> Enum.map(fn {name, opt?} ->
      version = hex_version!(lock, name)
      dir = Path.join([root, "deps", name])
      license = hex_license!(dir, name, version)
      choice = evaluate_license!(name, version, license)

      %{
        kind: :elixir,
        name: name,
        version: version,
        optional?: opt?,
        license: license,
        choice: choice,
        source: "https://hex.pm/packages/#{name}/#{version}",
        dir: dir,
        fallback_dirs: []
      }
    end)
  end

  defp collect_rust_packages! do
    @published_targets
    |> Enum.flat_map(fn target ->
      Enum.map(@shipped_feature_sets, fn {_variant, features} ->
        metadata = fetch_metadata!(target, features)
        reachable_runtime_packages(metadata, "hob_nif")
      end)
    end)
    |> Enum.reduce(%{}, fn pkgs, acc -> Map.merge(acc, pkgs) end)
    |> Map.values()
    |> Enum.reject(&MapSet.member?(@workspace_crates, &1["name"]))
    |> Enum.map(&normalize_rust_package!/1)
    |> Enum.sort_by(&{&1.name, &1.version, &1.source})
  end

  defp fetch_metadata!(target, features) do
    NativeWorkspace.output!([
      "metadata",
      "--format-version",
      "1",
      "--filter-platform",
      target,
      "--no-default-features",
      "--features",
      features
    ])
    |> :json.decode()
  end

  defp reachable_runtime_packages(
         %{"packages" => packages, "resolve" => %{"nodes" => nodes}},
         root_name
       ) do
    pkgs_by_id = Map.new(packages, &{&1["id"], &1})
    nodes_by_id = Map.new(nodes, &{&1["id"], &1})

    root_id =
      packages
      |> Enum.find(&(&1["name"] == root_name))
      |> case do
        nil -> Mix.raise("Cargo package #{inspect(root_name)} not found in metadata")
        pkg -> pkg["id"]
      end

    walk_cargo_graph([root_id], nodes_by_id, MapSet.new())
    |> Map.new(fn id -> {id, Map.fetch!(pkgs_by_id, id)} end)
  end

  defp walk_cargo_graph([], _nodes, visited), do: visited

  defp walk_cargo_graph([id | rest], nodes, visited) do
    if MapSet.member?(visited, id) do
      walk_cargo_graph(rest, nodes, visited)
    else
      next =
        nodes
        |> Map.get(id, %{})
        |> Map.get("deps", [])
        |> Enum.filter(fn dep ->
          dep
          |> Map.get("dep_kinds", [])
          |> Enum.any?(&(Map.get(&1, "kind") == nil))
        end)
        |> Enum.map(& &1["pkg"])

      walk_cargo_graph(next ++ rest, nodes, MapSet.put(visited, id))
    end
  end

  defp normalize_rust_package!(pkg) do
    name = pkg["name"]
    version = pkg["version"]
    manifest = pkg["manifest_path"]
    dir = Path.dirname(manifest)
    raw_license = pkg["license"]

    license =
      case raw_license do
        value when is_binary(value) and value != "" -> value
        _ -> Map.get(@verified_license_overrides, {name, version})
      end

    override? = raw_license in [nil, ""] and is_binary(license)
    choice = evaluate_license!(name, version, license)

    %{
      kind: :rust,
      name: name,
      version: version,
      license: license,
      license_override?: override?,
      choice: choice,
      source: format_cargo_source(pkg),
      dir: dir,
      fallback_dirs: git_fallback_dirs(pkg, dir)
    }
  end

  defp format_cargo_source(%{"source" => nil, "manifest_path" => manifest}) do
    root = Paths.root()
    rel = manifest |> Path.dirname() |> Path.relative_to(root)
    rel
  end

  defp format_cargo_source(
         %{"source" => "registry+https://github.com/rust-lang/crates.io-index"} = pkg
       ),
       do: "https://crates.io/crates/#{pkg["name"]}/#{pkg["version"]}"

  defp format_cargo_source(%{"source" => source}) when is_binary(source), do: source

  defp git_fallback_dirs(%{"source" => "git+" <> _}, dir) do
    [Path.expand("..", dir), Path.expand("../..", dir)]
    |> Enum.filter(&File.dir?/1)
  end

  defp git_fallback_dirs(_pkg, _dir), do: []

  defp merge_vendored_entry(spec, vendored_pkgs, root) do
    dir = Path.join(root, spec.dir)
    match = Enum.find(vendored_pkgs, &(&1.name == spec.name))
    version = (match && match.version) || "local"
    choice = evaluate_license!(spec.name, version, spec.license)
    patched_files = list_patched_files(dir)

    %{
      kind: :vendored,
      name: spec.name,
      version: version,
      license: spec.license,
      choice: choice,
      source: spec.dir,
      upstream: spec.upstream,
      notes: spec.notes,
      patched_files: patched_files,
      dir: dir,
      fallback_dirs: []
    }
  end

  defp list_patched_files(dir) do
    dir
    |> walk_files()
    |> Enum.filter(fn path ->
      case File.read(path) do
        {:ok, content} -> String.contains?(content, "HOB PATCH")
        {:error, _} -> false
      end
    end)
    |> Enum.map(&Path.relative_to(&1, dir))
    |> Enum.sort()
  end

  defp inspect_gpui_component_assets(rust_packages) do
    case Enum.find(rust_packages, &(&1.name == "gpui-component-assets")) do
      nil ->
        %{present?: false, total: 0, lucide: [], other: []}

      pkg ->
        icons_dir = Path.join(pkg.dir, "assets/icons")
        info = classify_icons(icons_dir)

        Map.merge(info, %{
          present?: true,
          version: pkg.version,
          license: pkg.license,
          source: pkg.source
        })
    end
  end

  defp resolve_entries(entries, pool, standard_fallbacks) do
    Enum.map_reduce(entries, pool, fn entry, acc_pool ->
      raw_texts =
        Texts.collect_for_package(
          entry.dir,
          entry.choice.chosen,
          Map.get(entry, :fallback_dirs, []),
          standard_fallbacks
        )

      label = "#{entry.name} #{entry.version}"

      {refs, next_pool} =
        Enum.map_reduce(raw_texts, acc_pool, fn raw, inner_pool ->
          {digest, updated} = Texts.put(inner_pool, raw.kind, raw.text, label)

          {%{digest: digest, kind: raw.kind, fallback?: raw.fallback?, filename: raw.filename},
           updated}
        end)

      {Map.put(entry, :text_refs, Enum.uniq_by(refs, & &1.digest)), next_pool}
    end)
  end

  defp build_markdown(data) do
    %{
      vendored_rows: vendored_rows,
      rust_rows: rust_rows,
      elixir_rows: elixir_rows,
      assets_info: assets_info,
      bundled_fonts: bundled_fonts,
      finalized: finalized
    } = data

    id_by_hash = finalized.id_by_hash

    or_summary =
      (vendored_rows ++ rust_rows ++ elixir_rows)
      |> Enum.flat_map(& &1.choice.choices_made)
      |> Enum.uniq()
      |> Enum.sort()

    or_lines =
      case or_summary do
        [] ->
          ["None."]

        items ->
          Enum.map(items, fn {picked, options} ->
            "- `#{Enum.join(options, " OR ")}` -> chose `#{picked}`"
          end)
      end

    sections = [
      header_section(
        length(vendored_rows),
        length(rust_rows),
        length(elixir_rows),
        length(finalized.entries)
      ),
      or_policy_section(or_lines),
      vendored_section(vendored_rows, id_by_hash),
      assets_section(assets_info),
      fonts_section(bundled_fonts),
      elixir_section(elixir_rows, id_by_hash),
      rust_section(rust_rows, id_by_hash),
      texts_section(finalized.entries)
    ]

    Enum.join(sections, "\n\n") <> "\n"
  end

  defp header_section(vendored_count, rust_count, elixir_count, text_count) do
    """
    # Third-Party Notices

    This file lists the third-party software, assets, and license/notice texts included
    in hob and its shipped native libraries. It is generated by `mix hob.notices` and
    checked with `mix hob.notices --check`.

    - Project license: MIT (`LICENSE`)
    - Native targets covered: #{Enum.map_join(@published_targets, ", ", &"`#{&1}`")}
    - Shipped feature sets covered: #{Enum.map_join(@shipped_feature_sets, ", ", fn {v, f} -> "`#{v}` (`#{f}`)" end)}
    - Summary: #{vendored_count} vendored crates, #{rust_count} third-party Rust crates, #{elixir_count} Elixir runtime packages, #{text_count} deduplicated license/notice texts

    Note on Cargo feature unification: `cargo metadata` unifies features across workspace
    `[dev-dependencies]`, so `apps/hob_native/native/Cargo.toml`'s dev-dependency on
    `gpui` with `test-support` causes `gpui/test-support` (including `proptest`) to appear
    in all four feature-set queries. It is actually compiled into the shipped `-inspect`
    artifacts anyway, so this list is a superset of every shipped binary.

    Note on `gpui_shared_string` and `gpui_util`: Zed omits `license` from their
    `Cargo.toml`, but both directories symlink `LICENSE-APACHE` to Zed's root
    `LICENSE-APACHE`. This tool applies an explicit `Apache-2.0` override for both.

    Note on `option-ext` (`MPL-2.0`): weak copyleft at the file level. It is used
    unmodified as a transitive dependency; see its crate source for full source code.\
    """
  end

  defp or_policy_section(or_lines) do
    order = Enum.map_join(Spdx.allow_list(), ", ", &"`#{&1}`")

    Enum.join(
      [
        "## License Selection for `OR` Expressions",
        "",
        "When a dependency offers multiple licenses with `OR` (or legacy `/`), this tool",
        "selects the first allowed license in the following preference order:",
        "",
        order,
        "",
        "`MIT` is preferred first because hob itself is MIT-licensed and MIT carries the",
        "simplest redistribution requirements. `Apache-2.0` is second for its explicit",
        "patent grant. Expressions matching the release check's GPL-3/AGPL-3 rule",
        "(`~r/(?:A?GPL)-3(?:\\.0)?(?:-or-later)?/`) are always refused. Non-GPL-3 disallowed",
        "branches in an `OR` expression (such as `GPL-2.0-only` in `self_cell`) are not",
        "selected.",
        "",
        "Choices made in this build:",
        ""
      ] ++ or_lines,
      "\n"
    )
  end

  defp vendored_section(rows, id_by_hash) do
    header = [
      "## Vendored and Patched Crates",
      "",
      "Copies under `apps/hob_native/native/compat/` are compiled into the native library.",
      "Modified files carry `HOB PATCH:` markers per Apache-2.0 section 4(b).",
      "",
      "| Crate | Version | License | Chosen | Local Path | Upstream | Patched Files | Texts |",
      "| --- | --- | --- | --- | --- | --- | --- | --- |"
    ]

    body =
      Enum.map(rows, fn row ->
        refs = format_refs(row.text_refs, id_by_hash)
        patched_count = length(row.patched_files)
        notes = if row.notes, do: " (`#{row.notes}`)", else: ""

        "| #{row.name} | #{row.version} | `#{row.license}` | `#{Enum.join(row.choice.chosen, " AND ")}` | `#{row.source}` | #{row.upstream} | #{patched_count}#{notes} | #{refs} |"
      end)

    Enum.join(header ++ body, "\n")
  end

  defp assets_section(%{present?: false}) do
    "## `gpui-component-assets` Icons\n\n`gpui-component-assets` was not present in the resolved graph."
  end

  defp assets_section(assets_info) do
    other_list = Enum.map_join(assets_info.other, ", ", &"`#{&1}`")

    """
    ## `gpui-component-assets` Icons

    `gpui-component-assets` #{assets_info.version} (`#{assets_info.license}`) embeds
    #{assets_info.total} SVG icons via `rust-embed` in the `gpui-component` and
    `gpui-component-inspect` native builds:

    - #{length(assets_info.lucide)} icons carry `class="lucide ..."` (from Lucide Icons, <https://lucide.dev>, ISC license; upstream `gpui-component` credits Lucide in its README).
    - #{length(assets_info.other)} icons do not carry a Lucide class: #{other_list}. These are distributed as part of `gpui-component-assets` (`#{assets_info.license}`); `github.svg` is the GitHub mark (subject to GitHub trademark terms).\
    """
  end

  defp fonts_section([]) do
    """
    ## Bundled Fonts

    No font files are bundled in hob's runtime packages or native libraries.

    - `apps/hob_native/native/compat/gpui/src/svg_renderer.rs` loads `IBMPlexSans-Regular.ttf`
      and `Lilex-Regular.ttf` only from the caller's `AssetSource` at runtime (and references
      them in `#[cfg(test)]`).
    - `apps/hob_native/test/support/fixtures/digits.ttf` is a test-only fixture and is not
      included in the shipped library.\
    """
  end

  defp fonts_section(fonts) do
    lines = Enum.map(fonts, &"- `#{&1}`")
    Enum.join(["## Bundled Fonts", ""] ++ lines, "\n")
  end

  defp elixir_section(rows, id_by_hash) do
    header = [
      "## Elixir Runtime Packages",
      "",
      "Runtime Hex dependencies reachable from `gpui`, `hob_components`, and `hob_native`",
      "(excluding `hob_dev`, dev/test-only deps, and `runtime: false` build tools).",
      "Optional packages are included when an app depends on `:file_system` or `:req`.",
      "",
      "| Package | Version | Scope | License | Chosen | Source | Texts |",
      "| --- | --- | --- | --- | --- | --- | --- |"
    ]

    body =
      Enum.map(rows, fn row ->
        scope = if row.optional?, do: "optional", else: "required"
        refs = format_refs(row.text_refs, id_by_hash)

        "| #{row.name} | #{row.version} | #{scope} | `#{row.license}` | `#{Enum.join(row.choice.chosen, " AND ")}` | #{row.source} | #{refs} |"
      end)

    Enum.join(header ++ body, "\n")
  end

  defp rust_section(rows, id_by_hash) do
    header = [
      "## Third-Party Rust Crates",
      "",
      "Union of normal (non-dev, non-build) dependencies reachable from `hob_nif` across",
      "the three published targets and four shipped feature sets.",
      "",
      "| Crate | Version | License Expression | Chosen | Source | Texts |",
      "| --- | --- | --- | --- | --- | --- |"
    ]

    body =
      Enum.map(rows, fn row ->
        override_note = if Map.get(row, :license_override?, false), do: " (override)", else: ""
        refs = format_refs(row.text_refs, id_by_hash)

        "| #{row.name} | #{row.version} | `#{row.license}`#{override_note} | `#{Enum.join(row.choice.chosen, " AND ")}` | #{row.source} | #{refs} |"
      end)

    Enum.join(header ++ body, "\n")
  end

  defp texts_section(entries) do
    header = ["## License and Notice Texts", "", "Identical texts are merged below."]

    blocks =
      Enum.map(entries, fn entry ->
        kind_label = if entry.kind == :notice, do: "notice", else: "license"
        used_by = format_used_by(entry.labels)
        fence = fence_for(entry.text)

        """
        ### #{entry.id} (#{kind_label})

        Used by (#{length(entry.labels)}): #{used_by}

        #{fence}text
        #{entry.text}
        #{fence}\
        """
      end)

    Enum.join(header ++ blocks, "\n\n")
  end

  defp format_refs(refs, id_by_hash) do
    refs
    |> Enum.map(fn ref ->
      id = Map.fetch!(id_by_hash, ref.digest)
      suffix = if ref.fallback?, do: "*", else: ""
      "[#{id}](##{String.downcase(id)}-#{kind_slug(ref.kind)})#{suffix}"
    end)
    |> Enum.uniq()
    |> Enum.join(", ")
  end

  defp kind_slug(:notice), do: "notice"
  defp kind_slug(:license), do: "license"

  defp format_used_by(labels) do
    Enum.join(labels, ", ")
  end

  # Ensure embedded license text containing backticks cannot close the Markdown fence.
  defp fence_for(text) do
    max_run =
      ~r/`+/
      |> Regex.scan(text)
      |> Enum.map(fn [match] -> byte_size(match) end)
      |> Enum.max(fn -> 0 end)

    String.duplicate("`", max(3, max_run + 1))
  end

  defp parse_mix_lock!(path) do
    content = File.read!(path)

    case Code.string_to_quoted(content) do
      {:ok, {:%{}, _meta, pairs}} ->
        Map.new(pairs, fn {k, v} ->
          key = k |> eval_literal!() |> to_string()
          val = eval_literal!(v)
          {key, val}
        end)

      other ->
        Mix.raise("unexpected mix.lock format: #{inspect(other)}")
    end
  end

  # Evaluates only pure AST literals from `mix.lock` without executing arbitrary code.
  defp eval_literal!(lit)
       when is_atom(lit) or is_binary(lit) or is_integer(lit) or is_float(lit),
       do: lit

  defp eval_literal!(list) when is_list(list), do: Enum.map(list, &eval_literal!/1)

  defp eval_literal!({:{}, _meta, items}),
    do: items |> Enum.map(&eval_literal!/1) |> List.to_tuple()

  defp eval_literal!({a, b}), do: {eval_literal!(a), eval_literal!(b)}

  defp walk_elixir_roots([], _lock, seen), do: seen

  defp walk_elixir_roots([{name, opt?} | rest], lock, seen) do
    prev = Map.get(seen, name)

    if prev != nil and (prev == false or opt? == true) do
      walk_elixir_roots(rest, lock, seen)
    else
      children =
        case Map.get(lock, name) do
          {:hex, _pkg, _ver, _sum, _managers, reqs, _repo, _outer} ->
            for {rname, _req, ropts} <- reqs,
                not Keyword.get(ropts, :optional, false),
                do: {to_string(rname), opt?}

          _ ->
            []
        end

      walk_elixir_roots(rest ++ children, lock, Map.put(seen, name, opt?))
    end
  end

  defp hex_version!(lock, name) do
    case Map.get(lock, name) do
      {:hex, _pkg, version, _sum, _managers, _reqs, _repo, _outer} -> version
      other -> Mix.raise("missing Hex lock entry for #{inspect(name)}: #{inspect(other)}")
    end
  end

  defp hex_license!(dir, name, version) do
    meta_path = Path.join(dir, "hex_metadata.config")

    case :file.consult(String.to_charlist(meta_path)) do
      {:ok, terms} ->
        meta = Map.new(terms)

        case Map.get(meta, "licenses") do
          [single] when is_binary(single) -> single
          list when is_list(list) and list != [] -> Enum.join(list, " AND ")
          _ -> Mix.raise("missing licenses in hex_metadata.config for #{name} #{version}")
        end

      {:error, reason} ->
        Mix.raise("could not read #{meta_path}: #{inspect(reason)}")
    end
  end

  defp ignored_font_path?(rel) do
    String.contains?(rel, "/test/") or
      String.contains?(rel, "/fixtures/") or
      String.contains?(rel, "/target/") or
      String.contains?(rel, "/_build/")
  end

  defp walk_files(dir) do
    case File.ls(dir) do
      {:ok, entries} ->
        Enum.flat_map(entries, fn entry ->
          path = Path.join(dir, entry)

          cond do
            File.dir?(path) -> walk_files(path)
            File.regular?(path) -> [path]
            true -> []
          end
        end)

      {:error, _reason} ->
        []
    end
  end
end
