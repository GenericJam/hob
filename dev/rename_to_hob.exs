#!/usr/bin/env elixir
# Re-runnable rename tool: renames the GPUI Elixir fork to hob while keeping
# upstream GPUI toolkit references, history, copyrights, and vendored code.
#
# Usage:
#   elixir dev/rename_to_hob.exs --dry-run [--root DIR] [--verbose]
#   elixir dev/rename_to_hob.exs --apply [--root DIR] [--no-generators]
#   elixir dev/rename_to_hob.exs --audit [--root DIR]

defmodule RenameToHob do
  @rules_path Path.join(__DIR__, "rename_to_hob/rules.exs")
  @sentinel_prefix "\x1eHOB_KEEP_"
  @sentinel_suffix "\x1e"

  def main(args) do
    {opts, rest, invalid} =
      OptionParser.parse(args,
        strict: [
          dry_run: :boolean,
          apply: :boolean,
          audit: :boolean,
          root: :string,
          verbose: :boolean,
          no_generators: :boolean
        ]
      )

    if rest != [] or invalid != [] do
      IO.puts(:stderr, "Invalid arguments: #{inspect(rest ++ invalid)}")
      System.halt(2)
    end

    mode = choose_mode(opts)
    root = Path.expand(opts[:root] || File.cwd!())
    {rules, _binding} = Code.eval_file(@rules_path)

    case mode do
      :audit -> run_audit(root, rules)
      :dry_run -> run_rename(root, rules, apply?: false, verbose?: opts[:verbose] == true, generators?: false)
      :apply -> run_rename(root, rules, apply?: true, verbose?: opts[:verbose] == true, generators?: opts[:no_generators] != true)
    end
  end

  defp choose_mode(opts) do
    modes =
      [
        if(opts[:apply], do: :apply),
        if(opts[:audit], do: :audit),
        if(opts[:dry_run], do: :dry_run)
      ]
      |> Enum.reject(&is_nil/1)

    case modes do
      [] -> :dry_run
      [mode] -> mode
      _multiple ->
        IO.puts(:stderr, "Specify only one of --dry-run, --apply, or --audit")
        System.halt(2)
    end
  end

  ## Rename pipeline

  defp run_rename(root, rules, opts) do
    apply? = opts[:apply?]
    verbose? = opts[:verbose?]
    files = list_files(root)

    stale_deletes = find_stale_release_files(root, files, rules)
    file_renames = plan_file_renames(files, stale_deletes, rules)
    content_changes = plan_content_changes(root, files, stale_deletes, rules)
    skipped_generated = Enum.filter(files, &generated?(&1, rules))

    verb = if apply?, do: "Applied", else: "Dry-run"
    IO.puts("#{verb} summary for #{root}:")
    IO.puts("  Files to delete (stale release metadata): #{length(stale_deletes)}")
    IO.puts("  Files to rename: #{length(file_renames)}")
    IO.puts("  Files with content changes: #{length(content_changes)}")
    IO.puts("  Generated files left to generators: #{length(skipped_generated)}")

    if verbose? or not apply? do
      Enum.each(stale_deletes, &IO.puts("  DELETE #{&1}"))
      Enum.each(file_renames, fn {from, to} -> IO.puts("  RENAME #{from} -> #{to}") end)
      Enum.each(content_changes, fn {rel, _new, stats} -> IO.puts("  EDIT   #{rel} (#{stats})") end)
    end

    if apply? do
      Enum.each(content_changes, fn {rel, new_content, _stats} ->
        File.write!(Path.join(root, rel), new_content)
      end)

      Enum.each(stale_deletes, fn rel ->
        File.rm!(Path.join(root, rel))
      end)

      apply_file_renames(root, file_renames)
      remove_empty_old_dirs(root, files, rules)

      if opts[:generators?] do
        run_generators(root)
      else
        IO.puts("  Skipped generators (--no-generators). Run mix rustq.gen and mix hob.tailwind.palette.")
      end
    else
      IO.puts("  No files modified. Re-run with --apply to write changes.")
    end
  end

  defp list_files(root) do
    if File.exists?(Path.join(root, ".git")) do
      case System.cmd("git", ["ls-files", "-z"], cd: root) do
        {out, 0} ->
          out
          |> String.split(<<0>>, trim: true)
          |> Enum.filter(&File.regular?(Path.join(root, &1)))
          |> Enum.sort()

        _other ->
          walk_files(root, root)
      end
    else
      walk_files(root, root)
    end
  end

  defp walk_files(root, dir) do
    dir
    |> File.ls!()
    |> Enum.sort()
    |> Enum.flat_map(fn entry ->
      if entry in [".git", "_build", "deps", "target", "node_modules"] do
        []
      else
        full = Path.join(dir, entry)
        if File.dir?(full), do: walk_files(root, full), else: [Path.relative_to(full, root)]
      end
    end)
  end

  defp find_stale_release_files(root, files, rules) do
    Enum.filter(files, fn rel ->
      base = Path.basename(rel)

      case Enum.find(rules.stale_release_files, fn {name, _marker} -> name == base end) do
        nil ->
          false

        {_name, marker} ->
          String.contains?(rel, "/native/") == false and
            String.starts_with?(rel, "apps/") and
            match?({:ok, content} when is_binary(content), File.read(Path.join(root, rel))) and
            String.contains?(File.read!(Path.join(root, rel)), marker)
      end
    end)
  end

  defp plan_file_renames(files, stale_deletes, rules) do
    stale_set = MapSet.new(stale_deletes)

    files
    |> Enum.reject(&MapSet.member?(stale_set, &1))
    |> Enum.map(fn rel -> {rel, rename_path(rel, rules)} end)
    |> Enum.reject(fn {from, to} -> from == to end)
  end

  def rename_path(rel, rules) do
    cond do
      skip_path?(rel, rules) -> rel
      String.contains?(rel, "/native/compat/") -> rename_compat_prefix(rel, rules)
      true -> rename_segments(Path.split(rel), rules.path_segment_renames)
    end
  end

  defp rename_compat_prefix(rel, rules) do
    [prefix, rest] = String.split(rel, "/native/compat/", parts: 2)
    renamed_prefix = rename_segments(Path.split(prefix), rules.path_segment_renames)
    renamed_prefix <> "/native/compat/" <> rest
  end

  defp rename_segments(segments, map) do
    segments
    |> Enum.map(&Map.get(map, &1, &1))
    |> Path.join()
  end

  defp apply_file_renames(root, renames) do
    Enum.each(renames, fn {from, to} ->
      src = Path.join(root, from)
      dst = Path.join(root, to)
      File.mkdir_p!(Path.dirname(dst))
      File.rename!(src, dst)
    end)
  end

  defp remove_empty_old_dirs(root, orig_files, rules) do
    old_dirs =
      orig_files
      |> Enum.map(&Path.dirname/1)
      |> Enum.flat_map(&ancestors/1)
      |> Enum.uniq()
      |> Enum.reject(&(&1 == "." or String.contains?(&1, "/native/compat")))
      |> Enum.filter(fn dir -> rename_path(dir, rules) != dir end)
      |> Enum.sort_by(&(-length(Path.split(&1))))

    Enum.each(old_dirs, fn dir ->
      full = Path.join(root, dir)
      if File.dir?(full) and File.ls!(full) == [], do: File.rmdir!(full)
    end)
  end

  defp ancestors("."), do: []

  defp ancestors(dir) do
    parent = Path.dirname(dir)
    if parent == dir, do: [dir], else: [dir | ancestors(parent)]
  end

  defp plan_content_changes(root, files, stale_deletes, rules) do
    stale_set = MapSet.new(stale_deletes)

    files
    |> Enum.reject(&MapSet.member?(stale_set, &1))
    |> Enum.flat_map(fn rel ->
      cond do
        skip_path?(rel, rules) ->
          []

        rel in rules.skip_exact_files ->
          []

        generated?(rel, rules) ->
          []

        binary_path?(rel, rules) ->
          []

        true ->
          full = Path.join(root, rel)
          content = File.read!(full)

          if String.contains?(content, <<0>>) do
            []
          else
            norm_rel = rename_path(rel, rules)
            updated = transform_file(rel, norm_rel, content, rules)

            if updated != content do
              lines_changed = count_changed_lines(content, updated)
              [{rel, updated, "#{lines_changed} line(s)"}]
            else
              []
            end
          end
      end
    end)
  end

  defp transform_file(rel, norm_rel, content, rules) do
    cond do
      String.contains?(rel, "/native/compat/") ->
        apply_pairs(content, rules.compat_markers)

      changelog?(rel) ->
        transform_changelog(norm_rel, content, rules)

      true ->
        transform_text(norm_rel, content, rules)
    end
  end

  defp changelog?(rel) do
    rel == "CHANGELOG.md" or Regex.match?(~r{^apps/[^/]+/CHANGELOG\.md$}, rel)
  end

  defp transform_changelog(norm_rel, content, rules) do
    case Regex.run(~r/^## \d+\.\d+\.\d+/m, content, return: :index) do
      nil ->
        transform_text(norm_rel, content, rules)

      [{idx, _len}] ->
        head = binary_part(content, 0, idx)
        tail = binary_part(content, idx, byte_size(content) - idx)
        transform_text(norm_rel, head, rules) <> tail
    end
  end

  defp transform_text(norm_rel, content, rules) do
    if String.contains?(content, @sentinel_prefix) do
      raise "Input already contains sentinel #{@sentinel_prefix} in #{norm_rel}"
    end

    # File-specific edits run first on exact pre-rename phrases (like versions and URLs)
    # where the general rules must not change the surrounding context differently.
    content =
      norm_rel
      |> file_rules(rules)
      |> then(&apply_pairs(content, &1))

    # Rename path prefixes and our crate/app names before protecting compat/gpui* and
    # gpui-component so compound names like gpui_nif_gpui-component-inspect become
    # hob_nif_gpui-component-inspect cleanly.
    content = apply_pairs(content, rules.pre_protect_replacements)

    {protected, tokens} = protect(content, rules)

    replaced =
      protected
      |> apply_pairs(rules.rename_env_vars)
      |> apply_pairs(rules.code_replacements)
      |> apply_regexes(rules.code_regex_replacements)
      |> apply_pairs(rules.prose_replacements)

    restored = restore(replaced, tokens)

    # Second pass of file-specific rules whose target text matches post-code_replacements.
    restored =
      norm_rel
      |> file_rules(rules)
      |> then(&apply_pairs(restored, &1))

    if String.ends_with?(norm_rel, [".ex", ".exs"]) do
      sort_alias_blocks(restored)
    else
      restored
    end
  end

  defp file_rules(norm_rel, rules) do
    rules.file_specific_replacements
    |> Enum.filter(fn {pattern, _pairs} -> pattern == norm_rel end)
    |> Enum.flat_map(fn {_pattern, pairs} -> pairs end)
  end

  defp protect(content, rules) do
    exact_tokens =
      (rules.keep_env_vars ++ rules.toolkit_tokens)
      |> Enum.uniq()
      |> Enum.sort_by(&(-byte_size(&1)))

    {content, tokens} =
      Enum.reduce(exact_tokens, {content, %{}}, fn token, {acc, map} ->
        if String.contains?(acc, token) do
          key = "#{@sentinel_prefix}#{map_size(map)}#{@sentinel_suffix}"
          {String.replace(acc, token, key), Map.put(map, key, token)}
        else
          {acc, map}
        end
      end)

    Enum.reduce(rules.protected_regexes, {content, tokens}, fn regex, {acc, map} ->
      matches =
        regex
        |> Regex.scan(acc)
        |> List.flatten()
        |> Enum.uniq()
        |> Enum.sort_by(&(-byte_size(&1)))

      Enum.reduce(matches, {acc, map}, fn match, {inner, inner_map} ->
        key = "#{@sentinel_prefix}#{map_size(inner_map)}#{@sentinel_suffix}"
        {String.replace(inner, match, key), Map.put(inner_map, key, match)}
      end)
    end)
  end

  defp restore(content, tokens) do
    # Restore in reverse insertion order so nested matches unwind cleanly.
    tokens
    |> Enum.sort_by(fn {key, _val} ->
      key
      |> String.trim_leading(@sentinel_prefix)
      |> String.trim_trailing(@sentinel_suffix)
      |> String.to_integer()
    end, :desc)
    |> Enum.reduce(content, fn {key, val}, acc -> String.replace(acc, key, val) end)
  end

  defp apply_pairs(content, pairs) do
    Enum.reduce(pairs, content, fn {from, to}, acc -> String.replace(acc, from, to) end)
  end

  defp apply_regexes(content, pairs) do
    Enum.reduce(pairs, content, fn {regex, replacement}, acc ->
      Regex.replace(regex, acc, replacement)
    end)
  end

  # Sort contiguous single-line `alias` blocks with identical indentation so Credo's
  # Readability.AliasOrder stays happy after GPUI -> Hob moves modules from G to H.
  defp sort_alias_blocks(content) do
    ends_with_newline? = String.ends_with?(content, "\n")
    lines = String.split(content, "\n", trim: false)
    lines = if ends_with_newline?, do: List.delete_at(lines, -1), else: lines

    result = sort_lines(lines, [])
    joined = Enum.join(result, "\n")
    if ends_with_newline?, do: joined <> "\n", else: joined
  end

  defp sort_lines([], acc), do: Enum.reverse(acc)

  defp sort_lines([line | rest], acc) do
    case alias_entry(line) do
      nil ->
        sort_lines(rest, [line | acc])

      {indent, key} ->
        {block, remaining} = take_alias_block(rest, indent, [{line, key}])
        sorted = block |> Enum.sort_by(&elem(&1, 1)) |> Enum.map(&elem(&1, 0))
        sort_lines(remaining, Enum.reverse(sorted) ++ acc)
    end
  end

  defp take_alias_block([line | rest], indent, acc) do
    case alias_entry(line) do
      {^indent, key} -> take_alias_block(rest, indent, [{line, key} | acc])
      _other -> {Enum.reverse(acc), [line | rest]}
    end
  end

  defp take_alias_block([], _indent, acc), do: {Enum.reverse(acc), []}

  defp alias_entry(line) do
    case Regex.run(~r/^([ \t]*)alias ([A-Za-z0-9_.\{\}, ]+)$/, line) do
      [_, indent, expr] ->
        if String.contains?(expr, "{") and not String.contains?(expr, "}") do
          nil
        else
          mod = expr |> String.split(~r/[\s,{]/, parts: 2) |> hd()
          {indent, String.downcase(mod)}
        end

      nil ->
        nil
    end
  end

  defp count_changed_lines(old, new) do
    old_lines = String.split(old, "\n")
    new_lines = String.split(new, "\n")
    max_len = max(length(old_lines), length(new_lines))

    Enum.zip(
      old_lines ++ List.duplicate(nil, max_len - length(old_lines)),
      new_lines ++ List.duplicate(nil, max_len - length(new_lines))
    )
    |> Enum.count(fn {a, b} -> a != b end)
  end

  defp run_generators(root) do
    IO.puts("  Running generators (mix rustq.gen, mix hob.tailwind.palette)...")
    env = [{"ELIXIR_ERL_OPTIONS", "+S 4"}, {"HOB_SKIP_NATIVE", "1"}, {"MIX_ENV", "test"}]

    for args <- [["rustq.gen"], ["hob.tailwind.palette"]] do
      case System.cmd("mix", args, cd: root, env: env, into: IO.stream(), stderr_to_stdout: true) do
        {_out, 0} -> :ok
        {_out, status} -> raise "mix #{Enum.join(args, " ")} failed with status #{status}"
      end
    end
  end

  ## Audit mode

  defp run_audit(root, rules) do
    files = list_files(root)

    path_hits =
      files
      |> Enum.filter(&Regex.match?(~r/gpui/i, &1))
      |> Enum.map(fn rel ->
        case classify_path(rel) do
          {:keep, rule_id} -> {:keep, rule_id, rel}
          :unexplained -> {:unexplained, rel}
        end
      end)

    content_hits =
      Enum.flat_map(files, fn rel ->
        if binary_path?(rel, rules) do
          []
        else
          content = File.read!(Path.join(root, rel))

          if String.contains?(content, <<0>>) do
            []
          else
            audit_file_content(rel, content, rules)
          end
        end
      end)

    all_path_unexplained = Enum.filter(path_hits, &match?({:unexplained, _}, &1))
    all_content_unexplained = Enum.filter(content_hits, &match?({:unexplained, _, _, _}, &1))

    IO.puts("Audit summary for #{root}:")
    IO.puts("  Paths containing gpui: #{length(path_hits)} (#{length(all_path_unexplained)} unexplained)")

    path_hits
    |> Enum.filter(&match?({:keep, _, _}, &1))
    |> Enum.frequencies_by(&elem(&1, 1))
    |> Enum.sort()
    |> Enum.each(fn {rule, count} -> IO.puts("    path [#{rule}]: #{count}") end)

    IO.puts("  Lines containing gpui: #{length(content_hits)} (#{length(all_content_unexplained)} unexplained)")

    content_hits
    |> Enum.filter(&match?({:keep, _, _, _}, &1))
    |> Enum.frequencies_by(&elem(&1, 1))
    |> Enum.sort()
    |> Enum.each(fn {rule, count} -> IO.puts("    line [#{rule}]: #{count}") end)

    if all_path_unexplained != [] do
      IO.puts("\nUNEXPLAINED PATHS:")
      Enum.each(all_path_unexplained, fn {:unexplained, rel} -> IO.puts("  #{rel}") end)
    end

    if all_content_unexplained != [] do
      IO.puts("\nUNEXPLAINED LINES (#{length(all_content_unexplained)}):")

      all_content_unexplained
      |> Enum.each(fn {:unexplained, rel, line_no, line} ->
        IO.puts("  #{rel}:#{line_no}: #{String.trim(line)}")
      end)
    end

    if all_path_unexplained == [] and all_content_unexplained == [] do
      IO.puts("\nAudit clean: every remaining gpui match is explained by a keep rule.")
    else
      System.halt(1)
    end
  end

  defp classify_path(rel) do
    cond do
      String.contains?(rel, "/native/compat/") -> {:keep, :compat_vendored}
      String.starts_with?(rel, "decisions/") -> {:keep, :decision_history}
      rel == "dev/rename_to_hob.exs" or String.starts_with?(rel, "dev/rename_to_hob/") -> {:keep, :script_self}
      true -> :unexplained
    end
  end

  defp audit_file_content(rel, content, rules) do
    released_start =
      if changelog?(rel) do
        case Regex.run(~r/^## \d+\.\d+\.\d+/m, content, return: :index) do
          [{idx, _}] -> content |> binary_part(0, idx) |> String.split("\n") |> length()
          nil -> nil
        end
      else
        nil
      end

    content
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {line, line_no} ->
      if Regex.match?(~r/gpui/i, line) do
        cond do
          changelog?(rel) and released_start != nil and line_no >= released_start ->
            [{:keep, :changelog_released, rel, line_no}]

          changelog?(rel) ->
            case match_keep_rule(rules.audit_keep_rules, rel, line, "gpui", skip_changelog: true) do
              {:ok, rule_id} -> [{:keep, rule_id, rel, line_no}]
              :none -> [{:unexplained, rel, line_no, line}]
            end

          true ->
            case match_keep_rule(rules.audit_keep_rules, rel, line, "gpui", skip_changelog: false) do
              {:ok, rule_id} -> [{:keep, rule_id, rel, line_no}]
              :none -> [{:unexplained, rel, line_no, line}]
            end
        end
      else
        []
      end
    end)
  end

  defp match_keep_rule(keep_rules, rel, line, match, opts) do
    skip_changelog? = opts[:skip_changelog]

    Enum.find_value(keep_rules, :none, fn {rule_id, _desc, matcher} ->
      if rule_id == :changelog_released and skip_changelog? do
        nil
      else
        if matcher.(rel, line, match), do: {:ok, rule_id}, else: nil
      end
    end)
  end

  ## Shared helpers

  defp skip_path?(rel, rules) do
    Enum.any?(rules.skip_paths, fn p -> rel == p or String.starts_with?(rel, p <> "/") end)
  end

  defp binary_path?(rel, rules) do
    Path.extname(rel) in rules.binary_extensions
  end

  defp generated?(rel, rules) do
    Enum.any?(rules.generated_patterns, &Regex.match?(&1, rel))
  end
end

RenameToHob.main(System.argv())
