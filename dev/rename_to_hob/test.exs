# Tests of dev/rename_to_hob.exs: elixir dev/rename_to_hob/test.exs
#
# They stay out of `mix ci.checks`: the tool goes away once hob is renamed.

System.put_env("RENAME_TO_HOB_TEST", "1")
Code.require_file("../rename_to_hob.exs", __DIR__)
ExUnit.start()

defmodule RenameToHobTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO, only: [capture_io: 1]

  setup_all do
    %{rules: RenameToHob.load_rules()}
  end

  defp rename(rules, path, text) do
    result = RenameToHob.rename_text(path, text, rules)
    assert result.unexplained == []
    result.text
  end

  test "names of this library are renamed", %{rules: rules} do
    for {path, before, expected} <- [
          {"apps/hob/lib/a.ex", "alias GPUI.Element", "alias Hob.Element"},
          {"apps/hob/lib/a.ex", ~S|~GPUI"<text/>"|, ~S|~HOB"<text/>"|},
          {"apps/hob/lib/a.ex", "import GPUI, only: [sigil_GPUI: 2]",
           "import Hob, only: [sigil_HOB: 2]"},
          {"apps/hob/lib/a.ex", "send(pid, {:gpui, self(), x})", "send(pid, {:hob, self(), x})"},
          {"apps/hob/lib/a.ex", "{:gpui_reload, files}", "{:hob_reload, files}"},
          {"apps/hob/lib/a.ex", ~S|System.get_env("GPUI_NEW_THING")|,
           ~S|System.get_env("HOB_NEW_THING")|},
          {"apps/hob/lib/a.ex", ~S|:filename.basedir(:user_cache, "gpui")|,
           ~S|:filename.basedir(:user_cache, "hob")|},
          {"apps/hob/lib/a.ex", ~S|code = "a\nGPUI.Runtime.stop(r)"|,
           ~S|code = "a\nHob.Runtime.stop(r)"|},
          {"apps/hob/lib/a.ex", "defmodule Mix.Tasks.Gpui.New do",
           "defmodule Mix.Tasks.Hob.New do"},
          {"apps/hob_native/native/src/lib.rs", ~S|rustler::init!("Elixir.GPUI.Native.NIF")|,
           ~S|rustler::init!("Elixir.Hob.Native.NIF")|},
          {"apps/hob_native/native/src/lib.rs", "use gpui_core::Style;", "use hob_core::Style;"},
          {"apps/hob_native/native/src/lib.rs", ~S|eprintln!("gpui: no")|,
           ~S|eprintln!("hob: no")|},
          {"apps/hob_native/native/src/lib.rs", ~S|id("gpui-elixir-input-1")|,
           ~S|id("hob-input-1")|},
          {".github/workflows/ci.yml", "run: mix gpui.new_task", "run: mix hob.new_task"},
          {"README.md", "`apps/gpui/lib/gpui/new.ex`", "`apps/hob/lib/hob/new.ex`"},
          {"apps/hob/a_test.exs", "gpui_nif-v0.2.0-carascan.1-nif", "hob_nif-v0.1.0-dev-nif"},
          {"apps/hob/mix.exs", "https://github.com/elixir-crab/gpui",
           "https://github.com/GenericJam/hob"}
        ] do
      assert rename(rules, path, before) == expected
    end
  end

  test "names of the toolkit and of the past are kept", %{rules: rules} do
    for {path, text} <- [
          {"apps/hob_native/native/src/a.rs", "use gpui::{px, Window}; // GPUI draws it"},
          {"apps/hob_native/native/src/a.rs", "use zed_gpui as gpui;"},
          {"apps/hob_native/native/src/a.rs", "fn open_gpui_window() {}"},
          {"apps/hob_native/native/Cargo.toml",
           ~S|gpui_linux = { package = "gpui_linux" } # real-gpui|},
          {"Cargo.lock",
           ~s|[[package]]\nname = "gpui"\ndependencies = [\n "gpui_shared_string",\n]\n|},
          {"apps/hob/lib/a.ex", ~S|System.get_env("GPUI_X11_SCALE_FACTOR")|},
          {"apps/hob/lib/a.ex", "host == :gpui_component"},
          {"apps/hob/lib/a.ex", ~S|{"bold", [:gpui, :FontWeight, :BOLD]}|},
          {"codegen/hob/style.ex", "defrustmod(GPUI, as: :gpui)\nGPUI.px(value)"},
          {"apps/hob_native/native/src/a.rs", "// `compat/gpui/src/animation_clock.rs`"},
          {"apps/hob_native/test/support/a.exs", ~S|font_family: "GPUI Test Digits"|},
          {"README.md", "https://github.com/GenericJam/gpui/issues/150"},
          {"README.md", "[elixir-crab/gpui](https://github.com/elixir-crab/gpui)"},
          {"decisions/2026-12-30-a.md", "`GPUI.*` became `Hob.*`"},
          {"apps/hob_native/native/compat/gpui/src/a.rs", "// GPUI renders; gpui_nif_x; mix gpui"}
        ] do
      assert rename(rules, path, text) == text
    end
  end

  test "a longer name of ours isn't taken for the toolkit's", %{rules: rules} do
    text = "gpui_component gpui_components gpui_components_consumer gpui-component-host"

    assert rename(rules, "apps/hob/lib/a.ex", text) ==
             "gpui_component hob_components hob_components_consumer gpui-component-host"
  end

  test "in vendored crates only our patch notes change", %{rules: rules} do
    assert rename(
             rules,
             "apps/hob_native/native/compat/gpui/src/a.rs",
             "// GPUI-ELIXIR PATCH: for GPUI.Inspector (`gpui_nif`), as GPUI draws\nuse gpui_util;"
           ) == "// HOB PATCH: for Hob.Inspector (`hob_nif`), as GPUI draws\nuse gpui_util;"
  end

  test "a changelog changes above its first release only", %{rules: rules} do
    text = "# Changelog\n\n## Unreleased\n- `GPUI.New`\n\n## 0.2.0 - 2026-09-08\n- `GPUI.Old`\n"

    assert rename(rules, "apps/hob/CHANGELOG.md", text) ==
             String.replace(text, "GPUI.New", "Hob.New")
  end

  test "prose no rule knows is reported, not guessed", %{rules: rules} do
    result = RenameToHob.rename_text("apps/hob/lib/a.ex", "x\n# GPUI likes this", rules)
    assert result.unexplained == [{2, "# GPUI likes this"}]
    assert result.text == "x\n# GPUI likes this"

    assert [_hit] = RenameToHob.rename_text("Cargo.toml", "# on GPUI included", rules).unexplained
  end

  test "a reviewed sentence is found when its lines are wrapped differently", %{rules: rules} do
    rules = %{
      rules
      | reviewed: [RenameToHob.compile_reviewed({"a.md", "which {GPUI} moves the", :hob})]
    }

    assert rename(rules, "a.md", "a window which\n  GPUI moves\n  the way") ==
             "a window which\n  Hob moves\n  the way"
  end

  test "aliases the rename puts out of order are sorted, others left alone", %{rules: rules} do
    assert rename(rules, "a.ex", "  alias GPUI.View\n  alias Ha.Data\n  alias Zed\n") ==
             "  alias Ha.Data\n  alias Hob.View\n  alias Zed\n"

    unsorted = "alias Zed\nalias GPUI.View\n"
    assert rename(rules, "a.ex", unsorted) == "alias Zed\nalias Hob.View\n"
  end

  test "Cargo.lock keeps Cargo's order", %{rules: rules} do
    lock = """
    version = 4

    [[package]]
    name = "gpui_core"
    version = "0.2.0"

    [[package]]
    name = "gpui_nif"
    version = "0.2.0"
    dependencies = [
     "gpui_core",
     "gpui_linux",
    ]

    [[package]]
    name = "hashbrown"
    version = "0.2.0"
    """

    assert rename(rules, "Cargo.lock", lock) == """
           version = 4

           [[package]]
           name = "hashbrown"
           version = "0.2.0"

           [[package]]
           name = "hob_core"
           version = "0.1.0-dev"

           [[package]]
           name = "hob_nif"
           version = "0.1.0-dev"
           dependencies = [
            "gpui_linux",
            "hob_core",
           ]
           """
  end

  test "a -dev version isn't a release a test could have loaded", %{rules: rules} do
    assert rename(rules, "apps/hob/test/a_test.exs", ~S(version: "0.2.0-carascan.1")) ==
             ~S(version: "0.1.0")

    assert rename(rules, "apps/hob/mix.exs", ~S(@version "0.2.0-carascan.1")) ==
             ~S(@version "0.1.0-dev")
  end

  test "file names", %{rules: rules} do
    for {path, expected} <- [
          {"apps/gpui/lib/mix/tasks/gpui.new.ex", "apps/hob/lib/mix/tasks/hob.new.ex"},
          {"apps/gpui_native/native/compat/gpui/a.rs", "apps/hob_native/native/compat/gpui/a.rs"},
          {"apps/gpui_native/test/gpui_component_test.exs",
           "apps/hob_native/test/gpui_component_test.exs"},
          {"decisions/2026-12-30-gpui-draws.md", "decisions/2026-12-30-gpui-draws.md"},
          {"LICENSE", "LICENSE"}
        ],
        do: assert(RenameToHob.target_path(path, rules) == expected)
  end

  describe "in a checkout" do
    setup do
      root = Path.join(System.tmp_dir!(), "rename-to-hob-#{System.unique_integer([:positive])}")
      on_exit(fn -> File.rm_rf!(root) end)
      File.mkdir_p!(Path.join(root, "apps/gpui/lib"))
      File.write!(Path.join(root, "apps/gpui/lib/gpui.ex"), "defmodule GPUI do\nend\n")
      {_out, 0} = System.cmd("git", ["init", "-q"], cd: root)
      %{root: root, rules: %{RenameToHob.load_rules() | edits: %{}}}
    end

    test "uncommitted files are found, and moved with their text", %{root: root, rules: rules} do
      plan = RenameToHob.plan(root, rules)

      assert plan.edits == [
               {"apps/gpui/lib/gpui.ex", "apps/hob/lib/hob.ex", "defmodule Hob do\nend\n"}
             ]
    end

    test "a name inside a binary file needs a rule", %{root: root, rules: rules} do
      File.write!(Path.join(root, "plain.bin"), <<0, "GPUI Test">>)

      utf16 =
        for order <- [:big, :little],
            do: :unicode.characters_to_binary("GPUI", :utf8, {:utf16, order})

      File.write!(Path.join(root, "big.ttf"), Enum.at(utf16, 0))
      File.write!(Path.join(root, "little.ico"), Enum.at(utf16, 1))
      File.write!(Path.join(root, "other.png"), <<0, "PNG">>)

      assert Enum.sort(RenameToHob.plan(root, rules).unexplained) ==
               for(
                 name <- ["big.ttf", "little.ico", "plain.bin"],
                 do: {name, 0, "(inside a binary file)"}
               )

      plan = RenameToHob.plan(root, %{rules | kept_binaries: [known: ~r/./]})
      assert plan.unexplained == []
      assert [_, _, _] = plan.kept
    end

    test "a name that is taken is reported", %{root: root, rules: rules} do
      File.mkdir_p!(Path.join(root, "apps/hob/lib"))
      File.write!(Path.join(root, "apps/hob/lib/hob.ex"), "")
      plan = RenameToHob.plan(root, rules)
      assert plan.collisions == [{"apps/gpui/lib/gpui.ex", "apps/hob/lib/hob.ex"}]
    end

    test "a written edit whose text is gone is reported", %{root: root, rules: rules} do
      rules = %{rules | edits: %{"apps/hob/lib/hob.ex" => [{"was here", "is here"}]}}
      assert RenameToHob.plan(root, rules).stale_edits == [{"apps/hob/lib/hob.ex", "was here"}]
    end

    test "an edit that adds to its text is made once", %{root: root, rules: rules} do
      rules = %{rules | edits: %{"apps/hob/lib/hob.ex" => [{"end\n", "end\n\n# hob now\n"}]}}
      path = Path.join(root, "apps/gpui/lib/gpui.ex")

      for _run <- 1..2 do
        for {_path, _target, text} <- RenameToHob.plan(root, rules).edits,
            do: File.write!(path, text)

        assert File.read!(path) == "defmodule Hob do\nend\n\n# hob now\n"
      end
    end

    test "the generators leave no build behind, also when one fails", %{root: root, rules: rules} do
      write =
        ~S(mkdir -p "$MIX_BUILD_PATH" && echo "$HOB_SKIP_NATIVE" > "$MIX_BUILD_PATH/skipped")

      kept = ~S(cat "$MIX_BUILD_PATH/skipped" > generated)
      File.mkdir_p!(Path.join(root, "_build/test"))

      capture_io(fn ->
        RenameToHob.run_generators(root, %{
          rules
          | generators: [["sh", "-c", write], ["sh", "-c", kept]]
        })
      end)

      assert File.read!(Path.join(root, "generated")) == "1\n"
      assert File.ls!(Path.join(root, "_build")) == ["test"]
      assert File.ls!(Path.join(root, "_build/test")) == []

      capture_io(fn ->
        assert_raise RuntimeError, ~r/failed/, fn ->
          RenameToHob.run_generators(root, %{
            rules
            | generators: [["sh", "-c", write <> "; exit 1"]]
          })
        end
      end)

      assert File.ls!(Path.join(root, "_build")) == ["test"]
    end

    test "the fork's checksums go, hob's own stay", %{root: root, rules: rules} do
      File.write!(Path.join(root, "native-sources.sha256"), "0000\n")
      name = "checksum-Elixir.GPUI.Native.NIF.exs"
      File.write!(Path.join(root, name), ~s(%{"gpui_nif-v0.2.0-carascan.1" => "sha256:0"}))
      plan = RenameToHob.plan(root, rules)
      assert plan.deletes == [name]
    end
  end
end
