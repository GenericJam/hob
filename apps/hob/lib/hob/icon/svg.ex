defmodule Hob.Icon.SVG do
  @moduledoc """
  Reads an SVG file into the drawing of an icon, while an app is compiled.

  An icon is a mask that is painted in the colour of the text. So of an SVG only shapes are kept, with
  their lines and their places. What can't be drawn that way (a text, a picture, a gradient, a second
  colour) is refused, for a part of it would be missing without a word.

  A drawing is lines of text. The first has the view box. Each other one is a shape, with a tab before
  each attribute: `path\\td=M3 6h18`. What isn't written is as Lucide draws: no fill, and a line 2 wide
  with round ends. The native side (`icon.rs`) takes these shapes and attributes and no others.
  """

  alias Hob.Icon.PathData

  @max_bytes 65_536
  @max_shapes 1_000
  @max_levels 16
  @max_number 1.0e6
  # How much wider than the view box a line may be. The renderer fails at some 200,000 times.
  @max_line 1_000

  @svg "http://www.w3.org/2000/svg"

  # The attributes that place each shape.
  @shapes %{
    "path" => ~w(d),
    "circle" => ~w(cx cy r),
    "ellipse" => ~w(cx cy rx ry),
    "rect" => ~w(x y width height rx ry),
    "line" => ~w(x1 y1 x2 y2),
    "polyline" => ~w(points),
    "polygon" => ~w(points)
  }
  @not_negative ~w(r rx ry width height)
  # A shape without these has no size, or no points.
  @needed %{
    "path" => ~w(d),
    "circle" => ~w(r),
    "ellipse" => ~w(rx ry),
    "rect" => ~w(width height),
    "line" => [],
    "polyline" => ~w(points),
    "polygon" => ~w(points)
  }

  # What a shape has from the elements around it, and what it is where nothing says it: in SVG, and in a
  # drawing.
  @initial %{
    "fill" => :unwritten,
    "fill-opacity" => "1",
    "fill-rule" => "nonzero",
    "stroke" => "none",
    "stroke-dasharray" => "none",
    "stroke-dashoffset" => "0",
    "stroke-linecap" => "butt",
    "stroke-linejoin" => "miter",
    "stroke-miterlimit" => "4",
    "stroke-opacity" => "1",
    "stroke-width" => "1"
  }
  @drawn %{
    @initial
    | "fill" => "none",
      "stroke" => "black",
      "stroke-linecap" => "round",
      "stroke-linejoin" => "round",
      "stroke-width" => "2"
  }
  @words %{
    "fill-rule" => ~w(nonzero evenodd),
    "stroke-linecap" => ~w(butt round square),
    "stroke-linejoin" => ~w(miter round bevel)
  }

  # These change nothing that is drawn in one colour. Drawing programs write many of them in `style`.
  @passed_over ~w(
    baseline-shift block-progression class clip-rule color color-interpolation color-interpolation-filters color-rendering
    direction enable-background focusable font height id image-rendering inline-size isolation lang letter-spacing
    line-height overflow paint-order preserveAspectRatio role shape-rendering tabindex version white-space
    width word-spacing writing-mode x y baseProfile contentScriptType contentStyleType zoomAndPan
  )
  @passed_over_prefixes ~w(- aria- data- flood- font- lighting- shape- solid- stop- text-)
  # These only with a value that does nothing.
  @idle %{
    "clip-path" => ~w(none),
    "display" => ~w(block inline),
    "filter" => ~w(none),
    "marker" => ~w(none),
    "marker-end" => ~w(none),
    "marker-mid" => ~w(none),
    "marker-start" => ~w(none),
    "mask" => ~w(none),
    "mix-blend-mode" => ~w(normal),
    "vector-effect" => ~w(none),
    "visibility" => ~w(visible)
  }
  @told_apart ~w(title desc metadata)

  @number ~r/\A[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d{1,2})?\z/
  @function ~r/\A\s*,?\s*(matrix|translate|scale|rotate|skewX|skewY)\s*\(([^()]*)\)/
  @function_arguments %{
    "matrix" => [6],
    "translate" => [1, 2],
    "scale" => [1, 2],
    "rotate" => [1, 3],
    "skewX" => [1],
    "skewY" => [1]
  }

  defstruct box: nil, side: nil, shapes: [], count: 0, colors: [], around: [], skipped: 0

  @doc "The drawing, or the line and what is in the way there."
  @spec read(binary()) :: {:ok, String.t()} | {:error, {pos_integer(), String.t()}}
  def read(svg) when byte_size(svg) > @max_bytes,
    do: {:error, {1, "the file has #{byte_size(svg)} bytes, and an icon may have #{@max_bytes}"}}

  def read(svg) do
    ensure_parser!()

    options = [
      :skip_external_dtd,
      :disallow_entities,
      event_fun: &event/3,
      event_state: %__MODULE__{}
    ]

    case :xmerl_sax_parser.stream(svg, options) do
      {:ok, %__MODULE__{box: nil}, _rest} -> {:error, {1, "the file has no <svg>"}}
      {:ok, %__MODULE__{shapes: []}, _rest} -> {:error, {1, "the file draws nothing"}}
      {:ok, %__MODULE__{} = read, _rest} -> {:ok, drawing(read)}
      {:refused, {_path, _file, line}, message, _open, _read} -> {:error, {line, message}}
      {_error, {_path, _file, line}, reason, _open, _read} -> {:error, {line, not_xml(reason)}}
      {:fatal_error, reason} -> {:error, {1, "hob can't read the file: #{inspect(reason)}"}}
    end
  end

  # Only the compiler reads files, so an app that is shipped doesn't have xmerl. Mix leaves out of the
  # code path what the app doesn't name.
  defp ensure_parser! do
    unless Code.ensure_loaded?(:xmerl_sax_parser), do: Mix.ensure_application!(:xmerl)
  end

  defp not_xml(~c"Entities" ++ _) do
    "an icon takes no entities, <!ENTITY ...>. Illustrator writes them to edit the file again; save " <>
      "it there without \"Preserve Illustrator Editing Capabilities\""
  end

  defp not_xml(reason) do
    reason = if List.ascii_printable?(List.wrap(reason)), do: reason, else: inspect(reason)
    "the file isn't XML: #{String.trim("#{reason}")}"
  end

  defp drawing(%{box: box, shapes: shapes}), do: Enum.join([box | Enum.reverse(shapes)], "\n")

  # ── The elements ──────────────────────────────────────────────────────────

  defp event({:startElement, _uri, _name, _qualified, _attributes}, _at, %{skipped: depth} = read)
       when depth > 0,
       do: %{read | skipped: depth + 1}

  defp event({:endElement, _uri, _name, _qualified}, _at, %{skipped: depth} = read)
       when depth > 0,
       do: %{read | skipped: depth - 1}

  defp event({:startElement, uri, name, _qualified, attributes}, _at, read) do
    name = to_string(name)

    # An editor's own elements and attributes have a prefix, and draw nothing.
    if to_string(uri) in ["", @svg],
      do:
        attributes
        |> then(&for {[], _, name, value} <- &1, into: %{}, do: attribute(name, value))
        |> with_style(name)
        |> shown(name, read),
      else: %{read | skipped: 1}
  end

  defp event({:endElement, _uri, _name, _qualified}, _at, read),
    do: %{read | around: tl(read.around)}

  defp event(_other, _at, read), do: read

  defp attribute(name, value),
    do: {to_string(name), value |> to_string() |> String.split() |> Enum.join(" ")}

  # `style="fill:none;stroke:#000"` is the same as attributes, and wins over them.
  defp with_style(%{"style" => style} = attributes, name) do
    declarations =
      for declaration <- String.split(style, ";"), String.trim(declaration) != "", into: %{} do
        case String.split(declaration, ":", parts: 2) do
          [key, value] -> {key |> String.trim() |> String.downcase(), plain_value(value)}
          [_no_value] -> refuse_value("style", style, name)
        end
      end

    attributes |> Map.delete("style") |> Map.merge(declarations)
  end

  defp with_style(attributes, _name), do: attributes

  defp plain_value(value),
    do: value |> String.replace(~r/!\s*important\s*\z/, "") |> String.trim()

  # A layer that is switched off in a drawing program stays in the file.
  defp shown(%{"display" => "none"}, _name, %{around: [_ | _]} = read), do: %{read | skipped: 1}
  defp shown(attributes, name, read), do: element(name, attributes, read)

  defp element("svg", attributes, %{around: []} = read) do
    box = box(attributes)
    [_, _, width, height] = box |> String.split(" ") |> Enum.map(&float/1)
    read = %{read | box: box, side: max(width, height)}
    attributes = Map.drop(attributes, ~w(viewBox))
    around("svg", attributes, read, {@initial, []})
  end

  defp element(name, _attributes, %{around: []}),
    do: refuse("the file begins with <#{name}>, not <svg>")

  defp element("style", _attributes, _read),
    do: refuse("<style>: #{write("the colours and lines", "on the shapes")}")

  # Nothing that is only defined is drawn. What uses it is refused there.
  defp element(_name, _attributes, %{around: [:defs | _]} = read), do: %{read | skipped: 1}
  defp element(name, _attributes, read) when name in @told_apart, do: %{read | skipped: 1}

  defp element(name, _attributes, %{around: [:shape | _]}),
    do: refuse("<#{name}>: it is inside a shape, which holds nothing")

  defp element("defs", _attributes, read), do: %{read | around: [:defs | read.around]}
  defp element("g", attributes, read), do: around("g", attributes, read, hd(read.around))

  defp element(name, attributes, read) when is_map_key(@shapes, name) do
    {style, transforms} = inherit(name, attributes, Map.fetch!(@shapes, name), hd(read.around))
    # A line has no inside.
    style = if name == "line", do: %{style | "fill" => "none"}, else: style
    style = opacity(style, attributes["opacity"], name)
    places = for key <- @shapes[name], value = attributes[key], do: {key, place(key, value, name)}
    places = if name == "ellipse", do: both_radii(places), else: places
    read = %{read | around: [:shape | read.around]}

    if drawn?(style) and sized?(name, Map.new(places)),
      do: shape(read, name, places, style, transforms),
      else: read
  end

  defp element(name, _attributes, _read), do: refuse("<#{name}>: #{element_in_the_way(name)}")

  # One that isn't written is as the other.
  defp both_radii(places) do
    case {List.keyfind(places, "rx", 0), List.keyfind(places, "ry", 0)} do
      {{"rx", radius}, nil} -> places ++ [{"ry", radius}]
      {nil, {"ry", radius}} -> places ++ [{"rx", radius}]
      _both_or_none -> places
    end
  end

  defp element_in_the_way(name) when name in ~w(text tspan textPath),
    do: "an icon has no text; turn it into paths"

  defp element_in_the_way(name) when name in ~w(image foreignObject),
    do: "an icon has no pictures in it; show such a file with <img>"

  defp element_in_the_way(name) when name in ~w(linearGradient radialGradient pattern),
    do: "an icon has one colour"

  defp element_in_the_way("script"), do: "an icon runs nothing"
  defp element_in_the_way("a"), do: "an icon has no links"
  defp element_in_the_way(name) when name in ~w(use symbol), do: "put the shape itself there"

  defp element_in_the_way(_name) do
    "an icon takes #{@shapes |> Map.keys() |> Enum.sort() |> Enum.join(", ")} and <g>"
  end

  defp around(name, attributes, read, outer) do
    if length(read.around) >= @max_levels,
      do: refuse("<#{name}>: more than #{@max_levels} levels")

    if attributes["opacity"] not in [nil, "1"],
      do: refuse("opacity on <#{name}>: #{write("it", "on each shape")}")

    %{read | around: [inherit(name, attributes, [], outer) | read.around]}
  end

  defp shape(%{count: @max_shapes}, name, _places, _style, _transforms),
    do: refuse("<#{name}>: more than #{@max_shapes} shapes")

  defp shape(read, name, places, style, transforms) do
    read = one_color(read, name, style)
    refuse_wide_line!(read, name, style, transforms)

    style =
      for {key, value} <- Enum.sort(style),
          needed?(key, style),
          value = if(key in ~w(fill stroke), do: paint(value), else: value),
          value != @drawn[key],
          do: {key, value}

    transform =
      if transforms != [],
        do: [{"transform", transforms |> Enum.reverse() |> Enum.map_join(" ", &elem(&1, 0))}],
        else: []

    line = [name | for({key, value} <- places ++ style ++ transform, do: "#{key}=#{value}")]
    %{read | shapes: [Enum.join(line, "\t") | read.shapes], count: read.count + 1}
  end

  defp refuse_wide_line!(_read, _name, %{"stroke" => "none"}, _transforms), do: :ok

  defp refuse_wide_line!(read, name, %{"stroke-width" => width}, transforms) do
    scale = transforms |> Enum.map(&elem(&1, 1)) |> Enum.reduce(1.0, &min(&1 * &2, 1.0e12))

    if float(width) * scale > @max_line * read.side,
      do: refuse("stroke-width on <#{name}>: the line is far wider than the icon")
  end

  defp paint("none"), do: "none"
  defp paint(_color), do: "black"

  defp drawn?(%{"fill" => "none", "stroke" => "none"}), do: false
  defp drawn?(_style), do: true

  defp needed?("fill-" <> _, %{"fill" => "none"}), do: false
  defp needed?("stroke-" <> _, %{"stroke" => "none"}), do: false
  defp needed?(_key, _style), do: true

  defp sized?(name, places), do: Enum.all?(@needed[name], &(places[&1] not in [nil, "", "0"]))

  # ── The attributes ────────────────────────────────────────────────────────

  defp inherit(name, attributes, places, {style, transforms}) do
    Enum.reduce(attributes, {style, transforms}, fn
      {"transform", value}, {style, transforms} ->
        {style, [transform(value, name) | transforms]}

      {_key, "inherit"}, acc ->
        acc

      {key, value}, {style, transforms} when is_map_key(@initial, key) ->
        {%{style | key => style(key, value, name)}, transforms}

      {key, value}, acc ->
        unless key == "opacity" or key in places or passed_over?(key) or
                 value in (@idle[key] || []),
               do: refuse("#{key} on <#{name}>: #{attribute_in_the_way(key)}")

        acc
    end)
  end

  defp passed_over?(key),
    do: key in @passed_over or String.starts_with?(key, @passed_over_prefixes)

  defp attribute_in_the_way("clip-path") do
    "an icon isn't cut off at a shape. Figma writes this for a frame: take off its \"Clip content\" " <>
      "and export it again"
  end

  defp attribute_in_the_way("on" <> _), do: "an icon runs nothing"
  defp attribute_in_the_way(_key), do: "an icon can't be drawn with it"

  defp write(what, where), do: "write #{what} #{where}"

  defp style(key, value, name) when key in ~w(fill stroke), do: color(key, value, name)
  defp style("stroke-dasharray", "none", _name), do: "none"

  defp style("stroke-dasharray" = key, value, name) do
    numbers = value |> numbers() |> Enum.map(&number(&1, key, name, 0))
    if numbers == [], do: refuse_value(key, value, name)
    Enum.join(numbers, " ")
  end

  defp style(key, value, name) when is_map_key(@words, key),
    do: if(value in @words[key], do: value, else: refuse_value(key, value, name))

  defp style(key, value, name) when key in ~w(fill-opacity stroke-opacity),
    do: part(key, value, name)

  defp style("stroke-dashoffset" = key, value, name), do: number(value, key, name, -@max_number)
  defp style("stroke-miterlimit" = key, value, name), do: number(value, key, name, 1)
  defp style(key, value, name), do: number(value, key, name, 0)

  # That of a shape is on its fill and its line. Where they meet, it would be seen.
  defp opacity(style, value, _name) when value in [nil, "1"], do: style

  defp opacity(%{"fill" => fill, "stroke" => stroke} = style, value, name) do
    value = part("opacity", value, name)
    key = if stroke == "none", do: "fill-opacity", else: "stroke-opacity"

    if (fill == "none" or stroke == "none") and style[key] == "1",
      do: %{style | key => value},
      else: refuse("opacity on <#{name}>: #{write("it", "as fill-opacity or stroke-opacity")}")
  end

  defp part(key, value, name) do
    value = number(value, key, name, 0)
    if float(value) > 1, do: refuse_value(key, value, name), else: value
  end

  defp color(key, value, name) do
    case String.downcase(value) do
      color when color in ~w(none transparent) ->
        "none"

      "url(" <> _ ->
        refuse("#{key}=\"#{value}\" on <#{name}>: an icon has one colour")

      color ->
        unless color =~ ~r/\A(?:#[0-9a-f]{3}|#[0-9a-f]{6}|rgb\([0-9., %]+\)|[a-z]+)\z/,
          do: refuse_value(key, value, name)

        plain(color)
    end
  end

  defp plain(<<"#", r, g, b>>), do: plain(<<"#", r, r, g, g, b, b>>)
  defp plain("#000000"), do: "black"
  defp plain("#ffffff"), do: "white"
  defp plain(color), do: color

  # A fill that isn't written is black. It goes with `currentColor` too, which is black where a file is
  # shown alone.
  defp one_color(read, name, style) do
    used = for key <- ~w(fill stroke), color = style[key], color != "none", do: color
    colors = Enum.uniq(read.colors ++ used)

    case colors -- [:unwritten] do
      [one, other | _] ->
        second_color(name, one, other)

      [one] when one not in ["black", "currentcolor"] ->
        if :unwritten in colors, do: unwritten(name, one)

      _one_color ->
        :ok
    end

    %{read | colors: colors}
  end

  defp second_color(name, one, other),
    do: refuse("<#{name}>: a second colour, #{other} beside #{one}; an icon has one")

  defp unwritten(name, color) do
    refuse(
      "<#{name}>: a second colour, for a shape without a fill is black, and there is #{color} too; an " <>
        "icon has one. Write fill=\"none\" if it has only a line"
    )
  end

  defp place("d", value, name) do
    if value == "" or PathData.valid?(value),
      do: value,
      else: refuse("d on <#{name}>: it isn't a path")
  end

  defp place("points" = key, value, name) do
    numbers = value |> numbers() |> Enum.map(&number(&1, key, name, -@max_number))
    if rem(length(numbers), 2) == 1, do: refuse("points on <#{name}>: a point has two numbers")
    Enum.join(numbers, " ")
  end

  defp place(key, value, name),
    do: number(value, key, name, if(key in @not_negative, do: 0, else: -@max_number))

  defp transform(value, name) do
    case functions(value, []) do
      {:ok, functions} ->
        scale = functions |> Enum.map(&elem(&1, 1)) |> Enum.reduce(1.0, &min(&1 * &2, 1.0e12))
        {Enum.map_join(functions, " ", &elem(&1, 0)), scale}

      :error ->
        refuse_value("transform", value, name)
    end
  end

  defp functions(text, functions) do
    with [whole, function, arguments] <- Regex.run(@function, text),
         arguments = numbers(arguments),
         true <- length(arguments) in @function_arguments[function],
         true <- Enum.all?(arguments, &number?/1) do
      text
      |> String.replace_prefix(whole, "")
      |> functions([with_scale(function, arguments) | functions])
    else
      _no_function -> if String.trim(text) == "", do: {:ok, Enum.reverse(functions)}, else: :error
    end
  end

  # A function, and the most it can make a line wider by.
  defp with_scale(function, arguments) do
    scale =
      case {function, Enum.map(arguments, &float/1)} do
        {"matrix", [a, b, c, d, _, _]} -> :math.sqrt(a * a + b * b + c * c + d * d)
        {"scale", sides} -> sides |> Enum.map(&abs/1) |> Enum.max()
        {"skew" <> _axis, [angle]} -> 1 + abs(:math.tan(angle * :math.pi() / 180))
        {_moved_or_turned, _arguments} -> 1.0
      end

    {"#{function}(#{Enum.join(arguments, " ")})", min(scale, 1.0e12)}
  end

  # `1-2` is two numbers, and so is `.5.5`.
  defp numbers(text) do
    ~r/[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?[^\s,+\-.\d]*|[^\s,]+/
    |> Regex.scan(text)
    |> List.flatten()
  end

  defp number(text, key, name, least) do
    number = String.replace_suffix(text, "px", "")

    if number?(number) and float(number) >= least,
      do: number,
      else: refuse_value(key, text, name)
  end

  defp number?(text), do: text =~ @number and abs(float(text)) <= @max_number

  defp float(number) do
    {float, ""} =
      number
      |> String.replace(~r/\A([+-]?)\./, "\\g{1}0.")
      |> String.replace(~r/\.(?=\D|\z)/, "")
      |> Float.parse()

    float
  end

  defp box(%{"viewBox" => box}) do
    with [_, _, width, height] = numbers <- numbers(box),
         true <- Enum.all?(numbers, &number?/1) and float(width) > 0 and float(height) > 0 do
      Enum.join(numbers, " ")
    else
      _no_box -> refuse_value("viewBox", box, "svg")
    end
  end

  defp box(%{"width" => width, "height" => height}) do
    [width, height] = [number(width, "width", "svg", 0), number(height, "height", "svg", 0)]
    if float(width) == 0 or float(height) == 0, do: refuse("<svg>: it has no size")
    "0 0 #{width} #{height}"
  end

  defp box(_no_size), do: refuse("<svg>: it has no viewBox")

  @spec refuse_value(String.t(), String.t(), String.t()) :: no_return()
  defp refuse_value(key, value, name) do
    shown = if String.length(value) > 40, do: String.slice(value, 0, 40) <> "…", else: value
    refuse("#{key}=\"#{shown}\" on <#{name}>: an icon can't be drawn with that value")
  end

  # The parser catches it, and adds the line.
  @spec refuse(String.t()) :: no_return()
  defp refuse(message), do: throw({:refused, message})
end
