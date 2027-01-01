defmodule Hob.Windows.ClassesE2ETest do
  # What the classes of a template look like, read from the pixels of a window at two UI scales.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Shows
  alias Hob.Windows

  @white {255, 255, 255}

  # Spaces that don't break have a line and no glyphs, so the ink is the line.
  @blank String.duplicate("\u00A0", 20)

  for scale <- [1, 1.5] do
    @scale scale

    test "a line under a text, through it, or none, at #{scale}", %{windows: windows} do
      assigns = %{blank: @blank}

      id =
        show(windows, @scale, ~HOB"""
        <div class="flex flex-col items-start w-full h-full p-4 gap-2 bg-white text-[20px] leading-[30px]">
          <div id="under"><text class="underline">{@blank}</text></div>
          <div id="through"><text class="line-through">{@blank}</text></div>
          <div id="last"><text class="underline line-through">{@blank}</text></div>
          <div id="ended"><text class="underline no-underline">{@blank}</text></div>
          <div id="around" class="underline"><text>{@blank}</text></div>
          <div class="underline"><div id="inside"><text class="no-underline">{@blank}</text></div></div>
          <div id="plain"><text>{@blank}</text></div>
        </div>
        """)

      [under, around] = for name <- ["under", "around"], do: line(id, name)
      [through, last] = for name <- ["through", "last"], do: line(id, name)
      for name <- ["ended", "inside", "plain"], do: assert(line(id, name) == nil, name)

      assert under == around and through == last
      # Of the height of the text: through its small letters, and below its foot.
      assert through > 0.4 and through < 0.65
      assert under > through + 0.1 and under < 0.9
    end

    test "italic leans, and not-italic ends it, at #{scale}", %{windows: windows} do
      assigns = %{}

      id =
        show(windows, @scale, ~HOB"""
        <div class="flex flex-col items-start w-full h-full p-4 gap-2 bg-white text-[40px] leading-[60px]">
          <div id="upright"><text>l</text></div>
          <div id="italic" class="italic"><text>l</text></div>
          <div class="italic"><div id="ended"><text class="not-italic">l</text></div></div>
        </div>
        """)

      [upright, italic, ended] = for name <- ["upright", "italic", "ended"], do: width(id, name)
      assert italic > upright + 2 * @scale
      assert ended == upright
    end
  end

  defp show(windows, scale, tree) do
    :ok = Windows.set_ui_scale(windows, scale)
    {:ok, id, _pid} = open(windows, :classes, Shows, %{tree: tree})
    id
  end

  # Where the line of a blank text is, as a part of its height, or nil.
  defp line(id, name) do
    rows = id |> picture(name) |> ink()
    if rows != [], do: Enum.sum(rows) / length(rows) / height(id, name)
  end

  # How many columns of an element have ink.
  defp width(id, name), do: id |> picture(name) |> Enum.zip_with(& &1) |> ink() |> length()

  defp height(id, name), do: length(picture(id, name))

  defp ink(lines) do
    for {line, at} <- Enum.with_index(lines), Enum.any?(line, &(&1 != @white)), do: at
  end

  # The pixels of an element, with room at its sides, as a list of its lines.
  defp picture(id, name) do
    place = element(id, name)
    picture(id, place.x - 4, place.y, place.width + 24, place.height)
  end

  defp picture(id, x, y, width, height) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _id} = Backend.await_frame(runtime, id, 5_000)
    {:ok, %{png: png}} = Backend.capture_window(runtime, id, [x, y, width, height])
    {:ok, width, _height, pixels} = Backend.decode_image(png)

    pixels = for <<red, green, blue, _alpha <- pixels>>, do: {red, green, blue}
    Enum.chunk_every(pixels, width)
  end
end
