# hob is also compiled as a dependency, for the tests of the other apps, where Ecto may be missing.
if Code.ensure_loaded?(Ecto.Repo) do
  defmodule Hob.TestSupport.TestRepo do
    @moduledoc false

    # As a generated app has it. `HOB_HOME` says where its database is.
    use Ecto.Repo, otp_app: :hob, adapter: Ecto.Adapters.SQLite3

    @impl Ecto.Repo
    def init(_type, config), do: {:ok, Hob.Storage.repo_config(__MODULE__, config)}
  end
end
