defmodule Hob.Plugin.SelfTest do
  @moduledoc """
  A plugin's own proof that it works on this machine, named by `selftest:` in its manifest.

  The contract is mob's. The test must get a real answer from the plugin's native code, or from
  its real API if it has none: a module that loads proves nothing. It leaves the machine as it
  found it. It doesn't need to rescue anything, because a crash is a failure here:
  `{:ok, _} = MyPlugin.status()` is a fine assertion.
  """

  alias Hob.Plugin.Manifest

  @type context :: %{platform: :linux | :macos | :windows}

  @typedoc """
  `:fail` comes with a sentence for the person reading the report. `:skip` means the test can't
  run here and says nothing about the plugin: `:needs_hardware`, `:needs_user` (a person has to
  answer a dialog), or a text saying what is missing.
  """
  @type result ::
          :pass | {:fail, String.t()} | {:skip, :needs_hardware | :needs_user | String.t()}

  @doc "Proves that the plugin works on this machine, or says why that can't be checked."
  @callback run(context()) :: result()

  @doc """
  Runs a plugin's self-test in a process of its own, and stops it after `timeout` milliseconds.

  A crash, a timeout and an answer outside `t:result/0` are all failures.
  """
  @spec run(Manifest.t(), timeout()) :: result()
  def run(manifest, timeout \\ 30_000)

  def run(%{selftest: nil}, _timeout), do: {:skip, "the plugin has no self-test"}

  def run(%{selftest: module}, timeout) do
    context = %{platform: platform()}
    {pid, ref} = spawn_monitor(fn -> exit({:self_test, module.run(context)}) end)

    receive do
      {:DOWN, ^ref, :process, ^pid, {:self_test, result}} -> check(result)
      {:DOWN, ^ref, :process, ^pid, reason} -> {:fail, Exception.format_exit(reason)}
    after
      timeout ->
        Process.demonitor(ref, [:flush])
        Process.exit(pid, :kill)
        {:fail, "didn't finish within #{timeout} ms"}
    end
  end

  defp check(:pass), do: :pass
  defp check({:fail, reason} = result) when is_binary(reason), do: result
  defp check({:skip, reason} = result) when is_binary(reason), do: result
  defp check({:skip, reason} = result) when reason in [:needs_hardware, :needs_user], do: result
  defp check(other), do: {:fail, "answered #{inspect(other)}, which isn't a self-test result"}

  defp platform do
    case :os.type() do
      {:win32, _name} -> :windows
      {:unix, :darwin} -> :macos
      {:unix, _name} -> :linux
    end
  end
end
