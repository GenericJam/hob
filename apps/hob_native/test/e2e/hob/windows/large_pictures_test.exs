defmodule Hob.Windows.LargePicturesE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.Picture
  alias Hob.Raster
  alias Hob.Windows

  # A picture is drawn in tiles, a raster in one piece, so a raster shows what a picture has to
  # look like. Cells of two pixels have one colour: the half size a picture is drawn from below
  # half its size is then the raster of the cells.
  # Its tiles are 826 or 827 wide and 820 high, so their edges are on no whole pixel by chance, and
  # all places below have whole sizes.
  @cells {1_240, 820}
  @size {2_480, 1_640}

  defmodule Desk do
    @moduledoc "Shows `:page` over a colour, or in a `pan_zoom` with `:view`."
    use Hob.Window

    alias Hob.UI

    @impl Hob.Window
    def mount(args, _session, socket) do
      given = %{page: nil, class: "w-full h-full", around: "w-full h-full", view: nil}
      {:ok, Hob.Socket.assign(socket, Map.merge(given, args))}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="relative w-full h-full bg-[#3366cc] overflow-hidden">
        <div :if={@view == nil} class={"absolute overflow-hidden " <> @around}>
          <img raster={@page} label="Page" class={@class} />
        </div>
        <UI.pan_zoom :if={@view} id="view" label="Page" class="w-[992px] h-[656px]"
          content_width={2_480} content_height={1_640} on_change={:moved}
          pan_x={elem(@view, 0)} pan_y={elem(@view, 1)} scale={elem(@view, 2)}>
          <img raster={@page} label="Page" class="w-full h-full" />
        </UI.pan_zoom>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:moved, _view}, socket), do: {:noreply, socket}

    def handle_info({:show, changes}, socket),
      do: {:noreply, Hob.Socket.assign(socket, changes)}
  end

  setup %{windows: windows} do
    {:ok, id, pid} = Windows.open(windows, :desk, Desk, %{}, size: {1_000, 800})
    {:ok, runtime} = GPUI.runtime(id)
    %{id: id, pid: pid, runtime: runtime}
  end

  describe "a picture in tiles looks as it does in one piece" do
    setup context do
      {:ok, %{scale: scale}} =
        Backend.capture_window(context.runtime, context.id, [0.0, 0.0, 1.0, 1.0])

      # On a screen with another scale a tile may be half a pixel off where the whole picture has
      # that place. Colours that change slowly don't show that, but still show a seam or a hole.
      cells = if scale == 1.0, do: noise(@cells), else: slopes(@cells)
      {:ok, page} = Picture.new(doubled(cells))
      %{page: page, whole: doubled(cells), half: cells, scale: scale}
    end

    for zoom <- [0.3, 0.45, 0.775, 1.0, 1.25, 1.5, 2.0, 3.3, 8.0] do
      test "at #{zoom}", context do
        {width, height} = @size
        zoom = unquote(zoom)
        {width, height} = {width * zoom, height * zoom}

        # The middle and the lower right corner of the picture, on no whole pixel.
        for {left, top} <- [
              {500.3 - width / 2, 400.7 - height / 2},
              {950.5 - width, 760.5 - height}
            ] do
          around = "left-[#{left}px] top-[#{top}px]"
          class = "w-[#{width}px] h-[#{height}px]"
          assert_same(context, width, %{around: around, class: class})
        end
      end
    end

    test "with rounded corners, in a place of another shape, and in a rounded one", context do
      for {width, around, class} <- [
            {992, "w-full h-full", "w-[992px] h-[656px] rounded-[24px]"},
            {992, "left-[-50px] top-[10px]", "w-[1200px] h-[656px] rounded-[40px]"},
            {1_550, "left-[-700px] top-[-300px]", "w-[1550px] h-[1025px] rounded-[9px]"},
            {992, "w-[992px] h-[700px]", "w-full h-full"},
            {992, "left-[10px] top-[10px] rounded-[30px]", "w-[992px] h-[656px]"},
            # Rounder than a tile is large.
            {1_860, "left-[10px] top-[10px]", "w-[1860px] h-[1230px] rounded-[610px]"}
          ] do
        assert_same(context, width, %{around: around, class: class})
      end
    end

    test "in a pan_zoom", context do
      # A scale of 1 fits the picture into its place.
      for {width, view} <- [
            {992, {0.0, 0.0, 1.0}},
            {2_480, {-130.0, 55.0, 2.5}},
            {4_960, {300.5, -20.0, 5.0}}
          ] do
        assert_same(context, width, %{view: view})
      end
    end
  end

  # Linux says what a program has in memory.
  @tag x11()
  test "the graphics card has what is seen, and nothing once the picture is gone", context do
    before = resident_mb()
    side = 6_000

    # 192 MB with its smaller sizes, and the window alone has it.
    Task.await(
      Task.async(fn ->
        {:ok, page} = Picture.decode(grey_png(side))
        send(context.pid, {:show, %{page: page, class: "w-[#{side}px] h-[#{side}px]"}})
      end),
      30_000
    )

    for left <- 0..5_000//800, top <- 0..5_200//700 do
      _shot = shot(context, %{around: "left-[-#{left}px] top-[-#{top}px]"})
    end

    # Tiles that were seen stay for a while, up to 64 MB. All of them would be 144.
    assert resident_mb() - before < 192 + 64 + 90

    _shot = shot(context, %{page: nil})
    left = fn -> resident_mb() - before end
    assert eventually(fn -> left.() < 80 end), "#{left.()} MB are left"
  end

  # Neighbours in this picture may differ by 255. The card weighs them in steps of 1/256, and where
  # no pixel near a seam falls on a whole one of the screen, as at 0.775, a tile is a few hundredths
  # of a pixel off.
  defp assert_same(context, width, changes) do
    # At half its size or less, in pixels of the screen, a picture is drawn from the half size.
    raster = if width * context.scale <= 1_240.5, do: context.half, else: context.whole
    tiles = shot(context, Map.put(changes, :page, context.page))
    whole = shot(context, %{page: raster})
    nothing = :binary.copy(<<0x33, 0x66, 0xCC, 255>>, div(byte_size(tiles), 4))
    assert tiles != nothing, "there is no picture"
    most = if tiles == whole, do: 0, else: compare(tiles, whole, 0)
    assert most <= 16, "a colour is off by #{most} in #{inspect(changes)}"
  end

  # The most that a colour of one differs from the other's.
  defp compare(<<>>, <<>>, most), do: most

  defp compare(<<one, rest::binary>>, <<other, others::binary>>, most),
    do: compare(rest, others, max(most, abs(one - other)))

  # The window's pixels once it has drawn these changes.
  defp shot(%{id: id, pid: pid, runtime: runtime, windows: windows}, changes) do
    send(pid, {:show, changes})
    _handled = assigns(windows, :desk)
    {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
    {:ok, %{png: png}} = Backend.capture_window(runtime, id, [])
    {:ok, _width, _height, pixels} = Backend.decode_image(png)
    pixels
  end

  defp noise({width, height}) do
    {bytes, _state} = :rand.bytes_s(width * height * 4, :rand.seed_s(:exsss, 107))

    cells =
      for <<color::binary-3, alpha <- bytes>>, into: <<>> do
        cond do
          # A clear pixel of a halved picture has no colour.
          alpha < 32 -> <<0::32>>
          alpha < 96 -> <<color::binary, alpha>>
          true -> <<color::binary, 255>>
        end
      end

    Raster.new(width, height, cells)
  end

  defp slopes({width, height}) do
    cells =
      for y <- 0..(height - 1), x <- 0..(width - 1), into: <<>> do
        <<div(x * 255, width), div(y * 255, height), 90, 100 + div((x + y) * 99, width + height)>>
      end

    Raster.new(width, height, cells)
  end

  defp doubled(%Raster{width: width, height: height, data: cells}) do
    row_bytes = width * 4

    rows =
      for <<row::binary-size(^row_bytes) <- cells>> do
        row = for <<cell::binary-4 <- row>>, into: <<>>, do: <<cell::binary, cell::binary>>
        [row, row]
      end

    Raster.new(width * 2, height * 2, IO.iodata_to_binary(rows))
  end

  # A file of a few KB, so that nothing but the picture is large.
  defp grey_png(side) do
    zlib = :zlib.open()
    :ok = :zlib.deflateInit(zlib)
    rows = List.duplicate([0, :binary.copy(<<200>>, side)], side)
    data = :zlib.deflate(zlib, rows, :finish)
    :zlib.close(zlib)

    chunks =
      for {kind, data} <- [
            {"IHDR", <<side::32, side::32, 8, 0, 0, 0, 0>>},
            {"IDAT", IO.iodata_to_binary(data)},
            {"IEND", ""}
          ] do
        [<<byte_size(data)::32>>, kind, data, <<:erlang.crc32([kind, data])::32>>]
      end

    IO.iodata_to_binary([<<137, "PNG\r\n", 26, "\n">>, chunks])
  end

  # What this program, GPUI in it, has in memory. Lavapipe's graphics memory is its own.
  defp resident_mb do
    Enum.each(Process.list(), &:erlang.garbage_collect/1)
    [_all, kilobytes] = Regex.run(~r/VmRSS:\s+(\d+) kB/, File.read!("/proc/self/status"))
    div(String.to_integer(kilobytes), 1_024)
  end
end
