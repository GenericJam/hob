defmodule GPUI.Maintainer.Command do
  @moduledoc "Runs external commands for maintainer tooling; a failing one fails the Mix task."

  @doc "Runs `command` in `cd`, its output shown as it comes."
  @spec run!(String.t(), [String.t()], [{String.t(), String.t() | nil}], Path.t()) :: :ok
  def run!(command, args, env, cd) do
    {_output, status} =
      System.cmd(command, args,
        cd: cd,
        env: env,
        into: IO.stream(),
        stderr_to_stdout: true
      )

    if status != 0, do: Mix.raise("#{command} #{Enum.join(args, " ")} failed")
    :ok
  end

  @doc "Runs `executable` and returns its output, standard error included."
  @spec output!(Path.t(), [String.t()]) :: String.t()
  def output!(executable, args) do
    case System.cmd(executable, args, stderr_to_stdout: true) do
      {output, 0} ->
        output

      {output, status} ->
        Mix.raise("#{Path.basename(executable)} failed with #{status}:\n#{output}")
    end
  end
end
