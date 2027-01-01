defmodule Hob.TestSupport.Desktop.OwnVM do
  @moduledoc "Runs a script with the app's code in a VM of its own: for what a VM does only once."

  @doc "What `script` printed. Raises if the VM doesn't end by itself with status 0."
  @spec run!(String.t(), [{String.t(), String.t()}]) :: String.t()
  def run!(script, env \\ []) do
    code_path = for path <- :code.get_path(), do: ["-pa", to_string(path)]
    args = List.flatten(code_path) ++ ["-e", script]
    elixir = System.find_executable("elixir")

    case System.cmd(elixir, args, env: env, stderr_to_stdout: true) do
      {output, 0} -> output
      {output, status} -> raise "the VM ended with status #{status}: #{output}"
    end
  end
end
