defmodule Hob.Native.PrecompiledTest do
  use ExUnit.Case, async: true

  alias Hob.Native.Precompiled

  @moduletag :tmp_dir

  @version "0.3.0"
  @target "x86_64-pc-windows-msvc"
  @artifact "hob_nif-v0.3.0-nif-2.15-x86_64-pc-windows-msvc--vanilla-inspect.dll.tar.gz"

  # A Hex or git dependency of a published release: the manifest has the artifact and
  # the sources are the release's.
  defp released(overrides \\ []) do
    Keyword.merge(
      [
        build_from_source?: false,
        checkout?: false,
        target: @target,
        variant: "vanilla-inspect",
        version: @version,
        checksums: %{@artifact => "sha256:abc"},
        released_sources: "digest",
        sources: fn -> "digest" end
      ],
      overrides
    )
  end

  defp env(vars), do: &Map.get(vars, &1)

  defp rustler_precompiled_builds?(version) do
    RustlerPrecompiled.Config.new(
      otp_app: :hob_native,
      module: __MODULE__,
      base_url: "https://example.com",
      version: version,
      force_build: false
    ).force_build?
  end

  describe "select/1" do
    test "a fetched dependency with the artifact in the checksum manifest loads it" do
      assert Precompiled.select(released()) == {:precompiled, @artifact}
    end

    test "a source checkout builds from source, whatever is published" do
      assert Precompiled.select(released(checkout?: true)) == {:source, :checkout}
    end

    test "HOB_BUILD_FROM_SOURCE builds from source" do
      assert Precompiled.select(released(build_from_source?: true)) == {:source, :requested}
    end

    test "a -dev version builds from source, though the manifest has its artifact" do
      for version <- ["0.3.0-dev", "0.3.0-dev.1"] do
        checksums = %{Precompiled.artifact(version, @target, "vanilla-inspect") => "sha256:abc"}

        facts =
          released(version: version, checksums: checksums, sources: fn -> flunk("hashed") end)

        assert Precompiled.select(facts) == {:source, :dev_version}
        # What RustlerPrecompiled does with it, which a different answer would hide.
        assert rustler_precompiled_builds?(version)
      end

      refute rustler_precompiled_builds?("0.3.0-rc.1")
    end

    test "without the artifact in the manifest it builds from source" do
      assert Precompiled.select(released(checksums: %{})) == {:source, :no_checksum}

      # A manifest of another release (version) doesn't name this one.
      other = %{String.replace(@artifact, "0.3.0", "0.3.1") => "sha256:abc"}
      assert Precompiled.select(released(checksums: other)) == {:source, :no_checksum}
    end

    test "native sources that changed since the release build from source" do
      assert Precompiled.select(released(sources: fn -> "changed" end)) ==
               {:source, :sources_changed}

      # Without the released digest nothing is compared, or hashed.
      unhashed = released(released_sources: nil, sources: fn -> flunk("hashed") end)
      assert Precompiled.select(unhashed) == {:source, :sources_changed}
    end

    test "only hashes the sources when everything else allows the artifact" do
      hashed = fn -> flunk("hashed") end

      assert {:source, :checkout} = Precompiled.select(released(checkout?: true, sources: hashed))

      assert {:source, :no_checksum} =
               Precompiled.select(released(checksums: %{}, sources: hashed))
    end

    test "unpublished targets and variants build from source" do
      assert Precompiled.select(released(target: nil)) == {:source, :target}
      assert Precompiled.select(released(variant: "desktop-inspect")) == {:source, :variant}
    end

    test "a headless build (ZED_HEADLESS=1, real GPUI without a host) builds from source" do
      headless = Precompiled.variant(env(%{"ZED_HEADLESS" => "1", "MIX_ENV" => "prod"}), :vanilla)
      # Even a manifest naming its archive doesn't make it a published variant.
      checksums = %{Precompiled.artifact(@version, @target, headless) => "sha256:abc"}

      assert Precompiled.select(released(variant: headless, checksums: checksums)) ==
               {:source, :variant}
    end

    test "HOB_BUILD_FROM_SOURCE and RustlerPrecompiled's force-build settings build from source" do
      requested? = &Precompiled.source_requested?(env(&1), &2)

      refute requested?.(%{}, [])
      assert requested?.(%{"HOB_BUILD_FROM_SOURCE" => "1"}, [])
      assert requested?.(%{"RUSTLER_PRECOMPILED_FORCE_BUILD_ALL" => "true"}, [])
      assert requested?.(%{}, force_build_all: true)
      assert requested?.(%{}, force_build: [hob_native: true])
      refute requested?.(%{}, force_build: [other_app: true])
      # The application setting wins over the variable, as in RustlerPrecompiled.
      refute requested?.(%{"RUSTLER_PRECOMPILED_FORCE_BUILD_ALL" => "1"}, force_build_all: false)

      assert Precompiled.select(
               released(build_from_source?: requested?.(%{}, force_build_all: true))
             ) ==
               {:source, :requested}
    end
  end

  test "a build's request changes with what it would build, not with how that is written" do
    config = [build_native: true, host: :vanilla, rustler_precompiled: []]
    request = &Precompiled.request(env(&1), Keyword.merge(config, &2))

    assert request.(%{}, []) == {"vanilla-inspect", false}

    for same <- [
          %{"MIX_ENV" => "test"},
          %{"HOB_SKIP_NATIVE" => "0"},
          %{"HOB_NATIVE_HOST" => "vanilla"}
        ],
        do: assert(request.(same, []) == request.(%{}, []))

    assert request.(%{"HOB_SKIP_NATIVE" => "1"}, []) == :none

    assert request.(%{"HOB_NATIVE_HOST" => "gpui_component"}, []) ==
             {"gpui-component-inspect", false}

    assert request.(%{"HOB_BUILD_FROM_SOURCE" => "1"}, []) == {"vanilla-inspect", true}
    assert request.(%{"ZED_HEADLESS" => "1"}, []) == {"headless", false}

    # HOB_BUILD_FROM_SOURCE wins over `build_native: false`, HOB_SKIP_NATIVE over both.
    assert request.(%{}, build_native: false) == :none
    assert {_variant, true} = request.(%{"HOB_BUILD_FROM_SOURCE" => "1"}, build_native: false)
    assert request.(%{"HOB_BUILD_FROM_SOURCE" => "1", "HOB_SKIP_NATIVE" => "1"}, []) == :none

    assert_raise ArgumentError, ~r/unsupported HOB_NATIVE_HOST: "other"/, fn ->
      request.(%{"HOB_NATIVE_HOST" => "other"}, [])
    end
  end

  test "development builds select the -inspect variant, production and releases don't" do
    assert Precompiled.variant(env(%{}), :vanilla) == "vanilla-inspect"
    assert Precompiled.variant(env(%{"MIX_ENV" => "test"}), :vanilla) == "vanilla-inspect"

    assert Precompiled.variant(env(%{"MIX_ENV" => "dev"}), :gpui_component) ==
             "gpui-component-inspect"

    assert Precompiled.variant(env(%{"MIX_ENV" => "prod"}), :vanilla) == "vanilla"

    assert Precompiled.variant(env(%{"MIX_ENV" => "release"}), :gpui_component) ==
             "gpui-component"

    # Repository-only builds, which nothing publishes.
    assert Precompiled.variant(env(%{"MIX_ENV" => "e2e"}), :vanilla) == "desktop-inspect"

    assert Precompiled.variant(
             env(%{"MIX_TARGET" => "native_test", "MIX_ENV" => "prod"}),
             :vanilla
           ) ==
             "native_test-inspect"

    assert Precompiled.variant(env(%{"ZED_HEADLESS" => "1"}), :vanilla) == "headless"

    published = Precompiled.variants()

    assert Enum.sort(published) ==
             ~w(gpui-component gpui-component-inspect vanilla vanilla-inspect)
  end

  test "names artifacts as RustlerPrecompiled downloads them" do
    assert Precompiled.artifact(@version, @target, "vanilla-inspect") == @artifact

    assert Precompiled.artifact(@version, "aarch64-apple-darwin", "gpui-component") ==
             "libhob_nif-v0.3.0-nif-2.15-aarch64-apple-darwin--gpui-component.so.tar.gz"
  end

  test "a path dependency on a git checkout is a source checkout; fetched dependencies aren't" do
    # Not ExUnit's :tmp_dir, which is in this repository: its .git would make every directory a checkout.
    tmp = Path.join(System.tmp_dir!(), "hob-precompiled-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf(tmp) end)

    # The fork's repository, which an application depends on by path (../hob).
    repository = Path.join(tmp, "hob")
    File.mkdir_p!(Path.join(repository, ".git"))
    File.mkdir_p!(Path.join(repository, "apps/hob_native"))

    # An application in its own repository with hob as a git dependency (its own clone)
    # and as a Hex package.
    app = Path.join(tmp, "app")
    deps = Path.join(app, "deps")
    File.mkdir_p!(Path.join(app, ".git"))
    File.mkdir_p!(Path.join(deps, "hob_native/.git"))
    File.mkdir_p!(Path.join(deps, "hob_native/apps/hob_native"))
    File.mkdir_p!(Path.join(deps, "hex/hob_native"))

    # A copy without git, as `git archive` makes.
    archive = Path.join(tmp, "archive/apps/hob_native")
    File.mkdir_p!(archive)

    assert Precompiled.source_checkout?(Path.join(repository, "apps/hob_native"), deps)
    refute Precompiled.source_checkout?(Path.join(deps, "hob_native/apps/hob_native"), deps)
    refute Precompiled.source_checkout?(Path.join(deps, "hex/hob_native"), deps)
    refute Precompiled.source_checkout?(archive, deps)
  end

  describe "sources_digest/1" do
    @workspace %{
      "Cargo.lock" => "# lock\n",
      "Cargo.toml" => "[workspace]\n",
      ".cargo/config.toml" => "[build]\nincremental = false\n",
      "rust-toolchain.toml" => "[toolchain]\nchannel = \"1.95.0\"\n"
    }

    # hob_native beside hob and hob_components, as in `apps/` or unpacked packages.
    defp crates!(parent) do
      for {path, contents} <- [
            {"hob_native/native/src/lib.rs", "fn nif() {}\n"},
            {"hob_native/native/Cargo.toml", "[package]\nname = \"hob_nif\"\n"},
            {"hob/native/src/lib.rs", "pub fn core() {}\n"},
            {"hob_components/native/src/lib.rs", "pub fn components() {}\n"}
          ] do
        write!(Path.join(parent, path), contents)
      end

      Path.join(parent, "hob_native")
    end

    # The repository (or a git dependency): the workspace's files at its root.
    defp repository!(tmp) do
      for {name, contents} <- @workspace, do: write!(Path.join([tmp, "repo", name]), contents)
      crates!(Path.join(tmp, "repo/apps"))
    end

    # Unpacked Hex packages: the lockfile in native/, the rest in build-inputs/, and the
    # toolchain in native/ as well.
    defp packages!(tmp) do
      root = crates!(Path.join(tmp, "packages"))

      for {name, contents} <- @workspace do
        dir = if name == "Cargo.lock", do: "native", else: "build-inputs"
        write!(Path.join([root, dir, name]), contents)
      end

      toolchain = "rust-toolchain.toml"
      write!(Path.join([root, "native", toolchain]), Map.fetch!(@workspace, toolchain))
      root
    end

    defp write!(path, contents) do
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, contents)
    end

    test "is the same for the same sources in the repository and in packages",
         %{tmp_dir: tmp} do
      repository = repository!(tmp)
      digest = Precompiled.sources_digest(repository)
      assert digest =~ ~r/^[0-9a-f]{64}$/
      assert Precompiled.sources_digest(packages!(tmp)) == digest

      # A vendored crate's sources count; what only its own development needs isn't packaged.
      crate = Path.join(repository, "native/compat/gpui")

      for name <- ~w(examples/input.rs tests/a.rs Cargo.lock),
          do: write!(Path.join(crate, name), "")

      assert Precompiled.sources_digest(repository) == digest

      write!(Path.join(crate, "src/examples/lib.rs"), "")
      refute Precompiled.sources_digest(repository) == digest
      File.rm_rf!(crate)

      # Build output and CRLF checkouts are the same sources.
      write!(Path.join(repository, "native/target/release/hob_nif.dll"), "binary")
      write!(Path.join(tmp, "repo/apps/hob/native/src/lib.rs"), "pub fn core() {}\r\n")
      assert Precompiled.sources_digest(repository) == digest
    end

    test "changes with any native source or workspace build input", %{tmp_dir: tmp} do
      root = repository!(tmp)

      assert ["workspace/.cargo/config.toml", "workspace/Cargo.lock", "workspace/Cargo.toml"] ++
               ["workspace/rust-toolchain.toml"] ==
               for({"workspace/" <> _ = name, _path} <- Precompiled.source_files(root), do: name)

      original = Precompiled.sources_digest(root)

      changes =
        [Path.join(tmp, "repo/apps/hob_components/native/src/lib.rs")] ++
          for name <- Map.keys(@workspace), do: Path.join([tmp, "repo", name])

      digests =
        Enum.map(changes, fn file ->
          File.write!(file, File.read!(file) <> "# changed\n")
          Precompiled.sources_digest(root)
        end)

      # Each change gives a new digest.
      assert length(Enum.uniq([original | digests])) == length(changes) + 1
    end
  end
end
