defmodule Hob.Codegen.Native.SourcesTest do
  use ExUnit.Case, async: true

  alias Hob.Maintainer.Paths

  @moduletag :tmp_dir
  @moduletag timeout: 120_000

  # After a change of branch `_build` has the other branch's modules. With one of those the generator dropped a
  # word of the styles, and said nothing. Without hob's builds it can only read the sources that `rustq.exs`
  # names, and in an order in which each has what it needs.
  test "the generator needs nothing of hob that was compiled before", %{tmp_dir: tmp_dir} do
    script = Path.join(tmp_dir, "without_hobs_builds.exs")

    File.write!(script, """
    for app <- Path.wildcard("apps/*") do
      build = Path.join([Mix.Project.build_path(), "lib", Path.basename(app), "ebin"])
      true = Code.delete_path(build)
    end

    Mix.Task.run("rustq.gen", ["--check"])
    """)

    {output, status} =
      System.cmd(System.find_executable("mix"), ["run", "--no-compile", "--no-start", script],
        cd: Paths.root(),
        env: [{"MIX_ENV", to_string(Mix.env())}],
        stderr_to_stdout: true
      )

    assert status == 0, "is a file of hob missing in rustq.exs, or too late there?\n" <> output
  end
end
