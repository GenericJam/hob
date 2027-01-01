defmodule Hob.Windows.StreamsE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import ExUnit.CaptureLog
  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Windows

  @red {255, 0, 0}
  @green {0, 255, 0}
  @blue {0, 0, 255}
  @white {255, 255, 255}

  defmodule Viewer do
    @moduledoc "Shows the stream `:stream`, and tells `:test` each time it renders."
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      send(assigns.test, {:rendered, self()})

      ~HOB"""
      <div class="flex w-full h-full bg-white">
        <img raster={Hob.ResourceRef.new(assigns.stream, :raster)} class="w-[100px] h-[100px]" />
      </div>
      """
    end
  end

  test "every window draws the latest frame of any process, and renders nothing for it",
       %{windows: windows} do
    {:ok, camera} = Hob.Stream.open(:camera, format: :bgra, width: 4, height: 4)
    assert Hob.Stream.ref(camera) == Hob.ResourceRef.new("camera", :raster)
    one = view(windows, :one, "camera")
    two = view(windows, :two, "camera")
    assert pixel(one, {50.0, 50.0}) == @white
    flush_renders()

    for color <- [@red, @green, @blue] do
      seq = Task.await(Task.async(fn -> push(camera, color) end))
      assert :ok = Hob.Stream.await_presented(camera, seq)
      assert eventually(fn -> pixel(one, {50.0, 50.0}) == color end)
      assert eventually(fn -> pixel(two, {50.0, 50.0}) == color end)
    end

    refute_received {:rendered, _pid}
    assert {:ok, %{pushed: 3, presented: 3, dropped: 0, failed: 0}} = Hob.Stream.stats(camera)
  end

  test "a frame that is too large is refused and told once, and the stream goes on",
       %{windows: windows} do
    {:ok, camera} = Hob.Stream.open("camera", format: :bgra, width: 4, height: 4)
    id = view(windows, :large, "camera")
    # A JPEG of 16384 x 16384, as far as its header goes.
    jpeg = <<0xFF, 0xD8, 0xFF, 0xC0, 17::16, 8, 16_384::16, 16_384::16, 3, 0::72>>

    log =
      capture_log(fn ->
        for _frame <- 1..3 do
          assert {:error, :too_large} = Hob.Stream.push(camera, jpeg, format: :jpeg)
        end

        raw = [format: :nv12, width: 16_384, height: 8_192]
        assert {:error, :too_large} = Hob.Stream.push(camera, <<0>>, raw)
      end)

    assert [_before, once] = String.split(log, "stream \"camera\" refused a frame")
    assert once =~ "16384x16384 pixels takes 1024 MiB; the most is 256 MiB"
    assert :ok = Hob.Stream.await_presented(camera, push(camera, @red))
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @red end)
  end

  test "an open that is refused leaves the stream that has the name alone" do
    {:ok, camera} = Hob.Stream.open("camera", format: :bgra, width: 4, height: 4)
    {owner, monitor} = spawn_monitor(fn -> :ok end)
    assert_receive {:DOWN, ^monitor, :process, ^owner, :normal}
    assert {:error, :owner_is_dead} = Hob.Stream.open("camera", owner: owner)
    assert {:ok, _seq} = Hob.Stream.push(camera, :binary.copy(<<0>>, 64))

    for name <- ["cam\0x", "", <<255>>],
        do: assert_raise(ArgumentError, ~r/a stream's name/, fn -> Hob.Stream.open(name) end)

    assert_raise ArgumentError, ~r/owner:/, fn -> Hob.Stream.open("other", owner: :nobody) end
  end

  test "a stream goes on while a window that shows it is restarted", %{windows: windows} do
    {:ok, camera} = Hob.Stream.open("camera", format: :bgra, width: 4, height: 4)
    id = view(windows, :crash, "camera")
    pid = Windows.whereis(windows, :crash)
    push(camera, @red)
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @red end)

    flush_renders()
    Process.exit(pid, :kill)
    assert_receive {:rendered, next} when next != pid, 5_000
    seq = push(camera, @green)
    assert :ok = Hob.Stream.await_presented(camera, seq)
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @green end)
  end

  test "a stream ends with the process that opened it, and the next one's takes its name",
       %{windows: windows} do
    log =
      capture_log(fn ->
        {producer, _camera} = producer(@red)
        id = view(windows, :next, "camera")
        assert eventually(fn -> pixel(id, {50.0, 50.0}) == @red end)

        Process.exit(producer, :kill)

        assert eventually(fn ->
                 match?({grey, grey, grey} when grey < 255, pixel(id, {50.0, 50.0}))
               end)

        producer(@green)
        assert eventually(fn -> pixel(id, {50.0, 50.0}) == @green end)
      end)

    assert [_before, _after] = String.split(log, "no stream is called \"camera\"")
  end

  test "a stream outlives its handle, and one with its name replaces it", %{windows: windows} do
    test = self()

    # Its owner is this process, which never had the handle.
    Task.await(
      Task.async(fn ->
        {:ok, camera} =
          Hob.Stream.open("camera", owner: test, format: :bgra, width: 4, height: 4)

        push(camera, @blue)
      end)
    )

    for pid <- Process.list(), do: :erlang.garbage_collect(pid)
    id = view(windows, :kept, "camera")
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @blue end)

    {:ok, first} = Hob.Stream.open("camera", format: :bgra, width: 4, height: 4)
    {:ok, second} = Hob.Stream.open("camera", format: :bgra, width: 4, height: 4)
    assert {:error, :closed} = Hob.Stream.push(first, frame(@red))
    push(second, @green)
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @green end)
    # The old handle has nothing left to close.
    assert :ok = Hob.Stream.close(first)
    push(second, @red)
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @red end)
    assert :ok = Hob.Stream.close(second)
  end

  test "what an outside program draws is shown", %{windows: windows} do
    script = Path.join(System.tmp_dir!(), "hob_red_#{System.unique_integer([:positive])}.py")
    on_exit(fn -> File.rm(script) end)

    File.write!(script, """
    import hob_surface
    surface = hob_surface.connect(label="Red square", state="A plain red square")
    for event in surface.events():
        if event["type"] == "draw":
            surface.show(b"\\xff\\x00\\x00\\xff" * (surface.width * surface.height))
    """)

    {:ok, stream} = Hob.Stream.open("plot")
    to = &Hob.Stream.push(stream, &1, &2)
    {:ok, surface} = Hob.Surface.Program.start_link(script: script, label: "Red", to: to)
    Hob.Surface.Program.tell(surface, {:resize, Hob.Surface.geometry(100, 100)})
    id = view(windows, :plot, "plot")
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @red end)
    assert %{label: "Red square"} = Hob.Surface.Program.describe(surface)
    GenServer.stop(surface)
  end

  test "an owner that is dead is refused" do
    pid = spawn(fn -> :ok end)
    monitor = Process.monitor(pid)
    assert_receive {:DOWN, ^monitor, :process, ^pid, _reason}
    assert {:error, :owner_is_dead} = Hob.Stream.open("camera", owner: pid)
    assert {:error, {:invalid_frame, [fps: 60]}} = Hob.Stream.open("camera", fps: 60)
  end

  defp view(windows, name, stream) do
    {:ok, id, _pid} = open(windows, name, Viewer, %{stream: stream})
    id
  end

  # A process that opens the stream, pushes a frame and stays.
  defp producer(color) do
    test = self()

    pid =
      spawn(fn ->
        {:ok, camera} = Hob.Stream.open("camera", format: :bgra, width: 4, height: 4)
        push(camera, color)
        send(test, {:streaming, self(), camera})
        Process.sleep(:infinity)
      end)

    assert_receive {:streaming, ^pid, camera}
    {pid, camera}
  end

  defp push(camera, color) do
    {:ok, seq} = Hob.Stream.push(camera, frame(color))
    seq
  end

  defp frame({red, green, blue}), do: :binary.copy(<<blue, green, red, 255>>, 16)

  defp flush_renders do
    receive do
      {:rendered, _pid} -> flush_renders()
    after
      100 -> :ok
    end
  end
end
