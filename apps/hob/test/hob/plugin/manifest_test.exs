defmodule Hob.Plugin.ManifestTest do
  # Not async: a property counts the atoms in the VM.
  use ExUnit.Case, async: false
  use ExUnitProperties

  import Hob.TestSupport.PluginGenerators

  alias Hob.Plugin.Manifest

  @valid """
  # Comments are fine.
  %{
    plugin_spec_version: 1,
    name: :hob_sample,
    kind: :service,
    description: "Does a sample.",
    selftest: HobSample.SelfTest,
    nifs: [HobSample.NIF, :hob_sample_nif],
    packaging: %{
      macos: %{info_plist: %{"NSCameraUsageDescription" => "To see."}},
      windows: %{libraries: ["priv/native/x.dll"]}
    }
  }
  """

  # What the parser makes itself for quotes.
  @parser_atoms [~s("""), "'''"]

  defp parse(text), do: Manifest.parse(text, :hob_sample, modules())

  defp problems(text) do
    assert {:error, problems} = parse(text)
    problems
  end

  # The valid manifest with one piece replaced.
  defp problems(old, new) do
    text = String.replace(@valid, old, new)
    assert text != @valid
    problems(text)
  end

  test "a manifest is read, and what it left out is filled in" do
    assert parse(@valid) ==
             {:ok,
              %{
                plugin_spec_version: 1,
                name: :hob_sample,
                kind: :service,
                description: "Does a sample.",
                selftest: HobSample.SelfTest,
                nifs: [HobSample.NIF, :hob_sample_nif],
                surfaces: [],
                on_start: nil,
                supervised: [],
                packaging: %{
                  macos: %{
                    info_plist: %{"NSCameraUsageDescription" => "To see."},
                    entitlements: %{},
                    libraries: []
                  },
                  windows: %{
                    capabilities: [],
                    restricted_capabilities: [],
                    libraries: ["priv/native/x.dll"]
                  },
                  linux: %{debian_packages: [], libraries: []}
                }
              }}
  end

  test "every problem is listed at once, with where it is" do
    text = """
    %{
      nmae: :hob_sample,
      name: :hob_other,
      kind: :servce,
      description: "",
      nifs: HobSample.NIF,
      surfaces: [%{name: "a plot"}],
      on_start: String.upcase("x"),
      packaging: %{linux: %{libraries: ["/etc/passwd"], packages: []}}
    }
    """

    assert problems(text) == [
             ":nmae isn't a field of a manifest",
             "plugin_spec_version is missing",
             "name must be :hob_sample, the application that ships it, got :hob_other",
             "kind must be :elixir or :service or :surface, got :servce",
             "description must be text, got \"\"",
             "nifs must be a list, got HobSample.NIF",
             "surfaces, item 1.name must be text without spaces, got \"a plot\"",
             "surfaces, item 1.module is missing",
             "on_start must be a module of :hob_sample, got code on line 8; " <>
               "a manifest is data, and nothing in it is run",
             ":packages isn't a field of packaging.linux",
             "packaging.linux.libraries, item 1 must be a path inside the plugin, " <>
               "such as \"priv/native/libx.so\", got \"/etc/passwd\""
           ]
  end

  describe "a manifest can't run code" do
    @tag :tmp_dir
    test "a call in it is a problem, and isn't made", %{tmp_dir: dir} do
      path = Path.join(dir, "made")

      for call <- [
            "File.touch!(#{inspect(path)})",
            "\"\#{File.touch!(#{inspect(path)})}\"",
            ":\"\#{File.touch!(#{inspect(path)})}\"",
            "(fn -> File.touch!(#{inspect(path)}) end).()"
          ] do
        assert [problem] = problems(~s("Does a sample."), call)

        assert problem =~
                 "description must be text, got code on line 6"
      end

      assert [problem] = problems("File.touch!(#{inspect(path)})")
      assert problem =~ "the manifest must be a map, got code on line 1"
      refute File.exists?(path)
    end

    test "only the plugin's own modules can be named for hob to call" do
      for field <- ["on_start: ", "selftest: "], module <- ["System", ":os", "HobOther.Boot"] do
        text = String.replace(@valid, "selftest: HobSample.SelfTest", field <> module)
        assert [problem] = problems(text)

        assert problem ==
                 field
                 |> String.replace(": ", "")
                 |> Kernel.<>(" must be a module of :hob_sample, got #{module}")
      end

      assert ["supervised, item 1 must be a module of :hob_sample, got Task"] =
               problems("selftest: HobSample.SelfTest", "supervised: [Task]")
    end
  end

  test "a manifest given as a term is held to the same rules" do
    {:ok, manifest} = parse(@valid)

    assert Manifest.validate(manifest, :hob_sample, modules()) == {:ok, manifest}

    assert Manifest.validate(
             %{manifest | on_start: System, supervised: [HobSample.NIF | HobSample.NIF]},
             :hob_sample,
             modules()
           ) ==
             {:error,
              [
                "on_start must be a module of :hob_sample, got System",
                "supervised must be a list, got an improper one"
              ]}

    assert Manifest.validate(~D[2026-01-01], :hob_sample, []) ==
             {:error, ["the manifest must be a map, got ~D[2026-01-01]"]}
  end

  test "a name the VM hasn't seen is reported and stays text" do
    name = "never_seen_#{System.unique_integer([:positive])}"

    assert ["kind must be :elixir or :service or :surface, got :" <> ^name] =
             problems(":service", ":" <> name)

    module = "NeverSeen#{System.unique_integer([:positive])}"

    assert ["selftest must be a module of :hob_sample, got " <> ^module] =
             problems("HobSample.SelfTest", module)

    assert [":" <> _name_isn_t_a_field] = problems("selftest:", name <> ":")
    assert_raise ArgumentError, fn -> String.to_existing_atom("Elixir." <> module) end
    assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
  end

  test "a file that isn't Elixir, isn't text or is empty is one clear problem" do
    assert problems("%{\n  kind: :a\n  name: :b}") == ["line 3: syntax error before: name"]
    assert ["line 1: missing terminator: }" <> _where] = problems("%{")
    assert problems(<<"%{", 255, "}">>) == ["the file isn't UTF-8 text"]

    assert problems("") == ["the manifest must be a map, got nothing"]
    assert problems(@valid <> @valid) == ["the manifest must be a map, got several expressions"]

    # The parser itself raises on these two.
    assert problems("%{\n  kind:true}") == ["line 2: syntax error at kind"]
    assert problems("%{\n  \"a\" kind: 1}") == ["line 2: syntax error at kind"]
  end

  test "a field given twice is a problem, where Elixir would take the last" do
    assert problems("kind: :service,", "kind: :service, kind: :service,") == [
             "kind must be :elixir or :service or :surface, got two values"
           ]
  end

  test "a path can't leave the plugin's directory, as any system reads it" do
    for path <- [
          "../x.dll",
          "priv/../../x.dll",
          "/x.dll",
          "C:x.dll",
          "..\\\\x.dll",
          "priv/x\\0.dll",
          "priv/./x.dll",
          "priv//x.dll",
          "priv/x.dll/"
        ] do
      assert [problem] = problems("priv/native/x.dll", path)
      assert problem =~ "packaging.windows.libraries, item 1 must be a path inside the plugin"
    end
  end

  test "Info.plist keys are text, and a usage description has text to show" do
    assert [
             "packaging.macos.info_plist.NSCameraUsageDescription must be text, got true"
           ] =
             problems(~s("To see."), "true")

    assert [
             "packaging.macos.info_plist has the key :kind; keys must be text in quotes, on one line"
           ] =
             problems(~s("NSCameraUsageDescription"), ":kind")
  end

  test "a plugin's kind has to fit what it brings" do
    assert ["a plugin of kind :elixir has no nifs" <> _hint] = problems(":service", ":elixir")
    assert ["a plugin of kind :surface must list" <> _hint] = problems(":service", ":surface")

    assert ["a plugin of kind :service must list its NIF" <> _hint] =
             problems("[HobSample.NIF, :hob_sample_nif]", "[]")

    assert ["a plugin of kind :service has no surfaces" <> _hint] =
             problems("nifs:", "surfaces: [%{name: \"plot\", module: HobSample.NIF}], nifs:")
  end

  @tag :tmp_dir
  # Windows lets only some users make links.
  @tag :unix
  test "a path is judged by its text, wherever the VM runs", %{tmp_dir: dir} do
    # Not a link to `/`: the folder stays after the test, and Credo's globs follow links.
    [plugin, elsewhere] = Enum.map(["plugin", "elsewhere"], &Path.join(dir, &1))
    Enum.each([plugin, elsewhere], &File.mkdir!/1)
    File.ln_s!(elsewhere, Path.join(plugin, "priv"))

    File.cd!(plugin, fn ->
      assert Path.safe_relative("priv/file") == :error
      assert {:ok, _manifest} = parse(@valid)
    end)
  end

  test "another version of the format is refused" do
    assert problems("plugin_spec_version: 1", "plugin_spec_version: 2") ==
             ["plugin_spec_version must be 1, got 2"]
  end

  test "a name that ends up in a list of names has no spaces or line breaks in it" do
    for name <- ["a b", "a\\nb", "a\\tb"] do
      assert [problem] = problems("windows: %{", ~s(windows: %{capabilities: ["#{name}"], ))
      assert problem =~ "packaging.windows.capabilities, item 1 must be text without spaces"
    end
  end

  test "a problem shows control characters instead of sending them to the terminal" do
    assert problems(":service", ~S(:"a\0\e[2J\r\n\u202Eb")) ==
             [
               "kind must be :elixir or :service or :surface, " <>
                 ~S(got :a\u{0}\u{1B}[2J\u{D}\u{A}\u{202E}b)
             ]

    assert problems("%{\n  kind: :a\n  \"\e[2J\"}") == [
             "line 3: syntax error before: text in quotes"
           ]
  end

  test "text for a person can have lines, but nothing that acts on a terminal or hides the order" do
    for ok <- ["two\\nlines", "a\\ttab", "日本語", "می‌خواهم"] do
      text = String.replace(@valid, "Does a sample.", ok)
      assert {:ok, _manifest} = parse(text)
    end

    for bad <- ["a\\e[31mb", "a\\rb", "a\\bb", "a\\u202Eb", "a\\u2066b", "a\\u009Bb"] do
      assert ["description must be text" <> _rest] = problems("Does a sample.", bad)
    end

    # A name or a path is one line.
    for bad <- ["priv/a\\n.so", "priv/a\\t.so", "priv/a\\e[31m.so", "priv/a\\u202Eb.so"] do
      assert [problem] = problems("priv/native/x.dll", bad)
      assert problem =~ "packaging.windows.libraries, item 1 must be a path inside the plugin"
    end

    assert ["packaging.macos.info_plist has the key" <> _rest] =
             problems("NSCameraUsageDescription", "NSCamera\\nUsageDescription")
  end

  test "a syntax error names what it found as it is written" do
    for {found, shown} <- [
          {":foo", ":foo"},
          {":ключ", ":ключ"},
          {":" <> String.duplicate("n", 200), "a long name"},
          {String.duplicate("ключ", 50), "a long name"},
          {"foo", "foo"},
          {~S("some text"), "text in quotes"},
          {~S("some #{1}"), "text in quotes"},
          {"~w(a b)", "a sigil"},
          {"~WORDS(a b)", "a sigil"},
          {"12", ~S("12")}
        ] do
      assert problems("%{\n  kind: :service\n  #{found}}") == [
               "line 3: syntax error before: #{shown}"
             ]
    end
  end

  test "an application without a list of modules has none" do
    assert Manifest.parse(@valid, :hob_sample, nil) == Manifest.parse(@valid, :hob_sample, [])
  end

  test "only Info.plist has usage descriptions" do
    named = ~s(macos: %{entitlements: %{"com.example.UsageDescription" => true}, )
    assert {:ok, manifest} = parse(String.replace(@valid, "macos: %{", named))
    assert manifest.packaging.macos.entitlements == %{"com.example.UsageDescription" => true}
  end

  property "a valid manifest written out as text reads back the same" do
    check all(manifest <- manifest(:hob_sample)) do
      assert {:ok, read} = parse(inspect(manifest, limit: :infinity, printable_limit: :infinity))
      assert {:ok, ^read} = Manifest.validate(manifest, :hob_sample, modules())

      assert Map.take(read, Map.keys(manifest) -- [:packaging]) ==
               Map.delete(manifest, :packaging)
    end
  end

  property "any text is a manifest or a list of problems, and no name in it becomes an atom" do
    check all(text <- one_of([manifest_text(), binary()])) do
      known = :erlang.system_info(:atom_count)
      answer = parse(text)
      assert_answer(answer)

      # Parsing can load a module of Elixir's, with atoms of its own, and the parser makes the
      # atoms for one-letter sigils and for quotes. What it may not do is keep a name.
      for atom <- atoms_since(known) do
        name =
          atom
          |> Atom.to_string()
          |> String.replace_prefix("sigil_", "")
          |> String.replace_prefix("Elixir.", "")

        assert name in @parser_atoms or byte_size(name) <= 1 or not String.contains?(text, name)
      end
    end
  end

  property "any term is a manifest or a list of problems" do
    check all(term <- manifest_term()) do
      assert_answer(Manifest.validate(term, :hob_sample, modules()))
    end
  end

  # The VM numbers atoms in the order they were made; 131, 75 is the external format's tag for an
  # atom given by its number.
  defp atoms_since(known) do
    for number <- known..(:erlang.system_info(:atom_count) - 1)//1,
        do: :erlang.binary_to_term(<<131, 75, number::24>>)
  end

  defp assert_answer({:ok, manifest}), do: assert(manifest.name == :hob_sample)

  defp assert_answer({:error, problems}) do
    assert [_ | _] = problems
    assert Enum.all?(problems, &String.printable?/1)

    refute Enum.any?(
             problems,
             &(&1 =~ ~r/[\x{0}-\x{1F}\x{7F}-\x{9F}\x{202A}-\x{202E}\x{2066}-\x{2069}]/u)
           )

    # What the parser calls a token.
    refute Enum.any?(problems, &(&1 =~ ~r/\{(atom|name|sigil|int|bin_heredoc),/))
  end
end
