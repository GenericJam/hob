defmodule Hob.Umbrella.MixProject do
  use Mix.Project

  # The coordinated version of every app here (release tag `v<version>`; see
  # apps/hob/guides/deployment/native-builds.md, "Publishing a release").
  @version "0.1.0-rc.2"

  def project do
    [
      apps_path: "apps",
      version: @version,
      start_permanent: Mix.env() == :prod,
      elixirc_options: [check_cwd: false],
      deps: deps(),
      aliases: aliases()
    ]
  end

  def cli do
    [
      preferred_envs: [
        ci: :test,
        "ci.checks": :test,
        "ci.sources": :test,
        "ci.native": :test,
        "hob.test.codegen": :test,
        "hob.test.hosts": :test,
        "hob.test.packages": :test,
        "hob.test.precompiled": :release,
        "hob.release.check": :release,
        # The maintainer modules they run compile with the test NIF, which `mix ci` builds.
        "rust.fmt": :test,
        "rust.check": :test,
        "rust.clippy": :test,
        "rust.headless.clippy": :test,
        "rust.core.clippy": :test,
        "rust.test": :test,
        "hob.test.e2e": :e2e,
        "hob.test.mode_switch": :dev,
        "hob.visual.capture": :e2e
      ]
    ]
  end

  defp deps do
    [
      {:ex_slop, "~> 0.4", runtime: false},
      {:jump_credo_checks, "~> 0.1.0", only: [:dev, :test], runtime: false},
      # CVE scan over mix.lock. `mix deps.audit` alone fails (`YamlElixir.read_from_file/1 is
      # undefined`): run `mix do app.start + deps.audit`, which starts yaml_elixir.
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      # Property tests (`use ExUnitProperties`); see AGENTS.md, "Property tests".
      {:stream_data, "~> 1.4", only: [:dev, :test]},
      {:quickbeam, "~> 0.11.0", runtime: false},
      {:reach, "~> 2.0", runtime: false},
      {:ex_dna, "~> 1.0", runtime: false},
      {:dialyxir, "~> 1.0", runtime: false},
      {:credo, "~> 1.0", runtime: false},
      {:ex_doc, "~> 0.40.3", runtime: false},
      {:rustq, "~> 1.0.0-rc.9", runtime: false},
      {:json_codec, "~> 0.2.3", runtime: false, override: true},
      {:igniter, "~> 0.8.2"}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get", "cmd git config core.hooksPath .githooks"],
      "ci.checks": [
        "ci.sources",
        "compile --warnings-as-errors",
        "format --check-formatted",
        "hob.tailwind.palette --check",
        "hob.notices --check",
        "test --exclude native",
        "credo --strict",
        "ex_dna --max-clones 0",
        "reach.check --arch --smells"
      ],
      "ci.native": [
        "compile --warnings-as-errors",
        "rustq.check",
        "rust.fmt --check",
        "rust.check",
        "rust.clippy",
        "rust.headless.clippy",
        "rust.core.clippy",
        "rust.e2e.fmt --check",
        "rust.e2e.clippy",
        "rust.test",
        "test --only native",
        "hob.test.codegen",
        "hob.test.native"
      ],
      ci: [
        "ci.sources",
        "compile --warnings-as-errors",
        "rustq.check",
        "format --check-formatted",
        "hob.tailwind.palette --check",
        "hob.notices --check",
        "rust.fmt --check",
        "rust.check",
        "rust.clippy",
        "rust.headless.clippy",
        "rust.core.clippy",
        "rust.e2e.fmt --check",
        "rust.e2e.clippy",
        "rust.test",
        "hob.test.codegen",
        "test",
        "credo --strict",
        "ex_dna --max-clones 0",
        "reach.check --arch --smells",
        "hob.test.native"
      ],
      "ci.sources": &check_gate_sources/1,
      "rustq.check": &rustq_check/1,
      # These run Hob.Maintainer modules, which hob_native compiles from dev/; inside
      # `mix ci` the compile has already run and isn't repeated.
      "rust.fmt": ["compile", &rust_fmt/1],
      "rust.check": ["compile", &rust_check/1],
      "rust.clippy": ["compile", &rust_clippy/1],
      "rust.headless.clippy": ["compile", &rust_headless_clippy/1],
      "rust.core.clippy": ["compile", &rust_core_clippy/1],
      "rust.e2e.fmt": &rust_e2e_fmt/1,
      "rust.e2e.clippy": &rust_e2e_clippy/1,
      "rust.test": ["compile", &rust_test/1],
      "hob.notices": ["compile", "hob.notices"]
    ]
  end

  # The formatter, Credo, ExDNA and Reach all pass when a pattern in their configuration
  # matches nothing, so a moved directory would drop out of the gate without a word. A
  # pattern for `apps/*` has to match in every app: the others would hide the one that moved.
  defp check_gate_sources(_args) do
    %{configs: [%{files: %{included: credo}}]} = config!(".credo.exs")

    patterns = [
      {".formatter.exs", config!(".formatter.exs")[:inputs]},
      {".credo.exs", credo},
      {".ex_dna.exs", config!(".ex_dna.exs").paths},
      {".reach.exs", config!(".reach.exs")[:checks][:source_paths]}
    ]

    for {file, globs} <- patterns, pattern <- globs, glob <- [pattern | per_app(pattern)] do
      unless glob |> Path.wildcard(match_dot: true) |> Enum.any?(&File.regular?/1),
        do: Mix.raise("#{file}: #{glob} matches no file, so that check would skip it silently")
    end
  end

  defp per_app("apps/*/" <> rest) do
    for mix_file <- Path.wildcard("apps/*/mix.exs"),
        do: Path.join(Path.dirname(mix_file), rest)
  end

  defp per_app(_pattern), do: []

  defp config!(file), do: file |> Code.eval_file() |> elem(0)

  defp rustq_check(_args) do
    Mix.Task.run("rustq.gen", ["--check"])
  end

  defp rust_fmt(args), do: Hob.Maintainer.NativeWorkspace.fmt!(args)
  defp rust_check(_args), do: Hob.Maintainer.NativeWorkspace.check_workspace!()
  defp rust_clippy(_args), do: run_rust_clippy([])

  defp rust_headless_clippy(_args),
    do: run_rust_clippy(no_default_features: true, features: ["real-gpui"])

  defp rust_core_clippy(_args),
    do: run_rust_clippy(no_default_features: true, features: ["vanilla-host"])

  defp rust_e2e_fmt(args),
    do: rust_cmd(["fmt", "--manifest-path", e2e_manifest()] ++ args)

  # It hands files over as Unix does, so it doesn't compile on Windows, where nothing uses it.
  defp rust_e2e_clippy(_args) do
    unless match?({:win32, _name}, :os.type()),
      do: rust_cmd(["clippy", "--manifest-path", e2e_manifest(), "--", "-D", "warnings"])
  end

  # Our copy of gpui_platform_linux is no member of the workspace, and reads what strangers send. On
  # Linux its tests run with the workspace's.
  defp rust_test(_args) do
    packages =
      case :os.type() do
        {:unix, :linux} -> ~w(hob_core hob_components hob_nif gpui_platform_linux)
        _other -> []
      end

    Hob.Maintainer.NativeWorkspace.test!(
      Enum.map(packages, &{:package, &1}) ++ [all_features: true]
    )
  end

  defp run_rust_clippy(options),
    do: Hob.Maintainer.NativeWorkspace.clippy!([{:package, "hob_nif"} | options])

  defp e2e_manifest, do: "apps/hob_native/test/support/desktop/drivers/linux/Cargo.toml"

  defp rust_cmd(args) do
    env = [{"RUST_FONTCONFIG_DLOPEN", System.get_env("RUST_FONTCONFIG_DLOPEN", "1")}]
    {_, status} = System.cmd("cargo", args, into: IO.stream(), stderr_to_stdout: true, env: env)

    if status != 0, do: Mix.raise("cargo #{Enum.join(args, " ")} failed")
  end
end
