defmodule Mix.Tasks.Hob.Notices do
  use Mix.Task

  @shortdoc "Makes or checks THIRD_PARTY_NOTICES.md"

  @moduledoc """
  Makes `apps/hob_native/priv/THIRD_PARTY_NOTICES.md`: the licences of everything in the
  native library and the packages an app ships.

      mix hob.notices
      mix hob.notices --check
      mix hob.notices --check --full

  Making it runs Cargo, which fetches the sources of crates it doesn't have, those for other
  systems too. With `HOB_SKIP_NATIVE=1` it doesn't build the native library first. It stops
  at a licence hob doesn't accept and at a missing text; `by_hand.ex`, in
  `dev/hob/maintainer/notices`, is where such cases are decided.

  `--check` needs neither Cargo nor the network. It fails if the file was edited, or if a
  lockfile, a manifest, a vendored licence or the tool itself has changed since it was made.
  `--check --full` makes the file again, without writing it, and compares.
  """

  alias Hob.Maintainer.Notices

  @impl Mix.Task
  def run(args) do
    {options, []} = OptionParser.parse!(args, strict: [check: :boolean, full: :boolean])

    if options[:check],
      do: check!(options),
      else: Mix.Generator.create_file(Notices.path(), Notices.generate!(), force: true)
  end

  defp check!(options) do
    problem =
      case File.read(Notices.path()) do
        {:ok, contents} ->
          Notices.problem(contents, Notices.inputs()) ||
            if(options[:full] && Notices.generate!() != contents,
              do: "isn't what the sources give"
            )

        {:error, reason} ->
          "can't be read (#{reason})"
      end

    if problem,
      do: Mix.raise("#{Path.relative_to_cwd(Notices.path())} #{problem}; run mix hob.notices")
  end
end
