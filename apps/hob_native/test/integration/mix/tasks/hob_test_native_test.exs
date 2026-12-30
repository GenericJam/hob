defmodule Mix.Tasks.Hob.Test.NativeTest do
  use ExUnit.Case, async: true

  alias Hob.Maintainer.Paths

  test "started in apps/hob_native, it names the root command instead of compiling" do
    {output, status} =
      System.cmd(
        "mix",
        ["hob.test.native", "test/test/hob/test/native/controls_test.exs", "--trace"],
        cd: Paths.app(:hob_native),
        stderr_to_stdout: true
      )

    assert status != 0
    assert output =~ "mix hob.test.native runs from the repository root"

    assert output =~
             "cd ../.. && mix hob.test.native apps/hob_native/test/test/hob/test/native/controls_test.exs --trace"

    refute output =~ "Compiling"
  end
end
