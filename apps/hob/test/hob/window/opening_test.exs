defmodule Hob.Window.OpeningTest do
  # What a window makes of `open_url/3`, `open_file/3` and `show_file/3`. What is refused, and why, is in
  # external_test.exs.
  use Hob.Test, async: true

  import ExUnit.CaptureLog

  alias Hob.Windows

  @moduletag :tmp_dir

  defmodule Opener do
    use Hob.Window

    @impl Hob.Window
    def render(_assigns), do: ~HOB|<text>Opener</text>|

    @impl Hob.Window
    def handle_info({:run, fun}, socket), do: {:noreply, fun.(socket)}

    def handle_info({:open_url, :silent, _answer} = answer, socket)
        when elem(answer, 2) != :ok,
        do: {:noreply, socket}

    def handle_info({kind, tag, answer}, socket)
        when kind in [:open_url, :open_file, :show_file] and tag != :silent do
      send(socket.assigns.test, {:heard, kind, tag, answer})
      {:noreply, socket}
    end
  end

  defp open!(opts \\ []), do: open_window!(Opener, %{test: self()}, opts)
  defp run(window, fun), do: send_view(window, {:run, fun})
  @help "https://example.com/help"

  test "a link, a file and a folder are handed over, and the answer has the tag", %{tmp_dir: dir} do
    file = Path.join(dir, "a.pdf")
    File.write!(file, "%PDF")
    window = open!()

    run(window, fn socket ->
      socket
      |> Hob.Socket.open_url(@help, tag: {:help, 1})
      |> Hob.Socket.open_file(file, tag: :export)
      |> Hob.Socket.show_file(dir, tag: "folder")
    end)

    # The files are looked at beside the window, in any order.
    assert [{:open_url, @help} | files] = opened(window)
    assert Enum.sort(files) == [{:open_file, file}, {:show_file, dir}]
    assert_receive {:heard, :open_url, {:help, 1}, :ok}
    assert_receive {:heard, :open_file, :export, :ok}
    assert_receive {:heard, :show_file, "folder", :ok}
  end

  test "what hob refuses opens nothing, and the answer says why", %{tmp_dir: dir} do
    window = open!()
    gone = Path.join(dir, "gone.pdf")
    run(window, &Hob.Socket.open_url(&1, "file:///etc/passwd", tag: 1))
    run(window, &Hob.Socket.open_file(&1, gone, tag: 2))
    run(window, &Hob.Socket.open_file(&1, dir, tag: 3))
    assert opened(window) == []
    assert_receive {:heard, :open_url, 1, {:error, :scheme_not_allowed}}
    assert_receive {:heard, :open_file, 2, {:error, :not_found}}
    assert_receive {:heard, :open_file, 3, {:error, :folder}}
  end

  test "a test can have the system fail, once", %{tmp_dir: _dir} do
    window = open!()
    fail_open(window, :help, "no browser")
    run(window, &Hob.Socket.open_url(&1, @help, tag: :help))
    assert opened(window) == [{:open_url, @help}]
    assert_receive {:heard, :open_url, :help, {:error, "no browser"}}
    run(window, &Hob.Socket.open_url(&1, @help <> "/2", tag: :help))
    assert_receive {:heard, :open_url, :help, :ok}
  end

  test "an :ok needs no clause", %{tmp_dir: _dir} do
    window = open!()
    run(window, &Hob.Socket.open_url(&1, @help, tag: :silent))
    assert opened(window) == [{:open_url, @help}]
  end

  test "without a tag nobody hears an answer, and a failure goes into the log", %{tmp_dir: dir} do
    for shown? <- [true, false] do
      windows =
        start_supervised!({Windows, native: Hob.Test.Native, dev_warnings: shown?}, id: shown?)

      window = open!(in: windows)
      fail_open(window, nil, "SECRET is missing")
      gone = Path.join(dir, "SECRET.pdf")

      log =
        capture_log(fn ->
          run(window, &Hob.Socket.open_url(&1, @help))
          run(window, &Hob.Socket.open_url(&1, "tel:SECRET"))
          run(window, &Hob.Socket.open_file(&1, gone))
          assert opened(window) == [{:open_url, @help}]
        end)

      # Of this window only: the log has what tests beside this one write too.
      assert length(String.split(log, "window #{inspect(Opener)}: open_")) == 4
      assert log =~ "open_url/3 did not open"
      assert log =~ "scheme_not_allowed"
      assert log =~ "not_found"
      assert log =~ ~s(schemes: ["tel"]) == shown?
      assert log =~ "SECRET.pdf" == shown?
      assert log =~ "tel:SECRET" == shown?
      assert log =~ "SECRET is missing" == shown?
      refute_received {:heard, _kind, _tag, _answer}
    end
  end

  test "the same asked for twice at once opens once, and another beside it", %{tmp_dir: dir} do
    window = open!()
    file = Path.join(dir, "a.pdf")
    File.write!(file, "%PDF")

    for _ <- 1..3 do
      run(window, &Hob.Socket.open_url(&1, @help, tag: :help))
      run(window, &Hob.Socket.open_file(&1, file, tag: :file))
      run(window, &Hob.Socket.show_file(&1, file, tag: :show))
    end

    run(window, &Hob.Socket.open_url(&1, @help <> "#more", tag: :more))
    opened = opened(window)
    assert length(opened) == 4
    assert Enum.uniq(opened) == opened
    for tag <- [:help, :file, :show, :more], do: assert_receive({:heard, _kind, ^tag, :ok})
    refute_received {:heard, _kind, _tag, _answer}
  end

  test "after a second it opens again", %{tmp_dir: _dir} do
    window = open!()
    run(window, &Hob.Socket.open_url(&1, @help))
    Process.sleep(1_050)
    run(window, &Hob.Socket.open_url(&1, @help))
    assert opened(window) == [{:open_url, @help}, {:open_url, @help}]
  end

  test "a callback that closes the window opens the file first", %{tmp_dir: dir} do
    file = Path.join(dir, "a.pdf")
    File.write!(file, "%PDF")
    windows = start_supervised!({Windows, native: Hob.Test.Native})
    :ok = Windows.observe(windows, self())
    window = open!(in: windows)

    run(window, fn socket ->
      socket |> Hob.Socket.open_file(file) |> Hob.Socket.close_window()
    end)

    assert_receive {:hob_window, _id, _pid, {:opened, :open_file, ^file}}
  end

  test "a path that isn't a full one, and wrong options, raise in the callback", %{tmp_dir: _dir} do
    socket = Hob.Socket.new(Opener)

    for {message, fun} <- [
          {~r/full path/, &Hob.Socket.open_file(&1, "a.pdf")},
          {~r/full path/, &Hob.Socket.show_file(&1, "/a\0b")},
          {~r/:schemes/, &Hob.Socket.open_url(&1, @help, schemes: ["file"])},
          {~r/:schemes/, &Hob.Socket.open_url(&1, @help, schemes: ["TEL:"])},
          {~r/:programs/, &Hob.Socket.open_file(&1, "/a", programs: :yes)},
          {~r/unknown options/, &Hob.Socket.open_file(&1, "/a", schemes: ["tel"])}
        ] do
      assert_raise ArgumentError, message, fn -> fun.(socket) end
    end
  end
end
