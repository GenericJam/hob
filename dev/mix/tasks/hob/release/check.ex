defmodule Mix.Tasks.Hob.Release.Check do
  @moduledoc """
  Builds the public packages and their documentation, and audits dependencies: retired Hex
  packages, Rust advisories, and the licences of what an app ships (`mix hob.notices`, which
  refuses those the MIT native library can't carry, made again from the sources).
  """

  use Mix.Task

  import Hob.Maintainer.Command, only: [run!: 4]

  @shortdoc "Validates public packages, docs, and dependency licenses"

  @packages ~w(hob hob_components hob_native hob_dev)

  @impl Mix.Task
  def run(_args) do
    root = File.cwd!()

    docs_env = dev_env() ++ fontconfig_env()
    run!("mix", ["deps.get"], docs_env, root)
    run!("mix", ["deps.compile", "ex_doc"], docs_env, root)

    hob_dir = Path.join([root, "apps", "hob"])
    run!("mix", ["docs", "--warnings-as-errors"], docs_env, hob_dir)

    Enum.each(@packages, fn package ->
      package_dir = Path.join([root, "apps", package])
      run!("mix", ["hex.audit"], dev_env(), package_dir)
    end)

    Mix.Task.run("hob.test.packages")

    Hob.Maintainer.NativeWorkspace.audit!()

    Mix.Task.run("hob.notices", ["--check", "--full"])
  end

  defp fontconfig_env,
    do: [{"RUST_FONTCONFIG_DLOPEN", System.get_env("RUST_FONTCONFIG_DLOPEN", "1")}]

  defp dev_env, do: [{"MIX_ENV", "dev"}, {"HOB_SKIP_NATIVE", "1"}]
end
