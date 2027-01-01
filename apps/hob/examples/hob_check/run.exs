# Run from the repository root with:
#   mix run apps/hob/examples/hob_check/run.exs [results file]

Code.require_file("support/hob_check.exs", __DIR__)

system =
  case :os.type() do
    {:unix, :darwin} -> "macos"
    {:unix, _name} -> "linux"
    {:win32, _name} -> "windows"
  end

steps_file = Path.join(__DIR__, "steps/#{system}.exs")

if not File.exists?(steps_file),
  do: Mix.raise("There are no steps for this system yet. Write them in #{steps_file}.")

{steps, _bindings} = Code.eval_file(steps_file)
results = Path.expand(List.first(System.argv()) || "hob-check-#{system}.txt")
runtime = Examples.HobCheck.Runtime

version = :os.version() |> Tuple.to_list() |> Enum.join(".")
Examples.HobCheck.Results.write(results, "started on", "#{system}, kernel #{version}")

{:ok, _supervisor} =
  Supervisor.start_link(
    [
      {Examples.HobCheck.App,
       name: runtime, args: [steps: steps, results: results, runtime: runtime]},
      {Examples.HobCheck.Clock, runtime: runtime, results: results}
    ],
    strategy: :one_for_one
  )

IO.puts("Hob check is running. The answers go to #{results}. Press Ctrl+C twice to exit.")
Process.sleep(:infinity)
