defmodule Mix.Tasks.Hob.Test.Packages do
  @moduledoc """
  Builds the public package payloads and validates them in isolated consumers.

  The consumer processes compile the exact unpacked payloads without access to
  repository-only tooling or a working Cargo executable.
  """

  use Mix.Task

  import Hob.Maintainer.Command, only: [run!: 4]

  @shortdoc "Builds and validates the public packages in isolated consumers"

  @packages [:hob, :hob_components, :hob_native, :hob_dev]

  @impl Mix.Task
  def run(_args) do
    root = File.cwd!()
    workdir = Path.join(System.tmp_dir!(), "hob-packages-#{System.unique_integer([:positive])}")
    packages = Path.join(workdir, "packages")

    File.mkdir_p!(packages)

    try do
      unpacked = build_packages!(root, packages)
      validate_package_contents!(unpacked)
      validate_package_projects!(unpacked)
      validate_native_source_graphs!(unpacked)
      validate_consumer!(workdir, "hob_consumer", [:hob], unpacked)
      validate_consumer!(workdir, "components_consumer", [:hob, :hob_components], unpacked)

      validate_consumer!(
        workdir,
        "native_consumer",
        [:hob, :hob_components, :hob_native],
        unpacked
      )

      validate_consumer!(workdir, "dev_consumer", [:hob, :hob_dev], unpacked)
    after
      File.rm_rf!(workdir)
    end
  end

  defp build_packages!(root, packages) do
    Map.new(@packages, fn package ->
      package_name = Atom.to_string(package)
      destination = Path.join(packages, package_name)

      run!(
        "mix",
        ["hex.build", "--unpack", "--output", destination],
        package_env(),
        Path.join([root, "apps", package_name])
      )

      {package, destination}
    end)
  end

  defp validate_package_contents!(packages) do
    assert_file!(packages.hob, "lib/hob.ex")
    assert_file!(packages.hob, "native/src/generated/schema.rs")
    assert_file!(packages.hob, "THIRD_PARTY_NOTICES.md")
    assert_file!(packages.hob_components, "lib/hob/ui.ex")
    assert_file!(packages.hob_components, "native/src/generated/schema.rs")
    assert_file!(packages.hob_native, "lib/hob/native/nif.ex")
    assert_file!(packages.hob_native, "native/Cargo.toml")
    assert_file!(packages.hob_native, "native/Cargo.lock")
    assert_file!(packages.hob_native, "native/rust-toolchain.toml")
    assert_file!(packages.hob_native, "priv/THIRD_PARTY_NOTICES.md")
    assert_file!(packages.hob_dev, "lib/hob/dev_server.ex")
    assert_file!(packages.hob_dev, "lib/mix/tasks/hob.server.ex")
    reject_path!(packages.hob_dev, "test")

    reject_path!(packages.hob, "codegen")
    reject_path!(packages.hob, "dev")
    reject_path!(packages.hob, "native/target")
    reject_path!(packages.hob_components, "native/target")
    reject_path!(packages.hob_native, "native/target")

    for package <- Map.values(packages),
        forbidden <- ["rustq.exs", "mix.lock", "deps", "_build"] do
      reject_path!(package, forbidden)
    end
  end

  defp validate_package_projects!(packages) do
    validate_package_project!(packages.hob, [])
    validate_package_project!(packages.hob_components, [:hob])
    validate_package_project!(packages.hob_native, [:hob, :hob_components])
    validate_package_project!(packages.hob_dev, [:hob])
  end

  defp validate_package_project!(package, _dependencies) do
    packages_root = Path.dirname(package)
    env = [{"HOB_PACKAGE_VALIDATION_ROOT", packages_root} | package_env()]

    run!("mix", ["deps.get"], env, package)
    run!("mix", ["compile", "--warnings-as-errors"], env, package)
    run!("mix", ["docs", "--warnings-as-errors"], env, package)
  end

  defp validate_native_source_graphs!(packages) do
    manifest = Path.join(packages.hob_native, "native/Cargo.toml")

    for {host, feature} <- [vanilla: "vanilla-host", gpui_component: "gpui-component-host"] do
      metadata =
        Hob.Maintainer.NativeWorkspace.metadata_for_manifest!(manifest, [
          "--no-default-features",
          "--features",
          feature
        ])

      graph = Hob.Maintainer.CargoMetadata.new!(metadata)

      Hob.Maintainer.NativeWorkspace.check_manifest!(manifest,
        no_default_features: true,
        features: feature
      )

      assert_native_dependency!(graph, "hob_core", host)

      case host do
        :vanilla ->
          refute_native_dependency!(graph, "hob_components", host)
          refute_native_dependency!(graph, "gpui-component", host)

        :gpui_component ->
          assert_native_dependency!(graph, "hob_components", host)
          assert_native_dependency!(graph, "gpui-component", host)
      end
    end
  end

  defp assert_native_dependency!(graph, dependency, host) do
    unless Hob.Maintainer.CargoMetadata.depends_on?(graph, "hob_nif", dependency) do
      Mix.raise("unpacked #{host} source graph is missing #{dependency}")
    end
  end

  defp refute_native_dependency!(graph, dependency, host) do
    if Hob.Maintainer.CargoMetadata.depends_on?(graph, "hob_nif", dependency) do
      Mix.raise("unpacked #{host} source graph unexpectedly resolves #{dependency}")
    end
  end

  defp validate_consumer!(workdir, name, apps, packages) do
    consumer = Path.join(workdir, name)
    dependencies = Enum.map(apps, &dependency_source(&1, packages))

    write!(consumer, "mix.exs", consumer_mix_source(name, dependencies))

    if :hob_native in apps do
      write!(consumer, "config/config.exs", consumer_config_source())
    end

    write!(consumer, "test/test_helper.exs", test_helper_source())
    write!(consumer, "test/package_test.exs", consumer_test_source(apps))

    run!("mix", ["deps.get"], consumer_env(), consumer)
    run!("mix", ["compile", "--warnings-as-errors"], consumer_env(), consumer)
    run!("mix", ["test"], consumer_env(), consumer)
  end

  defp dependency_source(app, packages) do
    {app, [path: Map.fetch!(packages, app), override: true]}
  end

  defp consumer_mix_source(name, dependencies) do
    module = Module.concat([Macro.camelize(name), "MixProject"])
    # reach:disable-next-line unsafe_atom_creation -- one of the consumer names above
    app = String.to_atom(name)

    quote generated: true do
      defmodule unquote(module) do
        use Mix.Project

        def project do
          [
            app: unquote(app),
            version: "0.1.0",
            elixir: "~> 1.20",
            deps: unquote(Macro.escape(dependencies))
          ]
        end

        def application, do: [extra_applications: [:logger]]
      end
    end
    |> source_from_ast()
  end

  defp consumer_config_source do
    quote generated: true do
      import Config

      config :hob_native, build_native: false
    end
    |> source_from_ast()
  end

  defp test_helper_source do
    quote generated: true do
      ExUnit.start()
    end
    |> source_from_ast()
  end

  defp consumer_test_source(apps) do
    assertions =
      [
        quote(do: assert(Code.ensure_loaded?(Hob))),
        quote(do: refute(Code.ensure_loaded?(RustQ))),
        quote(do: refute(Code.ensure_loaded?(QuickBEAM))),
        quote(do: refute(Code.ensure_loaded?(Reach)))
      ]
      |> maybe_add_assertion(
        apps == [:hob],
        quote(do: refute(Code.ensure_loaded?(Hob.Components.Schema)))
      )
      |> maybe_add_assertion(
        apps == [:hob],
        quote do
          assert Hob.Schema.Registry.native_tags(Hob.Schema.registry()) ==
                   Enum.map(Hob.Schema.Core.components(), & &1.tag)
        end
      )
      |> maybe_add_assertion(
        :hob_components in apps,
        quote(do: assert(Code.ensure_loaded?(Hob.UI)))
      )
      |> maybe_add_assertion(
        :hob_components in apps,
        quote do
          registry =
            Hob.Schema.registry()
            |> Hob.Schema.Registry.include(Hob.Schema.Surfaces)
            |> Hob.Schema.Registry.include(Hob.Components.Schema.Declarations)

          assert :ui_button in Hob.Schema.Registry.native_tags(registry)
        end
      )
      |> maybe_add_assertion(
        :hob_native in apps,
        quote(do: assert(Code.ensure_loaded?(Hob.Native.NIF)))
      )
      |> maybe_add_assertion(
        :hob_native in apps,
        quote(do: refute(Hob.Native.available?()))
      )
      |> maybe_add_assertion(
        :hob_dev in apps,
        quote(do: assert(Code.ensure_loaded?(Hob.DevServer)))
      )
      |> maybe_add_assertion(
        :hob_dev in apps,
        quote(do: assert(Code.ensure_loaded?(Mix.Tasks.Hob.Server)))
      )

    quote generated: true do
      defmodule PackageIsolationTest do
        @moduledoc false

        use ExUnit.Case, async: true

        test "loads only the packaged public applications" do
          (unquote_splicing(assertions))
        end
      end
    end
    |> source_from_ast()
  end

  defp source_from_ast(ast) do
    ast
    |> Macro.to_string()
    |> Code.format_string!()
    |> then(&[&1, ?\n])
    |> IO.iodata_to_binary()
  end

  defp maybe_add_assertion(assertions, true, assertion), do: assertions ++ [assertion]
  defp maybe_add_assertion(assertions, false, _assertion), do: assertions

  defp assert_file!(root, relative) do
    unless File.regular?(Path.join(root, relative)) do
      Mix.raise("package is missing #{relative}")
    end
  end

  defp reject_path!(root, relative) do
    if File.exists?(Path.join(root, relative)) do
      Mix.raise("package unexpectedly contains #{relative}")
    end
  end

  defp write!(root, relative, contents) do
    path = Path.join(root, relative)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, contents)
  end

  defp package_env, do: [{"MIX_ENV", "dev"}, {"HOB_SKIP_NATIVE", "1"}]

  defp consumer_env do
    [
      {"MIX_ENV", "test"},
      {"HOB_SKIP_NATIVE", "1"},
      {"HOB_BUILD_FROM_SOURCE", "0"},
      {"CARGO", Path.join(System.tmp_dir!(), "hob-no-cargo")}
    ]
  end
end
