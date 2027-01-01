defmodule Hob.DevServer.WindowsE2ETest do
  # The MCP server and `mix hob.smoke` on an app of `Hob.Window`s: the example with two windows, one
  # of which never stands still.
  use ExUnit.Case, async: false

  alias Hob.DevServer.{Launcher, MCP, Targets}

  @moduletag :e2e
  @moduletag :capture_log
  @moduletag timeout: 900_000
  @moduletag :tmp_dir

  @root Path.expand("../../../..", __DIR__)
  @command "mix run apps/hob/examples/two_windows/run.exs"

  setup do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Quiet)
    on_exit(fn -> Mix.shell(shell) end)
  end

  test "an agent drives it over MCP, and the flow it recorded replays", %{tmp_dir: tmp} do
    launcher = Targets.start_launcher()

    assert {:ok, %{status: :running}} =
             Launcher.launch(%{
               "command" => @command,
               "cwd" => @root,
               "env" => %{"RUST_FONTCONFIG_DLOPEN" => "1"},
               "headless" => true,
               "name" => "two",
               "timeout" => 600_000
             })

    trace = Path.join(tmp, "trace")
    text = %{"role" => "textbox", "name" => "Text"}

    assert %{"dir" => ^trace} = tool!("trace_start", %{"path" => trace, "name" => "writing"})
    assert %{"found" => [_field]} = writing!("wait_for", %{"query" => text})
    assert %{"effect" => effect} = writing!("fill", %{"target" => text, "text" => "Grace"})
    assert "text" in effect["assigns_changed"]

    handled = %{"target" => "handled", "text" => "Handled: 5 characters"}
    assert %{"pass" => true} = writing!("expect", handled)
    assert %{"text" => "Grace"} = writing!("assigns", %{})
    assert %{"snapshot" => snapshot} = tool!("aria_snapshot", %{"window" => "busy"})
    assert snapshot =~ "Messages handled"
    assert %{"failed" => 0, "flow" => flow} = tool!("trace_stop", %{})
    Launcher.stop("two")
    # The task starts its own.
    Supervisor.stop(launcher)

    assert :ok =
             Mix.Tasks.Hob.Smoke.run([
               flow,
               "--headless",
               "--command",
               @command,
               "--cwd",
               @root,
               "--env",
               "RUST_FONTCONFIG_DLOPEN=1",
               "--timeout",
               "600000",
               "--artifacts-dir",
               Path.join(tmp, "smoke")
             ])
  end

  defp writing!(name, arguments), do: tool!(name, Map.put(arguments, "window", "writing"))

  defp tool!(name, arguments) do
    reply =
      MCP.handle(%{
        "jsonrpc" => "2.0",
        "id" => System.unique_integer([:positive]),
        "method" => "tools/call",
        "params" => %{"name" => name, "arguments" => Map.put(arguments, "app", "two")}
      })

    assert %{"result" => %{"isError" => false, "content" => [%{"text" => text} | _]}} = reply
    JSON.decode!(text)
  end
end
