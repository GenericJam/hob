# hob is also compiled as a dependency, for the tests of the other apps, where Ecto may be missing.
defmodule Hob.TestSupport.EctoThere do
  @moduledoc false

  # The apps share one build. Mix asks this, and compiles the file again when the answer is another.
  @there Code.ensure_loaded?(Ecto.Repo)

  @doc false
  @spec __mix_recompile__?() :: boolean()
  def __mix_recompile__?, do: Code.ensure_loaded?(Ecto.Repo) != @there
end

if Code.ensure_loaded?(Ecto.Repo) do
  defmodule Hob.TestSupport.TestRepo do
    @moduledoc false

    # As a generated app has it. `HOB_HOME` says where its database is.
    use Ecto.Repo, otp_app: :hob, adapter: Ecto.Adapters.SQLite3

    @impl Ecto.Repo
    def init(_type, config), do: {:ok, Hob.Storage.repo_config(__MODULE__, config)}
  end
end
