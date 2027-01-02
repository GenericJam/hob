defmodule Mix.Tasks.Hob.Controls do
  use Mix.Task

  @shortdoc "Makes or checks the guide with all controls"

  @moduledoc """
  Makes `apps/hob/guides/ui/all-controls.md`: every control, each attribute it takes, and the values.

      mix hob.controls
      mix hob.controls --check

  Run it after a change to the schema of a control, or to the first sentence of its documentation.
  `--check` fails if the file isn't what the task would write.
  """

  alias Hob.Maintainer.ControlsPage
  alias Hob.Maintainer.Paths

  @impl Mix.Task
  def run(args) do
    {options, []} = OptionParser.parse!(args, strict: [check: :boolean])
    Mix.Task.run("compile")
    path = Path.join(Paths.root(), ControlsPage.path())

    cond do
      options[:check] != true ->
        Mix.Generator.create_file(path, ControlsPage.generate(), force: true)

      File.read(path) == {:ok, ControlsPage.generate()} ->
        Mix.shell().info("#{ControlsPage.path()} is current")

      true ->
        Mix.raise("#{ControlsPage.path()} isn't what the controls are; run mix hob.controls")
    end
  end
end
