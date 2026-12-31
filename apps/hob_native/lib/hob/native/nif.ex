defmodule Hob.Native.NIF.Request do
  @moduledoc false
  # What the environment and the configuration asked of this build. Mix asks
  # `__mix_recompile__?/0` before it compiles, and compiles this whole file again, so
  # Hob.Native.NIF too, when the answer has changed: a build made with HOB_SKIP_NATIVE=1
  # would otherwise stay without native code. It is a module of its own because Mix loads
  # the module it asks, and loading Hob.Native.NIF loads the native library.

  alias Hob.Native.Precompiled

  @config [
    build_native: Application.compile_env(:hob_native, :build_native, true),
    host: Application.compile_env(:hob_native, [Hob.Native, :host], :gpui_component),
    # RustlerPrecompiled's own force-build settings count as asking for a source build, so
    # Hob.Native.NIF builds, names and installs the library as for any source build.
    rustler_precompiled: [
      force_build_all: Application.compile_env(:rustler_precompiled, :force_build_all),
      force_build: Application.compile_env(:rustler_precompiled, :force_build)
    ]
  ]
  @request Precompiled.request(&System.get_env/1, @config)

  @spec config() :: keyword()
  def config, do: @config

  @spec request() :: Precompiled.request()
  def request, do: @request

  @spec __mix_recompile__?() :: boolean()
  def __mix_recompile__?, do: Precompiled.request(&System.get_env/1, @config) != @request
end

