defmodule Hob.Plugin.SelfTestTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Hob.Plugin.SelfTest

  defmodule Answers do
    def run(%{platform: platform}) when platform in [:linux, :macos, :windows] do
      case :persistent_term.get(__MODULE__) do
        answer when is_function(answer) -> answer.()
        answer -> answer
      end
    end
  end

  defp run(answer, timeout \\ 5_000) do
    :persistent_term.put(Answers, answer)
    SelfTest.run(%{selftest: Answers}, timeout)
  end

  test "the answers of the contract come back as they are" do
    for answer <- [
          :pass,
          {:fail, "no"},
          {:skip, "no keyring"},
          {:skip, :needs_user},
          {:skip, :needs_hardware}
        ] do
      assert run(answer) == answer
    end

    assert {:skip, "the plugin has no self-test"} = SelfTest.run(%{selftest: nil})
  end

  test "an answer outside the contract, a crash and a missing test are failures" do
    assert {:fail, "answered :ok, which" <> _rest} = run(:ok)
    assert {:fail, "answered {:skip, :lazy}, which" <> _rest} = run({:skip, :lazy})

    capture_log(fn ->
      assert {:fail, crash} = run(fn -> raise "broken" end)
      assert crash =~ "(RuntimeError) broken"
      assert {:fail, missing} = SelfTest.run(%{selftest: HobSample.Missing})
      assert missing =~ "HobSample.Missing.run/1 is undefined"
    end)
  end

  test "a test that hangs is stopped and fails" do
    test = self()

    hang = fn ->
      send(test, {:hanging, self()})
      Process.sleep(:infinity)
    end

    assert run(hang, 50) == {:fail, "didn't finish within 50 ms"}
    assert_received {:hanging, pid}
    ref = Process.monitor(pid)
    assert_receive {:DOWN, ^ref, :process, ^pid, _reason}
  end
end
