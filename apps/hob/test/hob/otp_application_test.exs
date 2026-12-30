defmodule Hob.OTPApplicationTest do
  # Hob.Settings is the whole VM's, and other tests stop it for a while.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  # Most apps on hob today have no database. For them this is one process that waits.
  test "hob starts the settings process, which says and does nothing until it is asked" do
    log =
      capture_log(fn ->
        :ok = Supervisor.terminate_child(Hob.Supervisor, Hob.Settings)
        {:ok, pid} = Supervisor.restart_child(Hob.Supervisor, Hob.Settings)

        assert Process.whereis(Hob.Settings) == pid
        assert %{retry: nil, round: nil} = :sys.get_state(pid)
      end)

    assert log == ""
  end

  test "a :repo that is no module is named when hob starts" do
    on_exit(fn -> Application.delete_env(:hob, :repo) end)
    Application.put_env(:hob, :repo, "Notes.Repo")

    assert Hob.OTPApplication.start(:normal, []) ==
             {:error, ~s(config :hob, :repo must be a module, got "Notes.Repo")}
  end
end
