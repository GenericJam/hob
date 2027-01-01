defmodule Mix.Tasks.Hob.Test.Codegen do
  @moduledoc "Runs the tests in `test/`, which belong to no app: the RustQ generator's and the maintainer tools'."
  use Mix.Task

  @shortdoc "Runs the generator and maintainer tool tests"

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("rustq.gen")
    Mix.Task.run("compile")
    Code.require_file("test/test_helper.exs")
    # A `mix test --only native` before this one, in the same VM, leaves its filters behind.
    ExUnit.configure(include: [], exclude: [])

    "test/**/*_test.exs"
    |> Path.wildcard()
    |> Enum.each(&Code.require_file/1)

    case ExUnit.run() do
      %{failures: 0, total: total, excluded: excluded} when total > excluded -> :ok
      results -> Mix.raise("codegen tests failed, or none ran: #{inspect(results)}")
    end
  end
end