defmodule Hob.Native.NIF do
  @moduledoc "Low-level Rustler NIF facade generated and selected at compile time."

  alias Hob.Native.Precompiled

  request = Hob.Native.NIF.Request.request()
  @compiled request != :none
  @precompiled nil

  @doc "Reports whether this build loaded the native NIF implementation."
  @spec compiled?() :: boolean()
  def compiled?, do: :persistent_term.get({__MODULE__, :compiled}, @compiled)

  if @compiled do
    version = Mix.Project.config()[:version]
    project_root = Mix.Project.project_file() |> Path.dirname() |> Path.expand()
    checksum = Path.join(project_root, "checksum-Elixir.Hob.Native.NIF.exs")
    released_sources = Path.join(project_root, Precompiled.sources_file())
    env = &System.get_env/1

    target =
      :erlang.system_info(:system_architecture) |> List.to_string() |> Hob.Native.Target.triple()

    source_checkout? = Precompiled.source_checkout?(project_root, Mix.Project.deps_path())
    release_metadata? = Mix.env() == :release and source_checkout?

    {variant, build_from_source?} = request
    host = Precompiled.host(env, Hob.Native.NIF.Request.config()[:host])

    # Window capture (`inspect`) needs gpui's test-support features, which change how it
    # draws, so only development builds of the application (any MIX_ENV but prod and
    # release) carry it. Development and production builds share priv/native, so they
    # load different files; precompiled releases publish both.
    inspect? = Precompiled.inspect?(env)
    checksums = Precompiled.read_checksums(checksum)

    # A release's library is loaded only for the native sources it was built from
    # (native-sources.sha256): one built from others can lack NIFs this code calls.
    selection =
      Precompiled.select(
        build_from_source?: build_from_source?,
        checkout?: source_checkout? and not release_metadata?,
        target: target,
        variant: variant,
        version: version,
        checksums: checksums,
        released_sources: Precompiled.read_sources(released_sources),
        sources: fn -> Precompiled.sources_digest(project_root) end
      )

    force_build? = match?({:source, _reason}, selection)

    with {:source, reason} <- selection,
         message when is_binary(message) <-
           Precompiled.explain(reason, "#{version} #{target} #{variant}") do
      Mix.shell().info("hob_native builds the NIF from source: #{message}")
    end

    features =
      cond do
        System.get_env("MIX_TARGET") == "native_test" -> ["native-test"]
        System.get_env("MIX_ENV") == "e2e" -> ["gpui-component-host"]
        System.get_env("ZED_HEADLESS") == "1" -> ["real-gpui"]
        host == :gpui_component -> ["gpui-component-host"]
        host == :vanilla -> ["vanilla-host"]
      end

    features = if inspect?, do: Enum.uniq(features ++ ["inspect"]), else: features

    # Rustler always copies a source build to `hob_nif`, so copy that result
    # once to a target-specific load path before this module's on-load hook runs.
    # Subsequent Mix targets can then compile and load independently without
    # replacing the library already selected by another build directory.
    source_artifact = "hob_nif_#{variant}"
    targets = ["aarch64-apple-darwin", "x86_64-pc-windows-msvc", "x86_64-unknown-linux-gnu"]

    rustler_opts = [
      otp_app: :hob_native,
      crate: "hob_nif",
      path: "native",
      base_url: "https://github.com/GenericJam/hob/releases/download/v#{version}",
      version: version,
      targets: targets,
      nif_versions: ["2.15"],
      # Every published variant, so `mix rustler_precompiled.download --all` lists them.
      variants:
        Map.new(targets, fn target ->
          {target,
           for(
             name <- Precompiled.variant_atoms(),
             do: {name, fn -> Atom.to_string(name) == variant end}
           )}
        end),
      force_build: force_build?,
      default_features: false,
      features: features
    ]

    rustler_opts =
      if force_build? do
        # The library reports these (`native_build`, the inspector's `health`): this build's
        # name and the commit of the checkout it is built in (`-dirty` with uncommitted
        # changes), empty when that isn't known. Only a repository that tracks this crate
        # counts: hob_native in a project's deps/ sits inside the project's repository,
        # while a git dependency is its own.
        git = System.find_executable("git")
        in_root = &System.cmd(git, &1, cd: project_root, stderr_to_stdout: true)
        tracked = ~w(ls-files --error-unmatch native/Cargo.toml)
        describe = ~w(describe --always --dirty --abbrev=40)

        commit =
          with git when is_binary(git) <- git,
               {_tracked, 0} <- in_root.(tracked),
               {described, 0} <- in_root.(describe) do
            String.trim(described)
          else
            _unknown -> ""
          end

        # gpui notes where elements are, which the native tests click and measure, only in
        # builds with debug assertions.
        test_env =
          if System.get_env("MIX_TARGET") == "native_test",
            do: [{"CARGO_PROFILE_RELEASE_DEBUG_ASSERTIONS", "true"}],
            else: []

        rustler_opts
        |> Keyword.put(:load_from, {:hob_native, "priv/native/#{source_artifact}"})
        |> Keyword.put(
          :env,
          [{"HOB_NIF_VARIANT", variant}, {"HOB_NIF_COMMIT", commit} | test_env]
        )
      else
        rustler_opts
      end

    # Without them Rustler fails with `cargo` :enoent or a linker error, naming nothing
    # to install.
    if force_build? do
      if missing = Hob.Native.Target.missing_build_tools(), do: Mix.raise(missing)
    end

    use RustlerPrecompiled, rustler_opts

    case selection do
      {:precompiled, artifact} ->
        # A changed manifest or native source chooses again (a source build, when the
        # sources no longer match the release).
        @external_resource checksum
        @external_resource released_sources
        for {_name, file} <- Precompiled.source_files(project_root), do: @external_resource(file)

        @precompiled %{
          version: version,
          target: target,
          variant: variant,
          artifact: artifact,
          checksum: Map.fetch!(checksums, artifact)
        }

      {:source, _reason} ->
        extension = if match?({:win32, _}, :os.type()), do: ".dll", else: ".so"
        source = Path.join(project_root, "priv/native/hob_nif#{extension}")
        file = "#{source_artifact}#{extension}"

        # The build's priv is normally a symlink to the project's. Where Mix can't make one
        # (Windows without Developer Mode) it is a copy, taken when Rustler finished, before
        # this file existed, so the file goes into both.
        for dir <- Enum.uniq([project_root, Mix.Project.app_path()]) do
          destination = Path.join([dir, "priv/native", file])
          File.mkdir_p!(Path.dirname(destination))
          # A new file renamed into place: a running app keeps the library it mapped
          # (copying over it in place rewrites that mapping and crashes the app).
          partial = "#{destination}.#{System.unique_integer([:positive])}.tmp"
          File.cp!(source, partial)
          File.rename!(partial, destination)
        end
    end
  end

  @doc """
  The precompiled release artifact this build loads: its `version`, Rust `target`,
  `variant`, `artifact` (the archive's name) and `checksum` (`sha256:…`, from
  `checksum-Elixir.Hob.Native.NIF.exs`); `nil` for a build from source or without
  native code.
  """
  @spec precompiled() :: map() | nil
  def precompiled, do: @precompiled

  use Hob.Native.Generated
end
