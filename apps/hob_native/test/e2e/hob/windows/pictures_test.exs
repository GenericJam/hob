defmodule Hob.Windows.PicturesE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import ExUnit.CaptureLog
  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Inspector
  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.Picture
  alias Hob.Raster
  alias Hob.Runtime
  alias Hob.Windows

  @red {255, 0, 0}
  @green {0, 255, 0}
  @white {255, 255, 255}

  defmodule Album do
    @moduledoc "Shows `:page`, 100 points wide, and takes another as a message."
    use Hob.Window

    @impl Hob.Window
    def mount(%{pages: pages, test: test}, socket) do
      # The next process gets the next page, as one that loads it again would.
      send(test, {:mounted, self()})
      {:ok, Hob.Socket.assign(socket, page: Agent.get(pages, & &1), edits: 0)}
    end

    def mount(%{page: page}, socket),
      do: {:ok, Hob.Socket.assign(socket, page: page, edits: 0)}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex w-full h-full bg-white">
        <img raster={assigns.page} label="Page" class="w-[100px] h-[100px]" />
        <text>{assigns.edits}</text>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:page, page}, socket),
      do: {:noreply, Hob.Socket.assign(socket, :page, page)}

    def handle_info(:edit, socket),
      do: {:noreply, Hob.Socket.assign(socket, :edits, socket.assigns.edits + 1)}
  end

  test "a raster is drawn", %{windows: windows} do
    raster = Raster.new(1, 1, <<255, 0, 0, 255>>)
    {:ok, id, _pid} = open(windows, :raster, Album, %{page: raster})
    assert pixel(id, {50.0, 50.0}) == @red
    assert pixel(id, {150.0, 150.0}) == @white
  end

  test "a picture made by a process that has ended is shown by any window, and each goes on with its own",
       %{windows: windows} do
    page = picture(@red)
    {:ok, one, pid} = open(windows, :one, Album, %{page: page})
    {:ok, two, _pid} = open(windows, :two, Album, %{page: page})
    assert pixel(one, {50.0, 50.0}) == @red
    assert pixel(two, {50.0, 50.0}) == @red

    send(pid, {:page, picture(@green)})
    assert eventually(fn -> pixel(one, {50.0, 50.0}) == @green end)
    assert pixel(two, {50.0, 50.0}) == @red
  end

  test "no picture yet is no mistake, and keeps its place", %{windows: windows} do
    log =
      capture_log(fn ->
        {:ok, id, pid} = open(windows, :later, Album, %{page: nil})
        assert pixel(id, {50.0, 50.0}) == @white
        send(pid, {:page, picture(@red)})
        assert eventually(fn -> pixel(id, {50.0, 50.0}) == @red end)
      end)

    refute log =~ "grey box"
  end

  test "a picture much larger than its place is drawn from all its pixels", %{windows: windows} do
    {:ok, id, pid} = open(windows, :stripes, Album, %{page: nil})
    # Of eight columns one is white, and the screen has a pixel for ten.
    side = round(1_024 * pixels_per_point(windows))
    row = :binary.copy(<<255, 255, 255, 255>> <> :binary.copy(<<0, 0, 0, 255>>, 7), div(side, 8))
    {:ok, stripes} = Picture.new(Raster.new(side, side, :binary.copy(row, side)))
    send(pid, {:page, stripes})
    assert eventually(fn -> pixel(id, {50.0, 50.0}) != @white end)

    for x <- 20..40 do
      assert {grey, grey, grey} = pixel(id, {x + 0.0, 50.0})
      assert_in_delta grey, 32, 12
    end
  end

  test "a picture takes no more than it may, with its smaller sizes" do
    # 200 by 200, and 100 by 100 beside it.
    needed = 4 * (200 * 200 + 100 * 100)
    raster = Raster.new(200, 200, :binary.copy(<<1, 2, 3, 255>>, 200 * 200))
    png = Inspector.PNG.encode(raster.data, 200, 200)

    for make <- [&Picture.new(raster, &1), &Picture.decode(png, &1)] do
      assert {:ok, %Picture{width: 200, height: 200}} = make.(max_bytes: needed)
      assert {:error, :too_large} = make.(max_bytes: needed - 1)
      assert {:ok, _picture} = make.([])
      assert_raise ArgumentError, ~r/max_bytes: must be/, fn -> make.(max_bytes: 0) end
    end

    # What comes out counts, and the file's own pixels: 3 or 4 bytes each.
    assert {:ok, _small} = Picture.decode(png, fit: {100, 100}, max_bytes: 4 * 200 * 200)
    assert {:error, :too_large} = Picture.decode(png, fit: {100, 100}, max_bytes: 4 * 100 * 100)
  end

  # For a moment it takes a gigabyte. Each limit on the way has to let it through.
  test "pixels of more than 256 MiB are drawn, if they may be", %{windows: windows} do
    {side, limit} = {8_200, 400 * 1_024 * 1_024}
    pixels = :binary.copy(<<255, 0, 0, 255>>, side * side)
    raster = Raster.new(side, side, pixels, max_bytes: limit)
    assert {:ok, %Picture{width: ^side} = picture} = Picture.new(raster, max_bytes: limit)

    {:ok, id, _pid} = open(windows, :large, Album, %{page: picture})
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @red end)
  end

  test "a picture lives as long as somebody holds or shows it", %{windows: windows} do
    # Not in the arguments: those are kept for a restart.
    {:ok, id, pid} = open(windows, :memory, Album, %{page: nil})
    before = megabytes()
    send(pid, {:page, picture(@red, 1_000)})
    # Whoever made it is gone; the window has it, 4 MB and its smaller sizes.
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @red end)
    assert megabytes() == before + 5

    for _page <- 1..20, do: send(pid, {:page, picture(@green, 1_000)})
    assert eventually(fn -> pixel(id, {50.0, 50.0}) == @green end)
    assert eventually(fn -> megabytes() == before + 5 end)

    :ok = Windows.close(windows, :memory)
    assert eventually(fn -> megabytes() == before end)
  end

  test "a window that crashed shows its last picture until the next process has one",
       %{windows: windows} do
    # The pictures of the test before may still be held.
    assert eventually(fn -> GPUI.pictures().count == 0 end)
    before = megabytes()
    pages = start_supervised!({Agent, fn -> picture(@red, 1_000) end})
    {:ok, id, pid} = open(windows, :crash, Album, %{pages: pages})
    assert_receive {:mounted, ^pid}
    assert pixel(id, {50.0, 50.0}) == @red

    test = self()

    # The next process waits for this in its mount/2.
    Agent.cast(pages, fn page ->
      send(test, :held)
      receive do: (:go_on -> page)
    end)

    assert_receive :held
    Process.exit(pid, :kill)
    assert_receive {:mounted, next} when next != pid, 5_000
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, %{png: png}} = Backend.capture_window(runtime, id, [50.0, 50.0, 1.0, 1.0])
    {:ok, _width, _height, <<255, 0, 0, _alpha, _rest::binary>>} = Backend.decode_image(png)
    # Once, for both processes and the screen.
    assert megabytes() == before + 5

    send(pages, :go_on)
    assert eventually(fn -> Windows.whereis(windows, :crash) == next end)
    assert pixel(id, {50.0, 50.0}) == @red
  end

  test "a name nothing has is a grey box, told once by name", %{windows: windows} do
    log =
      capture_log(fn ->
        {:ok, id, pid} =
          open(windows, :missing, Album, %{page: Hob.ResourceRef.new("page 7", :raster)})

        assert {grey, grey, grey} = pixel(id, {50.0, 50.0})
        assert grey < 220
        for _edit <- 1..5, do: send(pid, :edit) && pixel(id, {50.0, 50.0})
        assert assigns(windows, :missing).edits == 5
      end)

    assert [_before, _after] = String.split(log, "grey box: no stream is called \"page 7\"")
  end

  test "the process after a crash is told of the grey box again", %{windows: windows} do
    pages = start_supervised!({Agent, fn -> Hob.ResourceRef.new("page 7", :raster) end})

    log =
      capture_log(fn ->
        {:ok, id, pid} = open(windows, :missing, Album, %{pages: pages})
        assert_receive {:mounted, ^pid}, 5_000
        assert {grey, grey, grey} = pixel(id, {50.0, 50.0})
        assert assigns(windows, :missing).edits == 0
        Process.exit(pid, :kill)
        assert_receive {:mounted, next} when next != pid, 5_000
        assert eventually(fn -> Windows.whereis(windows, :missing) == next end)
        for _edit <- 1..5, do: send(next, :edit) && pixel(id, {50.0, 50.0})
        assert assigns(windows, :missing).edits == 5
      end)

    assert length(String.split(log, "grey box: no stream is called \"page 7\"")) == 3
  end

  test "the tools show which picture an img has", %{windows: windows} do
    page = picture(@red, 30)
    {:ok, _id, _pid} = open(windows, :tools, Album, %{page: page})
    assert %Picture{width: 30} = Inspector.assigns(windows).page
    %{windows: [%{root: %{tree: %{children: [img | _text]}}}]} = Runtime.snapshot!(windows)
    assert %{name: "#Hob.Picture<30x30>"} = img.attrs.raster
    # As it goes over the endpoint and to an agent.
    assert Inspector.Server.encode!(Inspector.Server.jsonable(img)) =~ "#Hob.Picture<30x30>"
  end

  test "a picture whose pixels are in another VM is a grey box, and the log says which",
       %{windows: windows} do
    # What arrives of one from another node: the reference means nothing here.
    page = %{picture(@red, 30) | handle: make_ref()}

    log =
      capture_log(fn ->
        {:ok, id, _pid} = open(windows, :elsewhere, Album, %{page: page})
        assert {grey, grey, grey} = pixel(id, {50.0, 50.0})
        assert eventually(fn -> assigns(windows, :elsewhere) != nil end)
      end)

    assert log =~ "the pixels of #Hob.Picture<30x30> aren't in this VM"
  end

  # Made in a process of its own, which ends.
  defp picture({red, green, blue}, side \\ 4) do
    Task.async(fn ->
      pixels = :binary.copy(<<red, green, blue, 255>>, side * side)
      {:ok, picture} = Picture.new(Raster.new(side, side, pixels))
      picture
    end)
    |> Task.await()
  end

  # Small ones of other tests may still wait for the garbage collector.
  defp megabytes, do: div(GPUI.pictures().bytes, 1_000_000)
end
