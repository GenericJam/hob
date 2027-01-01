defmodule Hob.Icon.SVGTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Icon.PathData
  alias Hob.Icon.SVG

  defp svg(inside, attributes \\ ~s(viewBox="0 0 24 24")),
    do: ~s(<svg xmlns="http://www.w3.org/2000/svg" #{attributes}>#{inside}</svg>)

  defp shapes(inside, attributes \\ ~s(viewBox="0 0 24 24")) do
    {:ok, drawing} = inside |> svg(attributes) |> SVG.read()
    drawing |> String.split("\n") |> tl()
  end

  defp refused(inside, attributes \\ ~s(viewBox="0 0 24 24")) do
    {:error, {_line, message}} = inside |> svg(attributes) |> SVG.read()
    message
  end

  test "of a file in Lucide's way only the shapes are left" do
    lucide =
      ~s(width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" ) <>
        ~s(stroke-width="2" stroke-linecap="round" stroke-linejoin="round")

    assert {:ok, "0 0 24 24\npath\td=M3 6h18\ncircle\tcx=12\tcy=12\tr=3"} =
             ~s(<path d="M3 6h18"/><circle cx="12" cy="12" r="3"/>) |> svg(lucide) |> SVG.read()
  end

  test "a shape is filled with black if nothing says otherwise, and has no line" do
    assert shapes(~s(<path d="M0 0h9v9z"/>)) == ["path\td=M0 0h9v9z\tfill=black\tstroke=none"]
  end

  test "a shape has what the groups around it say, and its own over that" do
    inside = """
    <g fill="none" stroke="#f00" transform="translate(1,2)">
      <g stroke-width="3px" transform="rotate(45) scale(.5)">
        <path d="M0 0h9"/>
        <path d="M0 0h8" stroke-width="1" stroke="inherit" transform="skewX(3)"/>
      </g>
      <path d="M0 0h7"/>
    </g>
    """

    line = "stroke-linecap=butt\tstroke-linejoin=miter"

    assert shapes(inside) == [
             "path\td=M0 0h9\t#{line}\tstroke-width=3\ttransform=translate(1 2) rotate(45) scale(.5)",
             "path\td=M0 0h8\t#{line}\tstroke-width=1\ttransform=translate(1 2) rotate(45) scale(.5) skewX(3)",
             "path\td=M0 0h7\t#{line}\tstroke-width=1\ttransform=translate(1 2)"
           ]
  end

  test "what isn't seen is left out, and its colour doesn't count" do
    inside = """
    <title>Logo</title>
    <defs><clipPath id="a"><path d="M0 0h1"/></clipPath></defs>
    <path d="M0 0h24v24H0z" fill="none"/>
    <circle r="0" fill="red"/>
    <path d="" fill="green"/>
    <path d="M1 1h9v9z" fill="blue"/>
    """

    assert shapes(inside) == ["path\td=M1 1h9v9z\tfill=black\tstroke=none"]
  end

  test "one colour may be written in several ways" do
    assert [_, _, _] =
             shapes(
               ~s(<path d="M0 0h1" fill="#FFF"/><path d="M0 0h1" fill="#ffffff"/>) <>
                 ~s(<path d="M0 0h1" fill="white"/>)
             )
  end

  test "what an editor adds is passed over" do
    inside = """
    <i:view xmlns:i="http://www.inkscape.org/"><i:grid/></i:view>
    <!-- made by hand -->
    <path xmlns:i="http://www.inkscape.org/" i:label="x" id="a" class="b" data-c="d" d="M0 0h1"/>
    """

    declared =
      ~s(<?xml version="1.0"?>\n<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://a.b/c.dtd">\n)

    assert {:ok, "0 0 24 24\npath\td=M0 0h1" <> _} = SVG.read(declared <> svg(inside))
  end

  test "a file without a view box has its size" do
    assert {:ok, "0 0 48 24\n" <> _} =
             ~s(<path d="M0 0h1"/>) |> svg(~s(width="48px" height="24")) |> SVG.read()
  end

  test "the element at fault and its line are named" do
    file = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
      <path d="M0 0h1"/>
      <text>Acme</text>
    </svg>
    """

    assert SVG.read(file) == {:error, {3, "<text>: an icon has no text; turn it into paths"}}
  end

  test "what can't be drawn in one colour is refused" do
    for {inside, says} <- [
          {~s|<image href="a.png"/>|, "<image>: an icon has no pictures"},
          {~s|<linearGradient/>|, "<linearGradient>: an icon has one colour"},
          {~s|<defs><style>path{fill:red}</style></defs>|, "<style>: write the colours"},
          {~s|<script>1</script>|, "<script>: an icon runs nothing"},
          {~s|<a><path d="M0 0h1"/></a>|, "<a>: an icon has no links"},
          {~s|<use href="#a"/>|, "<use>: put the shape itself there"},
          {~s|<svg/>|, "<svg>: an icon takes circle, ellipse"},
          {~s|<mask/>|, "<mask>: an icon takes"},
          {~s|<path d="M0 0h1" fill="url(#a)"/>|,
           ~s|fill="url(#a)" on <path>: an icon has one colour|},
          {~s|<path d="M0 0h1" style="fill:red"/>|, "style on <path>: write what it says"},
          {~s|<path d="M0 0h1" onclick="x"/>|, "onclick on <path>: an icon runs nothing"},
          {~s|<g clip-path="url(#a)"/>|, "clip-path on <g>: an icon can't be drawn with it"},
          {~s|<g opacity=".5"/>|, "opacity on <g>: write it on each shape"},
          {~s|<path d="M0 0h1" fill="red"/><path d="M0 0h1" fill="#00f"/>|,
           "<path>: a second colour, #0000ff beside red; an icon has one"},
          {~s|<path d="M0 0h1" fill="red" stroke="blue"/>|, "a second colour"},
          {~s|<path d="M0 0h"/>|, "d on <path>: it isn't a path"},
          {~s|<polygon points="1 2 3"/>|, "points on <polygon>: a point has two numbers"},
          {~s|<circle r="50%"/>|, ~s|r="50%" on <circle>|},
          {~s|<circle r="-1"/>|, ~s|r="-1" on <circle>|},
          {~s|<path d="M0 0h1" stroke-linecap="wide"/>|, ~s|stroke-linecap="wide" on <path>|},
          {~s|<path d="M0 0h1" transform="rotate(1 2)"/>|, ~s|transform="rotate(1 2)" on <path>|},
          {"", "the file draws nothing"}
        ] do
      message = refused(inside)
      assert message =~ says, "#{inside} gave #{message}"
    end
  end

  test "a file that is no SVG is refused" do
    assert {:error, {1, "the file isn't XML: " <> _}} = SVG.read("")
    assert {:error, {1, "the file isn't XML: " <> _}} = SVG.read(<<0x89, "PNG", 13, 10>>)
    assert {:error, {1, "the file begins with <html>, not <svg>"}} = SVG.read("<html/>")
    assert {:error, {1, "the file isn't XML: " <> _}} = SVG.read(svg("<g>"))

    assert {:error, {1, "the file isn't XML: Entities" <> _}} =
             SVG.read(~s(<!DOCTYPE svg [<!ENTITY a "b">]>) <> svg("&a;"))
  end

  test "a file has limits" do
    shape = ~s(<path d="M0 0h1"/>)
    assert length(shapes(String.duplicate(shape, 1_000))) == 1_000
    assert refused(String.duplicate(shape, 1_001)) =~ "more than 1000 shapes"
    assert refused(String.duplicate(" ", 65_536)) =~ "an icon may have 65536"

    nested = fn levels ->
      String.duplicate("<g>", levels) <> shape <> String.duplicate("</g>", levels)
    end

    assert [_] = shapes(nested.(15))
    assert refused(nested.(16)) =~ "more than 16 levels"
  end

  test "a view box has a size" do
    for box <- ["", "0 0 24", "0 0 0 24", "0 0 a 24", "0 0 1e99 24"],
        do: assert(refused("", ~s(viewBox="#{box}")) =~ "viewBox=")

    assert refused("", "") =~ "it has no viewBox"
  end

  test "a path is read to its end" do
    for path <- [
          "M0 0",
          "m.5.5-1-1",
          "M0,0L1,1,2,2z m1 1",
          "M1 1a2 2 0 012 2",
          "M0 0A1 1 0 1 1 5 5 1 1 0 0 0 1 1",
          "M1e-5 2."
        ],
        do: assert(PathData.valid?(path), path)

    for path <- [
          "",
          "L0 0",
          "M0",
          "M0 0 1",
          "M0 0x1",
          "M0 0,",
          "M0,,0",
          "M0 0a1 1 0 2 1 1 1",
          "M0 0L",
          "M0 0z1",
          "MM"
        ],
        do: refute(PathData.valid?(path), path)
  end

  property "any bytes make a drawing or a message, in the file or in an attribute" do
    check all bytes <- one_of([binary(), string(:printable), string(~c"Mmazhc0123.,- e")]) do
      assert {:error, {line, message}} = SVG.read(bytes)
      assert is_integer(line) and String.valid?(message)
      assert PathData.valid?(bytes) in [true, false]

      value =
        String.replace(
          for(<<byte <- bytes>>, byte in 32..126, into: "", do: <<byte>>),
          ~w(< & "),
          ""
        )

      for shape <- [
            ~s(<path d="#{value}"/>),
            ~s(<path d="M0 0h1" transform="#{value}"/>),
            ~s(<circle r="#{value}"/>)
          ],
          do: assert(elem(SVG.read(svg(shape)), 0) in [:ok, :error])
    end
  end

  property "a path of whole commands is valid, however it is spaced" do
    number = map({integer(-99..99), integer(0..9)}, fn {whole, part} -> "#{whole}.#{part}" end)
    flag = member_of(["0", "1"])

    command =
      one_of([
        map({member_of(~w(M m L l T t)), number, number}, &Tuple.to_list/1),
        map({member_of(~w(H h V v)), number}, &Tuple.to_list/1),
        map(
          {member_of(~w(A a)), number, number, number, flag, flag, number, number},
          &Tuple.to_list/1
        ),
        constant(["z"])
      ])

    check all commands <- list_of(command), space <- member_of([" ", "  ", "\n", " , "]) do
      path =
        Enum.map_join([["M", "0", "0"] | commands], fn [name | numbers] ->
          name <> Enum.join(numbers, space)
        end)

      assert PathData.valid?(path), path
    end
  end
end
