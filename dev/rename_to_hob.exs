# Renames the GPUI fork's code to hob. Rerunnable: it works from the files it finds, so it can
# run again after other branches land, and a second run changes nothing.
#
#     elixir dev/rename_to_hob.exs                 # dry run: what would change
#     elixir dev/rename_to_hob.exs --apply         # rename, then regenerate and format
#     elixir dev/rename_to_hob.exs --apply --no-generators   # rename the text and files only
#     elixir dev/rename_to_hob.exs --audit         # every "gpui" left, with the rule that keeps it
#     ... --root DIR                               # work on another checkout
#
# Every "gpui", in any case, is claimed by a rule in rename_to_hob/rules.exs that says whether it
# means this library (renamed) or the Rust toolkit or the past (kept). One that no rule claims is
# listed, and `--apply` then changes nothing. Where only the sentence tells, the decision is in
# rename_to_hob/reviewed.exs. The one default is Rust source: a bare "GPUI" there is taken for the
# toolkit, so read new comments that mean this library. Sentences the rename makes untrue are
# rewritten in rename_to_hob/edits.exs.
#
# A name inside a binary file (a font's family, for example) is found too, unless the file is
# compressed. The file isn't changed; a rule has to say that its name stays.
#
# Tests: elixir dev/rename_to_hob/test.exs

