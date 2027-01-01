defmodule Hob.Window.FinishingWriteTest do
  # The repo's config and HOB_HOME are the whole VM's.
  use Hob.Test, async: false

  alias Hob.TestSupport.TestRepo
  alias Hob.Windows

  @moduletag :tmp_dir

  defmodule Note do
    use Hob.Window

    @impl Hob.Window
    def render(_assigns),
      do: ~HOB|<Hob.UI.button id="delete" label="Delete" on_click={:delete} />|

    @impl Hob.Window
    def handle_info({:click, :delete, _info}, socket) do
      test = socket.assigns.test

      delete = fn ->
        send(test, {:began, self()})
        receive do: (:go -> TestRepo.query!("DELETE FROM notes", [], log: false))
      end

      {:noreply, socket |> start_async(:delete, delete, on_close: :finish) |> close_window(:self)}
    end

    @impl Hob.Window
    def handle_async(_name, _outcome, socket), do: {:noreply, socket}
  end

  test "a note is deleted though its window closes and the app quits", %{tmp_dir: tmp_dir} do
    System.put_env("HOB_HOME", tmp_dir)
    on_exit(fn -> System.delete_env("HOB_HOME") end)

    # As in an app: the repo stops after the windows, and the app when they have quit.
    test = self()
    quit = fn -> send(test, {:stopped, Supervisor.stop(:a_notes_app)}) end

    {:ok, app} =
      Supervisor.start_link([TestRepo, {Windows, native: Hob.Test.Native, on_quit: quit}],
        strategy: :one_for_one,
        name: :a_notes_app
      )

    query = &TestRepo.query!(&1, [], log: false)
    query.("CREATE TABLE notes (text TEXT)")
    query.("INSERT INTO notes VALUES ('old')")

    windows = for {Windows, pid, _type, _modules} <- Supervisor.which_children(app), do: pid
    window = open_window!(Note, %{test: self()}, in: hd(windows))
    send_view(window, {:click, :delete, %{modifiers: []}})
    assert_receive {:began, task}, 5_000
    Windows.quit(hd(windows))
    assert Windows.list(hd(windows)) == []
    refute_received {:stopped, _ok}

    send(task, :go)
    assert_receive {:stopped, :ok}, 10_000
    start_supervised!(TestRepo)
    assert query.("SELECT * FROM notes").rows == []
  end
end
