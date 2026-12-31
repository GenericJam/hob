defmodule Hob.Maintainer.NoticesTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Maintainer.Notices
  alias Hob.Maintainer.Notices.License

  @mit "Copyright (c) Ann\n\nPermission is hereby granted, free of charge, to any person obtaining\n" <>
         "a copy of this software and associated documentation files"
  @apache "Apache License\n   Version 2.0, January 2004"
  @bsd2 "Copyright (c) Ben\nRedistribution and use in source and binary forms, with or without"
  @bsd @bsd2 <>
         " modification\nmay be used to endorse or promote products derived from this software " <>
         "without specific prior written permission"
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

    test "isn't settled by the text of a similar one" do
      zlib =
        "The origin of this software must not be misrepresented\nfreely, subject to the " <>
          "following restrictions\nas being the original software.\n3. This notice"

      isc =
        "for any purpose with or without fee is hereby granted, provided that the above " <>
          "copyright notice and this permission notice appear in all copies."

      for {declared, text} <- [
            {"BSD-3-Clause", @bsd2},
            {"BSD-2-Clause", @bsd},
            {"MIT", @unicode},
            {"Unicode-3.0", @mit},
            {"bzip2-1.0.6", zlib},
            {"0BSD", isc}
          ] do
        assert License.choose(declared, [text], "") == {:error, "no text for #{declared}"}
      end

      for {declared, text} <- [
            {"BSD-3-Clause", @bsd},
            {"BSD-2-Clause", @bsd2},
            {"Zlib", zlib},
            {"ISC", isc}
          ] do
        assert License.choose(declared, [text], "") == {:ok, [declared], [text]}
      end
    end

    test "is found in a long expression without trying every combination" do
      expression = Enum.map_join(1..2000, " AND ", fn _n -> "(MIT OR Apache-2.0)" end)
      assert {:ok, ["MIT"], [@mit]} = License.choose(expression, [@apache, @mit], "")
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

    property "is among those named and has its text there, or there is an error" do
      words = member_of(["MIT", "BSD-3-Clause", "(", ")", "/", "OR", "AND", "WITH", "x"])
      expression = one_of([string(:printable), map(list_of(words), &Enum.join(&1, " "))])

      check all(text <- expression) do
        case License.choose(text, [@mit], "") do
          {:ok, used_under, texts} -> assert {used_under, texts} == {["MIT"], [@mit]}
          {:error, reason} -> assert is_binary(reason)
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

      assert {:ok, %{used_under: ["MIT"], texts: [@mit]}} =
               resolve("MIT OR AGPL-3.0-only", ["GNU AFFERO GENERAL PUBLIC LICENSE", @mit])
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
      // Copyright (c) Eve
      // MIT
      /// Copyright of the document
      """)

      decision = %{for: ["crate 1.0.0"], license: "Apache-2.0", texts: ["*.rs"], why: ""}

      assert {:ok, %{license: "Apache-2.0", texts: [@apache, dee, eve]}} =
               resolve(nil, [], dir: dir, decisions: [decision])

      assert License.squeeze(dee) == "Copyright (c) Dee All rights reserved."
      assert License.squeeze(eve) == "Copyright (c) Eve MIT"

      assert_raise Mix.Error, ~r/no copyright in \*\.txt/, fn ->
        resolve(nil, [], dir: dir, decisions: [%{decision | texts: ["*.txt"]}])
      end

      assert {:error, _none} =
               resolve(nil, [], dir: dir, decisions: [%{decision | for: ["crate 1.0.1"]}])
    end

    @tag :tmp_dir
    test "has the texts of its folder and those below, without its tests'", %{tmp_dir: dir} do
      for name <- [
            "LICENSE-MIT",
            "vendor/COPYING",
            "tests/LICENSE",
            "src/copying.rs",
            "copyright.svg"
          ] do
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
              lines <- list_of(string(:printable, length: 1..40), length: 1..20),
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

    @tag :tmp_dir
    test "sees a change of any file it was made from, but not of hob's own version", %{
      tmp_dir: root
    } do
      compat = "apps/hob_native/native/compat"
      crates = &~s([[package]]\nname = "hob_nif"\nversion = "#{&1}"\n\n#{&2}")

      write = fn name, contents ->
        path = Path.join(root, name)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, contents)
        Notices.inputs(root)
      end

      plugin = &~s([[package]]\nname = "hob_plugin"\nversion = "#{&1}"\n)
      before = write.("Cargo.lock", crates.("0.1.0-dev", plugin.("1.0.0")))
      assert write.("Cargo.lock", crates.("0.1.0", plugin.("1.0.0"))) == before
      others = write.("Cargo.lock", crates.("0.1.0", plugin.("1.0.1")))

      changes =
        for name <- [
              "rust-toolchain.toml",
              "apps/hob/native/Cargo.toml",
              "#{compat}/gpui/Cargo.toml",
              "#{compat}/gpui/NOTICE",
              "#{compat}/gpui_platform_linux/src/linux/x11/clipboard.rs"
            ],
            do: write.(name, "new")

      assert length(Enum.uniq([before, others | changes])) == 7
      assert write.("#{compat}/gpui/src/app.rs", "new") == List.last(changes)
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