defmodule RenameToHob do
  @moduledoc false

  @rules_dir Path.join(__DIR__, "rename_to_hob")
  @word ~r/gpui/i
  # As plain text or in either byte order of UTF-16.
  @word_in_binary ~r/g\x00?p\x00?u\x00?i/i

  def main(args) do
    {opts, rest, invalid} =
      OptionParser.parse(args,
        strict: [
          dry_run: :boolean,
          apply: :boolean,
          audit: :boolean,
          root: :string,
          generators: :boolean
        ]
      )

    modes = for mode <- [:dry_run, :apply, :audit], opts[mode], do: mode

    if rest != [] or invalid != [] or match?([_, _ | _], modes) do
      IO.puts(:stderr, "usage: rename_to_hob.exs [--dry-run | --apply | --audit] [--root DIR]")
      System.halt(2)
    end

    root = Path.expand(opts[:root] || File.cwd!())
    rules = load_rules()

    case modes do
      [:audit] -> audit(root, rules)
      [:apply] -> apply_rename(root, rules, Keyword.get(opts, :generators, true))
      _dry_run -> root |> plan(rules) |> report("Would change")
    end
    |> System.halt()
  end

  def load_rules do
    {rules, _binding} = Code.eval_file(Path.join(@rules_dir, "rules.exs"))
    {reviewed, _binding} = Code.eval_file(Path.join(@rules_dir, "reviewed.exs"))
    {edits, _binding} = Code.eval_file(Path.join(@rules_dir, "edits.exs"))
    Map.merge(rules, %{reviewed: Enum.map(reviewed, &compile_reviewed/1), edits: edits})
  end

  ## Modes: each returns the exit status

  defp apply_rename(root, rules, generators?) do
    plan = plan(root, rules)

    if blocked?(plan) do
      report(plan, "Would change")
      IO.puts("\nNothing was changed.")
      1
    else
      write(root, plan)
      report(plan, "Changed")
      if generators?, do: run_generators(root, rules)
      0
    end
  end

  defp report(plan, verb) do
    renamed = Enum.count(plan.edits, fn {path, target, _text} -> path != target end)

    IO.puts(
      "#{verb}: #{length(plan.edits)} files edited, #{renamed + length(plan.moves)} renamed, " <>
        "#{length(plan.deletes)} deleted"
    )

    for path <- plan.deletes, do: IO.puts("  delete #{path}")
    for {path, target, _} <- plan.edits, path != target, do: IO.puts("  #{path} -> #{target}")
    for {path, target} <- plan.moves, do: IO.puts("  #{path} -> #{target}")
    for {path, path, _text} <- plan.edits, do: IO.puts("  edit #{path}")
    print_problems(plan)
    if blocked?(plan), do: 1, else: 0
  end

  defp audit(root, rules) do
    plan = plan(root, rules)
    kept = Enum.sort(plan.kept)

    for {rule, path, line, text} <- kept, do: IO.puts("#{rule}\t#{path}:#{line}\t#{text}")

    IO.puts("\nKept, by rule:")

    for {rule, count} <- kept |> Enum.frequencies_by(&elem(&1, 0)) |> Enum.sort(),
        do: IO.puts("  #{String.pad_leading("#{count}", 6)}  #{rule}")

    print_problems(plan)

    # A rename the tool would still make is a "gpui" that shouldn't be there any more.
    pending = length(plan.edits) + length(plan.moves) + length(plan.deletes)
    if pending > 0, do: IO.puts("\n#{pending} files still to rename (see --dry-run)")

    if blocked?(plan) or pending > 0, do: 1, else: 0
  end

  defp blocked?(plan),
    do: plan.unexplained != [] or plan.stale_edits != [] or plan.collisions != []

  defp print_problems(plan) do
    if plan.unexplained != [] do
      IO.puts("\nUnexplained (#{length(plan.unexplained)}); decide in rules.exs or reviewed.exs:")
      for {path, line, text} <- plan.unexplained, do: IO.puts("  #{path}:#{line}\t#{text}")
    end

    if plan.stale_edits != [] do
      IO.puts("\nWritten edits whose text is gone; update or drop them in edits.exs:")
      for {path, from} <- plan.stale_edits, do: IO.puts("  #{path}\t#{inspect(from)}")
    end

    if plan.collisions != [] do
      IO.puts("\nBoth the old and the new name exist:")
      for {path, target} <- plan.collisions, do: IO.puts("  #{path} -> #{target}")
    end
  end

  ## Planning

  def plan(root, rules) do
    files = list_files(root)
    existing = MapSet.new(files)
    empty = %{edits: [], moves: [], deletes: [], kept: [], unexplained: [], collisions: []}
    plan = Enum.reduce(files, empty, &plan_file(&1, &2, root, existing, rules))

    stale =
      for {target, edits} <- rules.edits,
          text = planned_text(plan, root, target),
          {from, to} <- edits,
          not String.contains?(text || "", to),
          do: {target, from}

    plan
    |> Map.update!(:edits, &Enum.reverse/1)
    |> Map.update!(:unexplained, &Enum.reverse/1)
    |> Map.put(:stale_edits, stale)
  end

  defp plan_file(path, plan, root, existing, rules) do
    target = target_path(path, rules)
    content = File.read!(Path.join(root, path))

    cond do
      fork_release_file?(path, content, rules) ->
        Map.update!(plan, :deletes, &[path | &1])

      path != target and MapSet.member?(existing, target) ->
        Map.update!(plan, :collisions, &[{path, target} | &1])

      String.contains?(content, <<0>>) ->
        plan
        |> keep_path(target, rules)
        |> keep_binary(target, content, rules)
        |> add_move(path, target)

      true ->
        result = rename_text(target, content, rules)

        plan =
          plan
          |> keep_path(target, rules)
          |> Map.update!(:kept, &(Enum.map(result.kept, fn hit -> locate(hit, target) end) ++ &1))
          |> Map.update!(
            :unexplained,
            &(Enum.map(result.unexplained, fn {line, text} -> {path, line, text} end) ++ &1)
          )

        if result.text == content,
          do: add_move(plan, path, target),
          else: Map.update!(plan, :edits, &[{path, target, result.text} | &1])
    end
  end

  defp locate({rule, line, text}, target), do: {rule, target, line, text}

  defp add_move(plan, path, path), do: plan
  defp add_move(plan, path, target), do: Map.update!(plan, :moves, &[{path, target} | &1])

  # A "gpui" left in a file name is explained like one in a file.
  defp keep_path(plan, target, rules) do
    case target =~ @word && kept_path_rule(target, rules) do
      false -> plan
      nil -> Map.update!(plan, :unexplained, &[{target, 0, "(file name)"} | &1])
      rule -> Map.update!(plan, :kept, &[{rule, target, 0, "(file name)"} | &1])
    end
  end

  defp keep_binary(plan, target, content, rules) do
    rule = Enum.find_value(rules.kept_binaries, fn {rule, regex} -> target =~ regex && rule end)
    text = "(inside a binary file)"

    cond do
      not (content =~ @word_in_binary) -> plan
      rule -> Map.update!(plan, :kept, &[{rule, target, 0, text} | &1])
      true -> Map.update!(plan, :unexplained, &[{target, 0, text} | &1])
    end
  end

  defp kept_path_rule(path, rules),
    do: Enum.find_value(rules.kept_paths, fn {rule, regex} -> path =~ regex && rule end)

  defp planned_text(plan, root, target) do
    case List.keyfind(plan.edits, target, 1) do
      {_path, _target, text} ->
        text

      nil ->
        case File.read(Path.join(root, target)) do
          {:ok, text} -> text
          {:error, _reason} -> nil
        end
    end
  end

  # New files count too, committed or not; ignored ones don't.
  defp list_files(root) do
    {out, 0} =
      System.cmd("git", ~w(ls-files -z --cached --others --exclude-standard), cd: root)

    out
    |> String.split(<<0>>, trim: true)
    |> Enum.uniq()
    |> Enum.filter(&File.regular?(Path.join(root, &1)))
    |> Enum.sort()
  end

  # The checksums of the fork's releases and the digest of the sources they were built from say
  # nothing about hob's files. Once hob has a release of its own, its files stay.
  defp fork_release_file?(path, content, rules),
    do:
      Enum.any?(rules.fork_release_files, fn {name, text} ->
        fork_file?(path, content, name, text)
      end)

  defp fork_file?(path, content, name, text),
    do: Path.basename(path) == name and String.contains?(content, text)

  ## File names

  def target_path(path, rules) do
    if kept_path_rule(path, rules) in [nil, :compat_folder] do
      {ours, vendored} = split_vendored(path)

      rules.toolkit_file_names
      |> Regex.split(ours, include_captures: true)
      |> Enum.map_join(&rename_file_name(&1, rules))
      |> Kernel.<>(vendored)
    else
      path
    end
  end

  defp rename_file_name(name, rules) do
    if name =~ rules.toolkit_file_names,
      do: name,
      else: String.replace(name, @word, &rename_word(&1, "", ""))
  end

  defp split_vendored(path) do
    case String.split(path, "/native/compat/", parts: 2) do
      [ours, vendored] -> {ours, "/native/compat/" <> vendored}
      [ours] -> {ours, ""}
    end
  end

  ## Text

  @doc """
  Renames `text`, the file that is at `path` after the rename. Returns the new text, the "gpui"s
  it keeps as `{rule, line, text}` and those no rule claims as `{line, text}`.
  """
  def rename_text(path, text, rules) do
    {live, untouched, whose} = split_untouched(path, text, rules)

    live =
      live
      |> write_edits(Map.get(rules.edits, path, []))
      |> replace_all(for {scope, from, to} <- rules.rewrites, path =~ scope, do: {from, to})

    hits = classify(path, live, rules)
    renamed = rename_hits(live, hits)

    renamed =
      cond do
        Path.extname(path) in [".ex", ".exs"] -> sort_aliases(live, renamed)
        Path.basename(path) == "Cargo.lock" -> sort_lockfile(renamed)
        true -> renamed
      end

    # The changes above can move lines, so lines are counted in the text that is written.
    result = renamed <> untouched

    %{
      text: result,
      kept: kept_hits(path, renamed, {untouched, whose}, rules),
      unexplained:
        for({offset, _length, nil} <- hits, do: {line_at(live, offset), line_text(live, offset)})
    }
  end

  defp kept_hits(path, renamed, {untouched, whose}, rules) do
    live =
      for {offset, _length, {:keep, rule}} <- classify(path, renamed, rules),
          do: {rule, line_at(renamed, offset), line_text(renamed, offset)}

    before = renamed |> String.split("\n") |> length()

    rest =
      for [{offset, _length}] <- Regex.scan(@word, untouched, return: :index),
          do: {whose, before + line_at(untouched, offset) - 1, line_text(untouched, offset)}

    live ++ rest
  end

  # `{text to rename, text to leave alone, the rule that says so}`. A changelog is history from
  # its first released version on.
  defp split_untouched(path, text, rules) do
    whole = Enum.find_value(rules.untouched_files, fn {rule, regex} -> path =~ regex && rule end)

    released =
      if path =~ rules.our_changelogs, do: Regex.run(~r/^## \d/m, text, return: :index)

    case {whole, released} do
      {nil, nil} -> {text, "", nil}
      {nil, [{offset, _length}]} -> split_at(text, offset, :history)
      {rule, _released} -> {"", text, rule}
    end
  end

  defp split_at(text, offset, rule) do
    <<live::binary-size(^offset), untouched::binary>> = text
    {live, untouched, rule}
  end

  # An edit that adds to its text still finds it there on the next run.
  defp write_edits(text, edits) do
    done? = fn {from, to} -> String.contains?(to, from) and String.contains?(text, to) end
    replace_all(text, Enum.reject(edits, done?))
  end

  defp replace_all(text, replacements) do
    Enum.reduce(replacements, text, fn {from, to}, text -> String.replace(text, from, to) end)
  end

  # Each hit goes to the first rule with a match around it, then to the reviewed list.
  defp classify(path, text, rules) do
    hits = for [{offset, length}] <- Regex.scan(@word, text, return: :index), do: {offset, length}

    {claimed, open} =
      for {name, scope, regex, action} <- rules.rules, path =~ scope, reduce: {[], hits} do
        {claimed, open} ->
          decision = if action == :keep, do: {:keep, name}, else: :rename
          {inside, outside} = split_inside(open, spans(regex, text, open), [], [])
          {Enum.map(inside, &with_decision(&1, decision)) ++ claimed, outside}
      end

    reviewed = Enum.map(open, &with_decision(&1, reviewed(path, text, &1, rules)))
    Enum.sort(claimed ++ reviewed)
  end

  defp spans(_regex, _text, []), do: []

  defp spans(regex, text, _open),
    do: regex |> Regex.scan(text, return: :index, capture: :first) |> List.flatten()

  defp with_decision({offset, length}, decision), do: {offset, length, decision}

  # Hits and spans both come in the order of the text.
  defp split_inside([], _spans, inside, outside),
    do: {Enum.reverse(inside), Enum.reverse(outside)}

  defp split_inside(hits, [], inside, outside),
    do: {Enum.reverse(inside), Enum.reverse(outside, hits)}

  defp split_inside(
         [{offset, length} = hit | hits],
         [{start, size} | rest] = spans,
         inside,
         outside
       ) do
    cond do
      start + size < offset + length -> split_inside([hit | hits], rest, inside, outside)
      start > offset -> split_inside(hits, spans, inside, [hit | outside])
      true -> split_inside(hits, spans, [hit | inside], outside)
    end
  end

  defp rename_hits(text, hits) do
    {parts, last} =
      Enum.reduce(hits, {[], 0}, fn
        {offset, length, :rename}, {parts, from} ->
          word = binary_part(text, offset, length)
          before = binary_part(text, from, offset - from)
          near = max(offset - 6, 0)
          preceding = binary_part(text, near, offset - near)

          following =
            binary_part(text, offset + length, min(2, byte_size(text) - offset - length))

          {[rename_word(word, preceding, following), before | parts], offset + length}

        _kept, acc ->
          acc
      end)

    rest = binary_part(text, last, byte_size(text) - last)
    IO.iodata_to_binary(Enum.reverse(parts, [rest]))
  end

  # GPUI is HOB in environment variables and the sigil, Hob everywhere else.
  defp rename_word("GPUI", preceding, following) do
    if following =~ ~r/^_[A-Z]/ or String.ends_with?(preceding, ["~", "sigil_"]),
      do: "HOB",
      else: "Hob"
  end

  defp rename_word("Gpui", _preceding, _following), do: "Hob"
  defp rename_word("gpui", _preceding, _following), do: "hob"

  ## The reviewed list: `{path, "text with {GPUI} marked", :hob | :keep}`

  @doc false
  def compile_reviewed({path, marked, decision}) when decision in [:hob, :keep] do
    [before, following] = String.split(marked, ~r/\{gpui\}/i, parts: 2)
    # With less around it, the entry would decide about other sentences too.
    if String.length(before <> following) < 6, do: raise("too short in reviewed.exs: #{marked}")
    {path, normalize(before), normalize(following), decision}
  end

  defp reviewed(path, text, {offset, length}, rules) do
    from = max(offset - 200, 0)
    before = normalize(binary_part(text, from, offset - from))
    rest = offset + length
    following = normalize(binary_part(text, rest, min(200, byte_size(text) - rest)))

    entry =
      Enum.find(rules.reviewed, fn {entry_path, entry_before, entry_following, _decision} ->
        entry_path == path and String.ends_with?(before, entry_before) and
          String.starts_with?(following, entry_following)
      end)

    case entry do
      {_path, _before, _following, :keep} -> {:keep, :reviewed}
      {_path, _before, _following, :hob} -> :rename
      nil -> nil
    end
  end

  # The same before and after the rename, and however the lines are wrapped.
  defp normalize(text) do
    text
    |> String.replace_invalid("?")
    |> String.downcase()
    |> String.replace("gpui", "hob")
    |> String.replace(~r/\s+/, " ")
  end

  ## Aliases

  # Credo wants aliases in alphabetical order. Only a block that was in order and isn't any
  # more because of the rename is sorted.
  defp sort_aliases(before, renamed) do
    before = String.split(before, "\n")
    renamed = String.split(renamed, "\n")

    Enum.zip(before, renamed)
    |> Enum.chunk_by(fn {line, _renamed} -> alias_indent(line) end)
    |> Enum.flat_map(fn [{line, _renamed} | _rest] = chunk ->
      {old, new} = Enum.unzip(chunk)
      sorted = Enum.sort_by(new, &alias_key/1)
      if alias_indent(line) && Enum.sort_by(old, &alias_key/1) == old, do: sorted, else: new
    end)
    |> Enum.join("\n")
  end

  defp alias_indent(line) do
    case Regex.run(~r/^(\s*)alias [A-Z][^\s,]*(\{[^}]*\})?(, as: \w+)?$/, line) do
      [_line, indent | _rest] -> indent
      nil -> nil
    end
  end

  defp alias_key(line), do: line |> String.trim() |> String.downcase()

  ## Cargo.lock

  # Cargo must find the lockfile as it would write it. It takes a renamed crate that isn't in it
  # for a new one and resolves its dependencies again, and Zed's are pinned nowhere else.
  defp sort_lockfile(text) do
    [header | packages] = String.split(text, "[[package]]\n")

    packages =
      packages
      |> Enum.map(&(&1 |> String.trim_trailing() |> sort_dependencies()))
      |> Enum.sort_by(&crate_name/1)

    Enum.map_join(packages, "\n", &"[[package]]\n#{&1}\n") |> then(&(header <> &1))
  end

  # By name only: versions of one crate are already in Cargo's order.
  defp crate_name(package) do
    [_line, name] = Regex.run(~r/^name = "(.*)"$/m, package)
    name
  end

  defp sort_dependencies(package) do
    Regex.replace(~r/(?<=^dependencies = \[\n)(?: .*\n)+/m, package, fn lines ->
      lines |> String.split("\n", trim: true) |> Enum.sort() |> Enum.map_join(&(&1 <> "\n"))
    end)
  end

  ## Files

  defp move(root, path, target) do
    destination = Path.join(root, target)
    File.mkdir_p!(Path.dirname(destination))
    File.rename!(Path.join(root, path), destination)
  end

  defp write(root, plan) do
    Enum.each(plan.deletes, &File.rm!(Path.join(root, &1)))
    for {path, _target, text} <- plan.edits, do: File.write!(Path.join(root, path), text)

    moves =
      plan.moves ++ for {path, target, _text} <- plan.edits, path != target, do: {path, target}

    Enum.each(moves, fn {path, target} -> move(root, path, target) end)
    remove_empty_directories(root, moves)
  end

  # Ignored files (build results) can keep an old folder there, which Mix warns about.
  defp remove_empty_directories(root, moves) do
    old =
      moves
      |> Enum.flat_map(fn {path, _target} -> parents(Path.dirname(path)) end)
      |> Enum.uniq()
      |> Enum.sort_by(&byte_size/1, :desc)

    Enum.each(old, &File.rmdir(Path.join(root, &1)))

    for "apps/" <> app = path <- old,
        app =~ ~r/^gpui\w*$/,
        File.dir?(Path.join(root, path)),
        do: IO.puts("#{path} still holds ignored files; delete it")
  end

  defp parents("."), do: []
  defp parents(directory), do: [directory | parents(Path.dirname(directory))]

  @doc """
  Runs `rules.generators` in `root`. They need no native library, so they skip it, in a build
  folder of their own that goes away: left in `_build/test`, a build without the library would
  be taken for a finished one.
  """
  def run_generators(root, rules) do
    build = Path.join(root, "_build/rename-to-hob")
    env = [{"HOB_SKIP_NATIVE", "1"}, {"MIX_ENV", "test"}, {"MIX_BUILD_PATH", build}]

    try do
      Enum.each(rules.generators, &run_generator(&1, root, env))
    after
      File.rm_rf!(build)
    end
  end

  defp run_generator([command | args], root, env) do
    line = Enum.join([command | args], " ")
    IO.puts("\n$ #{line}")

    {_output, status} =
      System.cmd(command, args, cd: root, env: env, into: IO.stream(), stderr_to_stdout: true)

    if status != 0, do: raise("#{line} failed")
  end

  defp line_at(text, offset) do
    text |> binary_part(0, offset) |> :binary.matches("\n") |> length() |> Kernel.+(1)
  end

  defp line_text(text, offset),
    do: text |> String.split("\n") |> Enum.at(line_at(text, offset) - 1) |> String.trim()
end

if System.get_env("RENAME_TO_HOB_TEST") != "1", do: RenameToHob.main(System.argv())
