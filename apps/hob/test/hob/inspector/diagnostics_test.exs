defmodule Hob.Inspector.DiagnosticsTest do
  # The native backend is configured for the whole VM.
  use Hob.Test, async: false

  alias Hob.Inspector.Diagnostics

  @release %{
    version: "0.1.0",
    target: "x86_64-pc-windows-msvc",
    variant: "vanilla-inspect",
    artifact: "hob_nif-v0.1.0-nif-2.15-x86_64-pc-windows-msvc--vanilla-inspect.dll.tar.gz",
    checksum: "sha256:0123"
  }

  # A native backend as Hob.Native.NIF answers when it loaded a precompiled release
  # artifact (the workflow passed the variant and commit to the build) or a source build.
  defmodule Backend do
    def compiled?, do: true

    def native_build do
      {:ok,
       %{
         variant: "vanilla-inspect",
         features: ["vanilla-host", "inspect"],
         profile: "release",
         source: "D:/a/hob/hob/apps/hob_native/native",
         commit: "4f1c0de",
         path: "c:/app/_build/dev/lib/hob_native/priv/native/hob_nif.dll",
         modified: 1_766_000_000
       }}
    end

    def precompiled, do: :persistent_term.get({__MODULE__, :precompiled})
  end

  defmodule App do
    use Hob.Application

    @impl Hob.Application
    def mount(_args), do: {:ok, []}
  end

  setup do
    previous = Application.get_env(:hob, :native_backend)
    Application.put_env(:hob, :native_backend, Backend)

    on_exit(fn ->
      :persistent_term.erase({Backend, :precompiled})

      if previous,
        do: Application.put_env(:hob, :native_backend, previous),
        else: Application.delete_env(:hob, :native_backend)
    end)

    %{runtime: start_runtime!(App)}
  end

  test "health names the precompiled release the native library came from",
       %{runtime: runtime} do
    :persistent_term.put({Backend, :precompiled}, @release)

    assert %{
             variant: "vanilla-inspect",
             commit: "4f1c0de",
             built_at: "2025-12-17T19:33:20Z",
             precompiled: @release
           } = Diagnostics.health(runtime).native

    :persistent_term.put({Backend, :precompiled}, nil)
    assert %{variant: "vanilla-inspect", precompiled: nil} = Diagnostics.health(runtime).native
  end

  @tag :tmp_dir
  test "a changed native source of a precompiled NIF module needs a restart, not a reload",
       %{runtime: runtime, tmp_dir: tmp} do
    # A module as RustlerPrecompiled generates it for a downloaded library (its on-load
    # hook) with Hob.Native.NIF's native sources as external resources, loaded from its
    # .beam file.
    module = Hob.Inspector.DiagnosticsTest.PrecompiledNIF
    native_source = Path.join(tmp, "lib.rs")
    File.write!(native_source, "")
    source = Path.join(tmp, "precompiled_nif.ex")

    File.write!(source, """
    defmodule #{inspect(module)} do
      @external_resource #{inspect(native_source)}
      def load_rustler_precompiled, do: :ok
    end
    """)

    {:ok, [^module], _diagnostics} =
      Kernel.ParallelCompiler.compile_to_path([source], tmp, return_diagnostics: true)

    beam = Path.join(tmp, "#{module}.beam")
    :code.purge(module)
    {:module, ^module} = :code.load_abs(String.to_charlist(Path.rootname(beam)))

    on_exit(fn ->
      :code.purge(module)
      :code.delete(module)
    end)

    File.touch!(native_source, File.stat!(beam, time: :posix).mtime + 60)

    assert %{restart_required: true, native_changed: changed, reloaded: []} =
             Diagnostics.reload(runtime)

    assert Enum.any?(changed, &(Path.basename(&1) == "lib.rs"))
  end

  # The application is a Mix project in another VM, as `reload` compiles the project it runs in.
  @tag :tmp_dir
  test "a reload names the modules it loaded again, whoever compiled them", %{tmp_dir: tmp} do
    edit = fn value -> "defmodule Edited do\n  def value, do: #{value}\nend\n" end
    File.mkdir_p!(Path.join(tmp, "lib"))
    File.write!(Path.join(tmp, "lib/edited.ex"), edit.(1))
    File.write!(Path.join(tmp, "lib/other.ex"), "defmodule Other do\n  def value, do: 0\nend\n")

    File.write!(Path.join(tmp, "mix.exs"), """
    defmodule Reloaded.MixProject do
      use Mix.Project
      def project, do: [app: :reloaded, version: "0.1.0", prune_code_paths: false]
    end
    """)

    File.write!(Path.join(tmp, "run.exs"), """
    {:ok, windows} = Hob.Windows.start_link(native: Hob.Test.Native)
    0 = Other.value()
    1 = Edited.value()
    reload = fn -> Map.take(Hob.Inspector.Diagnostics.reload(windows), [:status, :reloaded]) end

    edit = fn code ->
      File.write!("lib/edited.ex", code)
      File.touch!("lib/edited.ex", System.os_time(:second) + 10)
    end

    unchanged = reload.()
    edit.(#{inspect(edit.(2))})
    edited = reload.()
    2 = Edited.value()
    edit.(#{inspect(edit.(333))})
    {_, 0} = System.cmd(System.find_executable("mix"), ["compile"], stderr_to_stdout: true)
    compiled = reload.()
    333 = Edited.value()
    IO.puts("REPORTS " <> inspect({unchanged, edited, compiled}))
    """)

    paths = Enum.flat_map(:code.get_path(), &["-pa", to_string(&1)])

    {output, status} =
      System.cmd(System.find_executable("elixir"), paths ++ ["-S", "mix", "run", "run.exs"],
        cd: tmp,
        env: [{"MIX_ENV", "dev"}, {"MIX_TARGET", nil}, {"MIX_BUILD_PATH", nil}, {"MIX_EXS", nil}],
        stderr_to_stdout: true
      )

    assert status == 0, output

    assert output =~
             "REPORTS " <>
               inspect({
                 %{status: :noop, reloaded: []},
                 %{status: :ok, reloaded: ["Edited"]},
                 %{status: :noop, reloaded: ["Edited"]}
               })
  end
end
