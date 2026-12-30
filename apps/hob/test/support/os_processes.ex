defmodule Hob.TestSupport.OSProcesses do
  @moduledoc "Looks at and signals operating system processes, on Linux and macOS."

  import ExUnit.Assertions

  @doc "Whether the process runs. A zombie has ended too; its parent just hasn't asked."
  @spec alive?(pos_integer() | String.t()) :: boolean()
  def alive?(os_pid) do
    {state, _status} = System.cmd("ps", ["-o", "stat=", "-p", "#{os_pid}"])
    state != "" and not String.starts_with?(state, "Z")
  end

  @doc "Waits up to two seconds for the process to end."
  @spec assert_ends(pos_integer() | String.t(), non_neg_integer()) :: :ok
  def assert_ends(os_pid, tries \\ 100) do
    cond do
      not alive?(os_pid) ->
        :ok

      tries == 0 ->
        flunk("process #{os_pid} is still there")

      true ->
        Process.sleep(20)
        assert_ends(os_pid, tries - 1)
    end
  end

  @doc "Waits up to two seconds for the last process of the group to end."
  @spec assert_group_ends(pos_integer(), non_neg_integer()) :: :ok
  def assert_group_ends(group, tries \\ 100) do
    case System.cmd("kill", ["-0", "--", "-#{group}"], stderr_to_stdout: true) do
      {_output, 0} when tries == 0 ->
        flunk("something of the group #{group} is still there")

      {_output, 0} ->
        Process.sleep(20)
        assert_group_ends(group, tries - 1)

      {_no_such_group, _status} ->
        :ok
    end
  end

  @doc "Sends the process a signal; a negative number is a process group."
  @spec signal(integer() | String.t(), String.t()) :: :ok
  def signal(os_pid, signal) do
    {_output, 0} = System.cmd("kill", ["-#{signal}", "--", "#{os_pid}"])
    :ok
  end
end
