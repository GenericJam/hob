defmodule Hob.Dev.LongNamesTest do
  use ExUnit.Case, async: true

  alias Hob.Dev.{PowerShell, Reload}

  test "each path gets the long name on its line; one without keeps no entry" do
    paths = ["C:/Users/RUNNER~1/a.exs", "C:/Users/RUNNER~1/gone.exs", "C:/PROGRA~1/b.exs"]
    output = "C:\\Users\\runneradmin\\a.exs\r\n\r\nC:\\Program Files\\b.exs\r\n"

    assert Reload.long_names(paths, output) == %{
             "C:/Users/RUNNER~1/a.exs" => Path.expand("C:\\Users\\runneradmin\\a.exs"),
             "C:/PROGRA~1/b.exs" => Path.expand("C:\\Program Files\\b.exs")
           }
  end

  test "output cut short names only the paths it reached" do
    assert Reload.long_names(["C:/A~1/x", "C:/B~1/y"], "C:\\Alpha\\x\n") ==
             %{"C:/A~1/x" => Path.expand("C:\\Alpha\\x")}
  end

  @tag :tmp_dir
  @tag skip: not match?({:win32, _}, :os.type()) && "PowerShell runs on Windows"
  test "a PowerShell run that outlives its time is ended, and is an error", %{tmp_dir: tmp} do
    pid_file = Path.join(tmp, "pid")
    script = "$PID | Set-Content -LiteralPath $env:HOB_PID_FILE; Start-Sleep -Seconds 90"

    # Long enough for PowerShell to start and write its process id, which took over 5 s on a busy
    # machine; far short of 90 s.
    assert PowerShell.run(script, [{"HOB_PID_FILE", pid_file}], 20_000) == :error

    os_pid = pid_file |> File.read!() |> String.trim()
    {tasks, 0} = System.cmd("tasklist", ["/FI", "PID eq #{os_pid}", "/FO", "CSV", "/NH"])
    refute tasks =~ ~s("#{os_pid}")
  end

  @tag skip: not match?({:win32, _}, :os.type()) && "PowerShell runs on Windows"
  test "PowerShell output and a failing exit" do
    assert {:ok, "a\r\nb\r\n"} =
             PowerShell.run("Write-Output a; Write-Output $env:HOB_X", [{"HOB_X", "b"}], 25_000)

    assert PowerShell.run("exit 3", [], 25_000) == :error
  end
end
