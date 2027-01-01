defmodule Mix.Tasks.Hob.Test.E2e do
  @moduledoc """
  Builds local desktop infrastructure and runs native E2E tests.

      mix hob.test.e2e
      mix hob.test.e2e --group windows --group remote
      mix hob.test.e2e apps/hob_native/test/e2e/hob/windows/focus_test.exs

  On Linux they run in groups, each under an X server and a session bus of its own. `controls` has
  every file that no other group names, so none can be forgotten.

  With `HOB_E2E_VIDEO=DIR` the screen of each run is recorded there, with the time of day in the
  picture. It needs `ffmpeg`.
  """
  use Mix.Task

  @shortdoc "Runs local Hob desktop E2E tests"
  @project_root Hob.Maintainer.Paths.app(:hob_native)
  @macos_driver Path.join(@project_root, "test/support/desktop/drivers/macos")

  @native "apps/hob_native/test/e2e/hob/native"
  @linux_groups [
    {"rich_text",
     Enum.map(
       ~w(rich_text rich_transcript composer_transcript virtual_collection),
       &"#{@native}/#{&1}_test.exs"
     )},
    {"text", Enum.map(~w(text_surface text_style_run), &"#{@native}/#{&1}_test.exs")},
    {"overlays",
     Enum.map(~w(overlay multi_window_topology covered_window), &"#{@native}/#{&1}_test.exs")},
    {"windows", ["apps/hob_native/test/e2e/hob/windows"]},
    {"remote", ["apps/hob_native/test/e2e/hob/remote"]},
    {"tooling", ["apps/hob_dev/test/e2e"]},
    {"controls", :rest}
  ]

  # The E2E tests that run on Windows, against real Windows windows (no desktop driver).
  @windows_paths ~w(apps/hob_dev/test/e2e/os_a11y_e2e_test.exs)

  @impl Mix.Task
  def run(args) do
    case :os.type() do
      {:unix, :darwin} -> prepare_macos!()
      {:unix, _name} -> prepare_linux!()
      {:win32, _name} -> :ok
      platform -> Mix.raise("local desktop E2E is unsupported on #{inspect(platform)}")
    end

    case OptionParser.parse!(args, strict: [group: :keep]) do
      {[], args} -> run_tests!(args)
      {groups, []} -> groups |> Keyword.get_values(:group) |> run_linux_groups!()
      _both -> Mix.raise("give either groups or files")
    end
  end

  defp prepare_macos! do
    ensure_executable!("swift")

    ensure_macos_permission!(
      "Accessibility",
      "import ApplicationServices; print(AXIsProcessTrusted())"
    )

    ensure_macos_permission!(
      "Screen Recording",
      "import CoreGraphics; print(CGPreflightScreenCaptureAccess())"
    )

    run!("swift", ["build", "--package-path", @macos_driver, "-c", "release"])
  end

  defp prepare_linux! do
    Enum.each(["xvfb-run", "dbus-run-session", "xdotool"], &ensure_executable!/1)
  end

  defp run_tests!([]) do
    case :os.type() do
      {:unix, :darwin} ->
        paths = ["apps/hob_native/test/e2e", "apps/hob_dev/test/e2e"]
        run!("mix", test_command(paths), e2e_env())

      {:unix, _name} ->
        run_linux_groups!(Enum.map(@linux_groups, &elem(&1, 0)))

      {:win32, _name} ->
        run!("mix", test_command(@windows_paths), e2e_env())
    end
  end

  defp run_tests!(test_args) do
    command = test_command(test_args)

    case :os.type() do
      {:unix, :darwin} -> run!("mix", command, e2e_env())
      {:unix, _name} -> run_linux_tests!(command)
      {:win32, _name} -> run!("mix", command, e2e_env())
    end
  end

  defp run_linux_groups!(names) do
    failures =
      Enum.count(names, fn name ->
        Mix.shell().info("Native E2E: #{name}")
        run_linux_tests(test_command(group_paths!(name)), name) != 0
      end)

    if failures > 0, do: Mix.raise("#{failures} native E2E groups failed")
  end

  defp group_paths!(name) do
    case List.keyfind(@linux_groups, name, 0) do
      {_name, :rest} ->
        named = for {_name, paths} when is_list(paths) <- @linux_groups, path <- paths, do: path
        Path.wildcard("#{@native}/**/*_test.exs") -- named

      {_name, paths} ->
        paths

      nil ->
        names = Enum.map_join(@linux_groups, ", ", &elem(&1, 0))
        Mix.raise("there is no E2E group #{inspect(name)}, only #{names}")
    end
  end

  defp run_linux_tests!(command) do
    if run_linux_tests(command) != 0, do: Mix.raise("native E2E tests failed")
  end

  defp run_linux_tests(command, name \\ "files") do
    args = ["-a", "dbus-run-session", "--"] ++ recorded(["mix" | command], name)
    run("xvfb-run", args, linux_env())
  end

  # `command` with a video of the screen beside it. A picture a second would miss what a test did.
  defp recorded(command, name) do
    case System.get_env("HOB_E2E_VIDEO") do
      nil ->
        command

      dir ->
        ensure_executable!("ffmpeg")
        File.mkdir_p!(dir)

        script = """
        ffmpeg -nostdin -loglevel error -f x11grab -framerate 5 -i "$DISPLAY" \\
          -vf "drawtext=text='%{localtime}':x=w-tw-4:y=h-th-4:box=1" \\
          -c:v libx264 -preset ultrafast -crf 30 -threads 1 -pix_fmt yuv420p "$0" &
        video=$!
        "$@"
        status=$?
        kill -INT $video
        wait $video
        exit $status
        """

        ["sh", "-c", script, Path.join(dir, "#{name}.mp4") | command]
    end
  end

  defp test_command(paths), do: ["test", "--only", "e2e" | paths]
  defp e2e_env, do: [{"MIX_ENV", "e2e"}]

  defp linux_env do
    [
      {"MIX_ENV", "e2e"},
      {"RUST_FONTCONFIG_DLOPEN", "1"},
      {"LIBGL_ALWAYS_SOFTWARE", "1"},
      {"GALLIUM_DRIVER", "llvmpipe"}
    ] ++ lavapipe_vulkan_env()
  end

  # Lavapipe for Vulkan too, not only GL: GPUI renders with Vulkan, and on a machine with a
  # GPU the loader picks the hardware ICD even under Xvfb. NVIDIA's crashes in its exit
  # handlers while GPUI's thread still renders, so `mix test` died with SIGSEGV/SIGABRT after
  # every test passed and the task reported failure.
  defp lavapipe_vulkan_env do
    case Path.wildcard("/usr/share/vulkan/icd.d/lvp_icd*.json") do
      [icd | _] -> [{"VK_DRIVER_FILES", icd}, {"VK_ICD_FILENAMES", icd}]
      [] -> []
    end
  end

  defp ensure_macos_permission!(name, expression) do
    case System.cmd("swift", ["-e", expression], stderr_to_stdout: true) do
      {"true\n", 0} -> :ok
      {output, _status} -> Mix.raise("#{name} permission is required for local E2E: #{output}")
    end
  end

  defp ensure_executable!(name) do
    if System.find_executable(name),
      do: :ok,
      else: Mix.raise("#{name} is required for local desktop E2E")
  end

  defp run!(executable, args, env \\ []) do
    if run(executable, args, env) != 0,
      do: Mix.raise("#{executable} #{Enum.join(args, " ")} failed")
  end

  defp run(executable, args, env) do
    {_output, status} =
      System.cmd(executable, args,
        into: IO.stream(),
        stderr_to_stdout: true,
        env: env
      )

    status
  end
end
