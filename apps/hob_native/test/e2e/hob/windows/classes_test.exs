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

  @red {255, 0, 0}

  for scale <- [1, 1.5] do
    @scale scale

    test "a border on a side, at #{scale}", %{windows: windows} do
      assigns = %{}

      id =
        show(windows, @scale, ~HOB"""
        <div class="flex flex-wrap items-start gap-4 w-full h-full p-4 bg-white">
          <div id="t"><div class="w-[40px] h-[40px] border-t-2 border-[#ff0000]" /></div>
          <div id="b"><div class="w-[40px] h-[40px] border-b-4 border-[#ff0000]" /></div>
          <div id="l"><div class="w-[40px] h-[40px] border-l-2 border-[#ff0000]" /></div>
          <div id="r"><div class="w-[40px] h-[40px] border-r-2 border-[#ff0000]" /></div>
          <div id="x"><div class="w-[40px] h-[40px] border-x-2 border-[#ff0000]" /></div>
          <div id="y"><div class="w-[40px] h-[40px] border-y-2 border-[#ff0000]" /></div>
          <div id="all"><div class="w-[40px] h-[40px] border-t-0 border-2 border-[#ff0000]" /></div>
          <div id="plain"><div class="w-[40px] h-[40px] border-[#ff0000]" /></div>
        </div>
        """)

      two = round(2 * @scale * pixels_per_point(windows))

      wanted = [
        {"t", two, 0, 0, 0},
        {"b", 0, 0, 2 * two, 0},
        {"l", 0, 0, 0, two},
        {"r", 0, two, 0, 0},
        {"x", 0, two, 0, two},
        {"y", two, 0, two, 0},
        {"all", 0, two, two, two},
        {"plain", 0, 0, 0, 0}
      ]

      assert wanted == for({name, _t, _r, _b, _l} <- wanted, do: sides(box(id, name), name))
    end
  end

  for scale <- [1, 1.5] do
    @scale scale

    test "a corner is rounded by itself, and with its side, at #{scale}", %{windows: windows} do
      {:ok, red} =
        Hob.Picture.new(Hob.Raster.new(40, 40, :binary.copy(<<255, 0, 0, 255>>, 1_600)))

      assigns = %{red: red}

      id =
        show(windows, @scale, ~HOB"""
        <div class="flex flex-wrap gap-4 w-full h-full p-4 bg-white">
          <div id="all" class="w-[40px] h-[40px] bg-[#ff0000] rounded-[10px]" />
          <div id="t" class="w-[40px] h-[40px] bg-[#ff0000] rounded-t-[10px]" />
          <div id="l" class="w-[40px] h-[40px] bg-[#ff0000] rounded-l-[10px]" />
          <div id="br" class="w-[40px] h-[40px] bg-[#ff0000] rounded-br-[10px]" />
          <div id="but-one" class="w-[40px] h-[40px] bg-[#ff0000] rounded-tr-none rounded-[10px]" />
          <div id="picture"><img raster={@red} class="w-[40px] h-[40px] rounded-b-[10px]" /></div>
        </div>
        """)

      wanted = [
        {"all", true, true, true, true},
        {"t", true, true, false, false},
        {"l", true, false, false, true},
        {"br", false, false, true, false},
        {"but-one", true, false, true, true},
        {"picture", false, false, true, true}
      ]

      assert wanted ==
               for({name, _tl, _tr, _br, _bl} <- wanted, do: round_corners(box(id, name), name))
    end
  end

  for scale <- [1, 1.5] do
    @scale scale

    test "each step of a shadow is larger than the one before, at #{scale}", %{windows: windows} do
      assigns = %{}

      id =
        show(windows, @scale, ~HOB"""
        <div class="flex flex-wrap gap-[50px] w-full h-full p-[30px] bg-white">
          <div id="none" class="w-[40px] h-[40px] bg-white shadow-none" />
          <div id="xs" class="w-[40px] h-[40px] bg-white shadow-xs" />
          <div id="sm" class="w-[40px] h-[40px] bg-white shadow-sm" />
          <div id="md" class="w-[40px] h-[40px] bg-white shadow-md" />
          <div id="lg" class="w-[40px] h-[40px] bg-white shadow-lg" />
          <div id="xl" class="w-[40px] h-[40px] bg-white shadow-xl" />
          <div id="same" class="w-[40px] h-[40px] bg-white shadow" />
        </div>
        """)

      steps = for name <- ~w(none xs sm md lg xl), do: below(id, name)
      assert hd(steps) == 0
      assert steps == steps |> Enum.uniq() |> Enum.sort()
      assert below(id, "same") == below(id, "sm")
    end
  end

  test "a border without a colour is drawn in the theme's, light and dark", %{windows: windows} do
    assigns = %{}

    tree = ~HOB"""
    <div class="flex items-start gap-4 w-full h-full p-4 bg-background">
      <div id="line"><div class="w-[40px] h-[40px] border-b-4" /></div>
      <div id="both"><div class="w-[40px] h-[40px] border-b-4 dark:bg-red-500" /></div>
      <div id="only"><div class="w-[40px] h-[40px] dark:border-b-4" /></div>
      <div id="named" class="w-[40px] h-[40px] bg-border" />
      <div id="behind" class="w-[40px] h-[40px]" />
    </div>
    """

    :ok = Hob.Windows.set_appearance(windows, :light)
    {:ok, id, _process} = open(windows, :themed, Shows, %{tree: tree})
    light = bottom(id, "named")
    assert {bottom(id, "line"), bottom(id, "both")} == {light, light}
    assert bottom(id, "only") == bottom(id, "behind")
    refute light == bottom(id, "behind")

    :ok = Hob.Windows.set_appearance(windows, :dark)
    assert eventually(fn -> bottom(id, "named") != light end)
    dark = bottom(id, "named")
    assert {bottom(id, "line"), bottom(id, "both"), bottom(id, "only")} == {dark, dark, dark}
    refute dark == bottom(id, "behind")
  end

  # The pixel in the middle of the lowest row.
  defp bottom(id, name) do
    row = id |> box(name) |> List.last()
    Enum.at(row, div(length(row), 2))
  end

  # How dark it is under an element, all pixels together.
  defp below(id, name) do
    place = element(id, name)
    rows = picture(id, place.x, place.y + place.height, place.width, 45)
    for row <- rows, {red, _green, _blue} <- row, reduce: 0, do: (sum -> sum + 255 - red)
  end

  defp round_corners([first | _others] = rows, name) do
    last = List.last(rows)
    white = &(&1 == @white)

    {name, white.(hd(first)), white.(List.last(first)), white.(List.last(last)), white.(hd(last))}
  end

  # How many pixels are red from each side to the middle. The ID is on a box around the element: the
  # place of one with a border is what is inside the border.
  defp sides(rows, name) do
    row = Enum.at(rows, div(length(rows), 2))
    column = rows |> Enum.zip_with(& &1) |> then(&Enum.at(&1, div(length(&1), 2)))
    reds = fn line -> line |> Enum.take_while(&(&1 == @red)) |> length() end

    {name, reds.(column), reds.(Enum.reverse(row)), reds.(Enum.reverse(column)), reds.(row)}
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

  # The pixels of an element, and no more.
  defp box(id, name) do
    place = element(id, name)
    picture(id, place.x, place.y, place.width, place.height)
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
