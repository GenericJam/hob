defmodule Hob.Maintainer.NoticesTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Maintainer.Notices
  alias Hob.Maintainer.Notices.{Spdx, Texts}

  describe "Spdx.evaluate/1" do
    test "handles expressions seen in hob's dependency graph" do
      assert {:ok, %{chosen: ["MIT"]}} = Spdx.evaluate("MIT OR Apache-2.0")
      assert {:ok, %{chosen: ["MIT"]}} = Spdx.evaluate("Apache-2.0 OR MIT")
      assert {:ok, %{chosen: ["MIT"]}} = Spdx.evaluate("MIT/Apache-2.0")
      assert {:ok, %{chosen: ["MIT"]}} = Spdx.evaluate("Zlib OR Apache-2.0 OR MIT")

      assert {:ok, %{chosen: ["Apache-2.0"]}} = Spdx.evaluate("Apache-2.0 OR GPL-2.0-only")
      assert {:ok, %{chosen: ["Apache-2.0"]}} = Spdx.evaluate("CC0-1.0 OR MIT-0 OR Apache-2.0")

      assert {:ok, %{chosen: ["MIT"]}} =
               Spdx.evaluate("Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT")

      assert {:ok, %{chosen: ["MIT", "BSD-3-Clause"]}} =
               Spdx.evaluate("(Apache-2.0 OR MIT) AND BSD-3-Clause")

      assert {:ok, %{chosen: ["MIT", "Unicode-3.0"]}} =
               Spdx.evaluate("(MIT OR Apache-2.0) AND Unicode-3.0")

      assert {:ok, %{chosen: ["MPL-2.0"]}} = Spdx.evaluate("MPL-2.0")
      assert {:ok, %{chosen: ["bzip2-1.0.6"]}} = Spdx.evaluate("bzip2-1.0.6")
    end

    test "rejects GPL-3, AGPL-3, unknown, and empty expressions" do
      assert {:error, msg} = Spdx.evaluate("GPL-3.0-only")
      assert msg =~ "GPL-3"

      assert {:error, _} = Spdx.evaluate("AGPL-3.0-or-later")
      assert {:error, _} = Spdx.evaluate("MIT OR GPL-3.0-only")
      assert {:error, _} = Spdx.evaluate("GPL-2.0-only")
      assert {:error, _} = Spdx.evaluate("LGPL-2.1-only")
      assert {:error, _} = Spdx.evaluate("Custom-Proprietary")
      assert {:error, _} = Spdx.evaluate("")
      assert {:error, _} = Spdx.evaluate(nil)
      assert {:error, _} = Spdx.evaluate("(MIT OR Apache-2.0")
    end

    property "any binary gives an ok or error result and never raises" do
      check all(input <- binary()) do
        result = Spdx.evaluate(input)
        assert match?({:ok, %{chosen: [_ | _]}}, result) or match?({:error, _}, result)
      end
    end

    property "OR chooses the same license regardless of operand order" do
      allowed = Spdx.allow_list()

      check all(
              subset <- uniq_list_of(member_of(allowed), min_length: 2, max_length: 5),
              shuffled = Enum.shuffle(subset)
            ) do
        {:ok, left} = Spdx.evaluate(Enum.join(subset, " OR "))
        {:ok, right} = Spdx.evaluate(Enum.join(shuffled, " OR "))
        assert left.chosen == right.chosen
      end
    end

    property "GPL-3 and AGPL-3 expressions are always rejected" do
      prefixes = [
        "GPL-3",
        "GPL-3.0",
        "GPL-3.0-or-later",
        "AGPL-3",
        "AGPL-3.0",
        "AGPL-3.0-or-later"
      ]

      check all(
              banned <- member_of(prefixes),
              safe <- member_of(["MIT", "Apache-2.0", "BSD-3-Clause"]),
              op <- member_of([" OR ", " AND ", "/"])
            ) do
        assert {:error, msg} = Spdx.evaluate(safe <> op <> banned)
        assert msg =~ "GPL-3"
      end
    end

    property "legacy slash syntax evaluates the same as OR" do
      allowed = Spdx.allow_list()

      check all(
              a <- member_of(allowed),
              b <- member_of(allowed),
              sep <- member_of(["/", " / "])
            ) do
        {:ok, slash} = Spdx.evaluate(a <> sep <> b)
        {:ok, explicit_or} = Spdx.evaluate(a <> " OR " <> b)
        assert slash.chosen == explicit_or.chosen
      end
    end

    property "AND keeps every branch's chosen license" do
      allowed = Spdx.allow_list()

      check all(
              a <- member_of(allowed),
              b <- member_of(allowed)
            ) do
        {:ok, result} = Spdx.evaluate("#{a} AND #{b}")
        assert a in result.chosen
        assert b in result.chosen
      end
    end
  end

  describe "Texts deduplication" do
    property "identical texts with different line endings or trailing spaces merge into one entry" do
      check all(
              lines <-
                list_of(string(:alphanumeric, min_length: 1, max_length: 20), min_length: 1),
              pad <- string([?\s, ?\t], max_length: 4)
            ) do
        lf = Enum.join(lines, "\n")
        crlf_padded = "\n" <> Enum.map_join(lines, "\r\n", &(&1 <> pad)) <> "\r\n\n"

        {h1, pool} = Texts.put(Texts.new_pool(), :license, lf, "pkg-a 1.0.0")
        {h2, pool} = Texts.put(pool, :license, crlf_padded, "pkg-b 1.0.0")

        assert h1 == h2
        finalized = Texts.finalize(pool)
        assert length(finalized.entries) == 1
        assert hd(finalized.entries).labels == ["pkg-a 1.0.0", "pkg-b 1.0.0"]
      end
    end

    property "deduplication assigns the same text id independent of insertion order" do
      check all(
              texts <-
                uniq_list_of(string(:alphanumeric, min_length: 5, max_length: 30),
                  min_length: 2,
                  max_length: 6
                )
            ) do
        items = Enum.with_index(texts, fn text, i -> {text, "pkg-#{i} 1.0.0"} end)

        pool_a =
          Enum.reduce(items, Texts.new_pool(), fn {text, label}, acc ->
            {_h, next} = Texts.put(acc, :license, text, label)
            next
          end)

        pool_b =
          items
          |> Enum.reverse()
          |> Enum.reduce(Texts.new_pool(), fn {text, label}, acc ->
            {_h, next} = Texts.put(acc, :license, text, label)
            next
          end)

        assert Texts.finalize(pool_a) == Texts.finalize(pool_b)
      end
    end

    @tag :tmp_dir
    test "picks LICENSE-APACHE instead of LICENSE-GPLv2 when Apache-2.0 is chosen", %{
      tmp_dir: dir
    } do
      File.write!(Path.join(dir, "LICENSE-APACHE"), "Apache text")
      File.write!(Path.join(dir, "LICENSE-GPLv2"), "GPL text")
      File.write!(Path.join(dir, "NOTICE"), "Notice text")

      entries = Texts.collect_for_package(dir, ["Apache-2.0"])
      texts = Enum.map(entries, & &1.text)
      kinds = Enum.map(entries, & &1.kind)

      assert "Apache text" in texts
      assert "Notice text" in texts
      refute "GPL text" in texts
      assert :notice in kinds
    end
  end

  describe "Notices" do
    @tag :tmp_dir
    test "check! passes when current and raises when stale or missing", %{tmp_dir: dir} do
      path = Path.join(dir, "THIRD_PARTY_NOTICES.md")

      assert_raise Mix.Error, ~r/is missing/, fn ->
        Notices.check!(path, "expected")
      end

      File.write!(path, "stale")

      assert_raise Mix.Error, ~r/is out of date/, fn ->
        Notices.check!(path, "expected")
      end

      File.write!(path, "expected")
      assert :ok = Notices.check!(path, "expected")
    end

    test "evaluate_license! raises with package details for disallowed license" do
      assert_raise Mix.Error, ~r/bad-crate 0\.1\.0.*GPL-3/, fn ->
        Notices.evaluate_license!("bad-crate", "0.1.0", "GPL-3.0-only")
      end
    end

    @tag :tmp_dir
    test "find_bundled_fonts ignores test fixtures and finds shipped fonts", %{tmp_dir: dir} do
      fixture = Path.join(dir, "apps/hob_native/test/support/fixtures/digits.ttf")
      shipped = Path.join(dir, "apps/hob_native/priv/fonts/ui.woff2")
      File.mkdir_p!(Path.dirname(fixture))
      File.mkdir_p!(Path.dirname(shipped))
      File.write!(fixture, "fake")
      File.write!(shipped, "fake")

      assert Notices.find_bundled_fonts(dir) == ["apps/hob_native/priv/fonts/ui.woff2"]
    end

    @tag :tmp_dir
    test "classify_icons separates lucide icons from other svgs", %{tmp_dir: dir} do
      File.write!(Path.join(dir, "check.svg"), ~s(<svg class="lucide lucide-check"></svg>))
      File.write!(Path.join(dir, "github.svg"), ~s(<svg viewBox="0 0 24 24"></svg>))
      File.write!(Path.join(dir, "readme.txt"), "not an icon")

      assert Notices.classify_icons(dir) == %{
               total: 2,
               lucide: ["check.svg"],
               other: ["github.svg"]
             }
    end

    @tag :tmp_dir
    test "render is deterministic and includes OR choices and Elixir NOTICE text", %{tmp_dir: dir} do
      crate_dir = Path.join(dir, "crate")
      elixir_dir = Path.join(dir, "elixir_dep")
      File.mkdir_p!(crate_dir)
      File.mkdir_p!(elixir_dir)
      File.write!(Path.join(crate_dir, "LICENSE-MIT"), "MIT Copyright Example")
      File.write!(Path.join(elixir_dir, "LICENSE"), "Apache Copyright Example")
      File.write!(Path.join(elixir_dir, "NOTICE"), "Important Elixir Notice")

      {:ok, rust_choice} = Spdx.evaluate("MIT OR Apache-2.0")
      {:ok, elixir_choice} = Spdx.evaluate("Apache-2.0")

      rust_pkgs = [
        %{
          kind: :rust,
          name: "example_crate",
          version: "1.0.0",
          license: "MIT OR Apache-2.0",
          license_override?: false,
          choice: rust_choice,
          source: "https://crates.io/crates/example_crate/1.0.0",
          dir: crate_dir,
          fallback_dirs: []
        }
      ]

      elixir_pkgs = [
        %{
          kind: :elixir,
          name: "example_hex",
          version: "2.0.0",
          optional?: false,
          license: "Apache-2.0",
          choice: elixir_choice,
          source: "https://hex.pm/packages/example_hex/2.0.0",
          dir: elixir_dir,
          fallback_dirs: []
        }
      ]

      assets = %{
        present?: true,
        version: "0.5.1",
        license: "Apache-2.0",
        total: 2,
        lucide: ["a.svg"],
        other: ["b.svg"]
      }

      output1 = Notices.render(dir, rust_pkgs, assets, [], elixir_pkgs)
      output2 = Notices.render(dir, rust_pkgs, assets, [], elixir_pkgs)

      assert output1 == output2
      assert output1 =~ "`MIT OR Apache-2.0` -> chose `MIT`"
      assert output1 =~ "Important Elixir Notice"
      assert output1 =~ "example_crate"
      assert output1 =~ "example_hex"
      refute output1 =~ dir
    end
  end
end
