defmodule Hob.Codegen.Native.SourcesTest do
  use ExUnit.Case, async: true

  alias Hob.Maintainer.Paths

  # After a change of branch `_build` has the other branch's modules. With one of those the generator dropped a
  # word of the styles, and said nothing. In a VM of its own, as this one has loaded much more.
  test "the generator asks no module of hob as it was last compiled" do
    script = """
    Mix.Task.run("rustq.gen", ["--check"])

    compiled =
      for {module, file} <- :code.all_loaded(),
          is_list(file),
          List.to_string(file) =~ ~r{_build/[^/]+/lib/hob},
          do: module

    IO.puts("COMPILED " <> inspect(compiled))
    """

    {output, 0} =
      System.cmd(
        System.find_executable("mix"),
        ["run", "--no-compile", "--no-start", "-e", script],
        cd: Paths.root(),
        stderr_to_stdout: true
      )

    assert [_all, compiled] = Regex.run(~r/^COMPILED (.*)$/m, output)
    assert compiled == "[]", "add the files of #{compiled} to rustq.exs"
  end
end
