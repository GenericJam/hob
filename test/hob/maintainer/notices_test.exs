defmodule Hob.Maintainer.NoticesTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Maintainer.Notices
  alias Hob.Maintainer.Notices.License

  @mit "Copyright (c) Ann\n\nPermission is hereby granted, free of charge, to any person obtaining\n" <>
         "a copy of this software and associated documentation files"
  @apache "Apache License\n   Version 2.0, January 2004"
  @bsd "Copyright (c) Ben\nRedistribution and use in source and binary forms, with or without"
  @unicode "UNICODE LICENSE V3\nPermission is hereby granted, free of charge, to any person " <>
             "obtaining a copy of data files"
  @lgpl "GNU LESSER GENERAL PUBLIC LICENSE\nVersion 2.1, February 1999"

  describe "the licence a package is used under" do
    test "is the preferred one of those whose text is there" do
      all = [@mit, @apache, @bsd, @unicode]

      for {expression, texts, used_under} <- [
            {"MIT", all, ["MIT"]},
            {"Apache-2.0 OR MIT", all, ["MIT"]},
            {"Apache-2.0/MIT", all, ["MIT"]},
            {"MIT OR Apache-2.0", [@apache], ["Apache-2.0"]},
            {"Apache-2.0 OR GPL-2.0-only", all, ["Apache-2.0"]},
            {"MIT OR (Apache-2.0 AND GPL-3.0-only)", all, ["MIT"]},
            {"(Apache-2.0 OR MIT) AND BSD-3-Clause", all, ["MIT", "BSD-3-Clause"]},
            {"(MIT OR Apache-2.0) AND Unicode-3.0", [@apache, @unicode],
             ["Apache-2.0", "Unicode-3.0"]}
          ] do
        assert {:ok, ^used_under, _texts} = License.choose(expression, texts, "")
      end
    end

    test "is an error for a licence hob doesn't accept, or none" do
      for expression <- [
            "GPL-3.0-only",
            "AGPL-3.0-or-later",
            "LGPL-2.1-or-later",
            "MIT AND GPL-2.0-only",
            "Proprietary",
            "MIT WITH Some-exception",
            nil
          ] do
        assert {:error, _reason} = License.choose(expression, [@mit, @lgpl], @apache)
      end
    end

    property "doesn't depend on the order the licences are offered in" do
      texts = [@mit, @apache, @bsd, @unicode]
      ids = ["MIT", "Apache-2.0", "BSD-3-Clause", "Unicode-3.0", "GPL-3.0-only"]

      check all(
              offered <- map({shuffle(ids), integer(2..5)}, fn {ids, n} -> Enum.take(ids, n) end),
              other_order <- shuffle(offered)
            ) do
        assert License.choose(Enum.join(offered, " OR "), texts, "") ==
                 License.choose(Enum.join(other_order, " OR "), texts, "")
      end
    end

    property "reading an expression gives alternatives or an error, whatever the text" do
      words = member_of(["MIT", "(", ")", "/", "OR", "AND", "WITH", "x"])
      expression = one_of([string(:printable), map(list_of(words), &Enum.join(&1, " "))])

      check all(text <- expression) do
        case License.parse(text) do
          {:ok, alternatives} -> assert [[_id | _ids] | _more] = alternatives
          {:error, reason} -> assert reason =~ "not a licence expression"
        end
      end
    end
  end

  describe "a package" do
    test "without a text is an error, unless Apache-2.0 is offered" do
      assert resolve("MIT", []) == {:error, "crate 1.0.0: no text for MIT"}
      # Unicode's licence starts with MIT's words.
      assert {:error, "crate 1.0.0: no text for MIT"} = resolve("MIT", [@unicode])

      assert {:ok, %{used_under: ["Apache-2.0"], texts: [@apache]}} =
               resolve("MIT/Apache-2.0", [])
    end

    test "keeps its notices, but not the texts of licences that weren't chosen" do
      assert {:ok, %{used_under: ["MIT"], texts: [@mit, "Thanks to Cem", @bsd]}} =
               resolve("MIT OR Apache-2.0", [@apache, @mit, "Thanks to Cem", @bsd])

      assert {:ok, %{texts: [@apache]}} =
               resolve("Apache-2.0 OR LGPL-2.1-or-later", [@lgpl, @apache])
    end

    test "with the text of a GNU licence it doesn't mention is an error until it is decided" do
      assert {:error, reason} = resolve("MIT", [@mit, @lgpl])
      assert reason =~ "GNU"
    end

    @tag :tmp_dir
    test "gets what was decided by hand for that version", %{tmp_dir: dir} do
      File.write!(Path.join(dir, "lib.rs"), """
      /* Copyright (c) Dee
       * All rights reserved. */
      fn main() {} /* not a notice */
      """)

      decision = %{for: ["crate 1.0.0"], license: "Apache-2.0", texts: ["*.rs"], why: ""}

      assert {:ok, %{license: "Apache-2.0", texts: [@apache, comment]}} =
               resolve(nil, [], dir: dir, decisions: [decision])

      assert License.squeeze(comment) == "Copyright (c) Dee All rights reserved."

      assert_raise Mix.Error, ~r/no copyright in \*\.txt/, fn ->
        resolve(nil, [], dir: dir, decisions: [%{decision | texts: ["*.txt"]}])
      end

      assert {:error, _none} =
               resolve(nil, [], dir: dir, decisions: [%{decision | for: ["crate 1.0.1"]}])
    end

    @tag :tmp_dir
    test "has the texts of its folder and those below, without its tests'", %{tmp_dir: dir} do
      for name <- ["LICENSE-MIT", "vendor/COPYING", "tests/LICENSE", "src/copying.rs", "README"] do
        path = Path.join(dir, name)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, name)
      end

      assert dir |> Notices.texts_in() |> Enum.sort() == ["LICENSE-MIT", "vendor/COPYING"]
    end
  end

  describe "the check" do
    property "notices any line that is gone, and a change of what the file was made from" do
      check all(
              lines <- list_of(string(:printable, min_length: 1), min_length: 1),
              gone <- integer(0..(length(lines) - 1)),
              inputs = digest("inputs")
            ) do
        contents = lines |> Enum.map_join(&"#{&1}\n") |> Notices.seal(inputs)
        assert Notices.problem(contents, inputs) == nil
        assert Notices.problem(contents, digest("others")) =~ "out of date"

        all_lines = String.split(contents, "\n")
        without = all_lines |> List.delete_at(gone) |> Enum.join("\n")
        assert Notices.problem(without, inputs)
      end
    end

    test "every text the file refers to is in it" do
      contents = File.read!(Notices.path())
      referred = for [_all, id] <- Regex.scan(~r/\]\(#(t\w+)\)/, contents), uniq: true, do: id
      there = for [_all, id] <- Regex.scan(~r/^### (t\w+)$/m, contents), do: id

      assert Enum.sort(referred) == Enum.sort(there)
      assert length(there) > 100
    end
  end

  defp resolve(license, texts, options \\ []) do
    package = %{
      name: "crate",
      version: "1.0.0",
      license: license,
      source: "https://example.com",
      dir: options[:dir],
      texts: texts
    }

    Notices.resolve(package, Keyword.get(options, :decisions, []), @apache)
  end

  defp digest(text), do: :sha256 |> :crypto.hash(text) |> Base.encode16(case: :lower)
end
