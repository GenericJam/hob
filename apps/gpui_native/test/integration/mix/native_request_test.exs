defmodule GPUI.Native.NIF.RequestTest do
  # The variables a native build is chosen by, changed between two `mix compile` runs. A
  # project of its own has gpui_native's NIF module; its `GPUI.Native.Target` finds no build
  # tools, so a build of the native library says so and stops before `cargo`.
  use ExUnit.Case, async: true

  alias GPUI.Maintainer.Paths

  @moduletag :tmp_dir
  @moduletag timeout: 120_000

  setup %{tmp_dir: tmp} do
    File.mkdir_p!(Path.join(tmp, "lib"))

    for name <- ~w(nif precompiled) do
      source = Path.join(Paths.app(:gpui_native), "lib/gpui/native/#{name}.ex")
      File.cp!(source, Path.join(tmp, "lib/#{name}.ex"))
    end

    File.write!(Path.join(tmp, "lib/target.ex"), """
    defmodule GPUI.Native.Target do
      def triple(_architecture), do: nil
      def missing_build_tools, do: "the native build started"
    end
    """)

    # What the NIF module needs, already compiled, without gpui_native itself.
    for app <- ~w(gpui rustler_precompiled rustler)a do
      File.mkdir_p!(Path.join(tmp, "libs/#{app}"))
      File.cp_r!(Application.app_dir(app, "ebin"), Path.join(tmp, "libs/#{app}/ebin"))
    end

    File.write!(Path.join(tmp, "mix.exs"), """
    defmodule Request.MixProject do
      use Mix.Project
      def project, do: [app: :gpui_native, version: "0.1.0-dev", prune_code_paths: false]
    end
    """)

    :ok
  end

  defp compile(tmp, env) do
    unset = ~w(MIX_ENV MIX_TARGET MIX_BUILD_PATH MIX_BUILD_ROOT ZED_HEADLESS GPUI_SKIP_NATIVE
               GPUI_BUILD_FROM_SOURCE GPUI_NATIVE_HOST)

    System.cmd(System.find_executable("mix"), ["compile"],
      cd: tmp,
      stderr_to_stdout: true,
      env:
        unset
        |> Map.new(&{&1, nil})
        |> Map.put("ERL_LIBS", Path.join(tmp, "libs"))
        |> Map.merge(env)
    )
  end

  test "a build that skipped the native code is compiled again without GPUI_SKIP_NATIVE",
       %{tmp_dir: tmp} do
    assert {output, 0} = compile(tmp, %{"GPUI_SKIP_NATIVE" => "1"})
    assert output =~ "Compiling 3 files"

    # The same request again, though written differently, compiles nothing.
    assert {output, 0} = compile(tmp, %{"GPUI_SKIP_NATIVE" => "true"})
    refute output =~ "Compiling"

    assert {output, status} = compile(tmp, %{})
    assert output =~ "the native build started"
    assert status != 0
  end
end
