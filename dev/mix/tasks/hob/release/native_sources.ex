defmodule Mix.Tasks.Hob.Release.NativeSources do
  @moduledoc """
  Prints the digest of hob_native's native sources
  (`Hob.Native.Precompiled.sources_digest/1`); with `--write`, writes it to
  `apps/hob_native/native-sources.sha256`, beside the checksum manifest.

  The precompiled-NIF workflow publishes the file with a release's checksums, and
  `Hob.Native.NIF` loads a precompiled artifact only for the sources it names.
  """

  use Mix.Task

  @shortdoc "Prints or writes the digest of the native sources"
  @switches [write: :boolean]

  @impl Mix.Task
  def run(args) do
    {options, []} = OptionParser.parse!(args, strict: @switches)
    root = Hob.Maintainer.Paths.app(:hob_native)
    digest = Hob.Native.Precompiled.sources_digest(root)

    if options[:write] do
      File.write!(Path.join(root, Hob.Native.Precompiled.sources_file()), digest <> "\n")
    else
      Mix.shell().info(digest)
    end
  end
end
