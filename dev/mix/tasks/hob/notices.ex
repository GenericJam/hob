defmodule Mix.Tasks.Hob.Notices do
  use Mix.Task

  @shortdoc "Generates or checks THIRD_PARTY_NOTICES.md"

  @moduledoc """
  Generates `THIRD_PARTY_NOTICES.md` from `cargo metadata --locked`, vendored
  crates, `gpui-component-assets`, bundled font checks, and Elixir runtime
  dependencies.

      mix hob.notices
      mix hob.notices --check
      mix hob.notices --output path/to/THIRD_PARTY_NOTICES.md
  """

  alias Hob.Maintainer.{Notices, Paths}

  @switches [check: :boolean, output: :string]

  @impl Mix.Task
  def run(args) do
    {opts, rest, invalid} = OptionParser.parse(args, strict: @switches)

    if rest != [] or invalid != [],
      do: Mix.raise("invalid arguments: #{inspect(rest ++ invalid)}")

    output_path = Keyword.get(opts, :output, Path.join(Paths.root(), Notices.default_output()))
    contents = Notices.generate!()

    if opts[:check] do
      Notices.check!(output_path, contents)
      Mix.shell().info("#{output_path} is current")
    else
      Mix.Generator.create_file(output_path, contents, force: true)
    end
  end
end
