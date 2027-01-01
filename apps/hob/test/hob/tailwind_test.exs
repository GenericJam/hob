defmodule Hob.TailwindTest do
  use ExUnit.Case, async: false

  setup do
    previous = Application.get_env(:hob, :unknown_classes)
    Application.put_env(:hob, :unknown_classes, :keep)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:hob, :unknown_classes, previous),
        else: Application.delete_env(:hob, :unknown_classes)
    end)
  end

  test "programmatic UI components normalize classes before serialization" do
    payload =
      Hob.UI.tree_item(%{
        id: "file",
        class: "flex items-center px-2 truncate cursor-pointer unknown-class",
        style: [color: {:rgb, 0xFFFFFF}],
        children: ["long filename"]
      })
      |> Hob.Element.to_payload()

    assert payload.attrs.class == "unknown-class"

    assert payload.attrs.style == [
             display: :flex,
             align_items: :center,
             padding_x: [:px, 8.0],
             truncate: true,
             cursor: :pointer,
             color: [:rgb, 0xFFFFFF]
           ]
  end

  test "normalizes a useful Tailwind subset" do
    assert %{
             style: [
               display: :flex,
               flex_direction: :column,
               align_items: :center,
               justify_content: :center,
               background: {:rgb, 0x404040},
               color: {:rgb, 0xFFFFFF},
               font_size: {:px, 20.0},
               width: {:px, 500.0},
               height: {:px, 500.0},
               gap: {:px, 12.0}
             ],
             unknown: []
           } =
             Hob.Tailwind.normalize(
               "flex flex-col items-center justify-center bg-neutral-700 text-white text-xl size-[500px] gap-3"
             )
  end

  test "normalizes positioned layout and explicit insets" do
    assert %{
             style: [
               position: :relative,
               inset_x: {:fraction, 0.5},
               top: {:px, 8.0},
               right: :auto,
               bottom: {:px, 12.0},
               left: {:px, 18.0},
               margin_top: {:px, 4.0}
             ],
             unknown: []
           } =
             Hob.Tailwind.normalize(
               "relative inset-x-1/2 top-2 right-auto bottom-3 left-[18px] mt-1"
             )

    assert %{style: style, unknown: []} =
             Hob.Tailwind.normalize("absolute inset-0 -top-2 left-[-6px]")

    assert style == [
             position: :absolute,
             inset: {:px, 0},
             top: {:px, -8.0},
             left: {:px, -6.0}
           ]
  end

  test "normalizes full and fractional dimensions as relative native lengths" do
    assert %{
             style: [
               width: :full,
               height: :full,
               min_width: {:fraction, 0.5},
               max_height: {:fraction, 0.6666666666666666}
             ],
             unknown: []
           } = Hob.Tailwind.normalize("w-full h-full min-w-1/2 max-h-2/3")
  end

  test "normalizes flex shorthand with native GPUI semantics" do
    assert %{
             style: [flex: :one, display: :flex],
             unknown: []
           } = Hob.Tailwind.normalize("flex-1 flex")

    for {class, value} <- [
          {"flex-auto", :auto},
          {"flex-initial", :initial},
          {"flex-none", :none}
        ] do
      assert %{style: [flex: ^value], unknown: []} = Hob.Tailwind.normalize(class)
    end
  end

  test "normalizes flex basis using lengths and auto" do
    assert %{style: style, unknown: []} =
             Hob.Tailwind.normalize("basis-0 w-24 h-60 min-w-0 max-h-64")

    assert Keyword.fetch!(style, :flex_basis) == {:px, 0.0}
    assert Keyword.fetch!(style, :width) == {:px, 96.0}
    assert Keyword.fetch!(style, :height) == {:px, 240.0}
    assert Keyword.fetch!(style, :min_width) == {:px, 0.0}
    assert Keyword.fetch!(style, :max_height) == {:px, 256.0}

    for {class, expected} <- [
          {"basis-auto", :auto},
          {"basis-full", :full},
          {"basis-1/2", {:fraction, 0.5}},
          {"basis-[240px]", {:px, 240.0}}
        ] do
      assert %{style: [flex_basis: ^expected], unknown: []} = Hob.Tailwind.normalize(class)
    end
  end

  test "normalizes clipping and dense text behavior" do
    assert %{
             style: [
               overflow: :hidden,
               white_space: :nowrap,
               text_overflow: :ellipsis,
               text_align: :right,
               truncate: true
             ],
             unknown: []
           } =
             Hob.Tailwind.normalize(
               "overflow-hidden whitespace-nowrap text-ellipsis text-right truncate"
             )

    assert %{style: [white_space: :normal, text_align: :left], unknown: ["text-clip"]} =
             Hob.Tailwind.normalize("whitespace-normal text-left text-clip")
  end

  test "normalizes digit widths and the missing shadow" do
    for {class, style} <- [
          {"tabular-nums", [font_variant_numeric: :tabular_nums]},
          {"normal-nums", [font_variant_numeric: :normal]},
          {"shadow-none", [shadow: :none]}
        ] do
      assert %{style: ^style, unknown: []} = Hob.Tailwind.normalize(class)
    end
  end

  test "a text has one line under it or through it, or none, and may be italic" do
    for {classes, style} <- [
          {"underline", [text_decoration: :underline]},
          {"line-through", [text_decoration: :line_through]},
          {"underline line-through", [text_decoration: :line_through]},
          {"line-through no-underline", [text_decoration: :none]},
          {"italic", [font_style: :italic]},
          {"italic not-italic", [font_style: :normal]},
          {"underline hover:no-underline",
           [text_decoration: :underline, states: %{hover: %{text_decoration: :none}}]}
        ],
        do: assert(Hob.Tailwind.normalize(classes) == %{style: style, unknown: []})

    # It makes the text wider, and a state moves nothing.
    assert Hob.Tailwind.normalize("hover:italic").unknown == ["hover:italic"]
  end

  test "a side of an element has a border of its own" do
    for {class, key} <- [
          {"border", :border_width},
          {"border-x", :border_x_width},
          {"border-y", :border_y_width},
          {"border-t", :border_top_width},
          {"border-r", :border_right_width},
          {"border-b", :border_bottom_width},
          {"border-l", :border_left_width}
        ] do
      for {suffix, px} <- [{"", 1.0}, {"-0", 0.0}, {"-2", 2.0}, {"-3", 3.0}, {"-[1.5px]", 1.5}],
          do:
            assert(
              Hob.Tailwind.normalize(class <> suffix) == %{style: [{key, {:px, px}}], unknown: []}
            )

      assert key in Hob.Schema.styles()
    end

    assert Hob.Tailwind.normalize("border-t-red-500").unknown == ["border-t-red-500"]

    assert Hob.Tailwind.normalize("border-dashed border-none").style == [
             border_style: :dashed,
             border_width: {:px, 0.0}
           ]
  end

  test "corners are rounded as in Tailwind 4, all, two or one" do
    for {size, px} <- [
          {"", 4.0},
          {"-none", 0.0},
          {"-xs", 2.0},
          {"-sm", 4.0},
          {"-4xl", 32.0},
          {"-[5px]", 5.0}
        ],
        {corner, key} <- [
          {"", :border_radius},
          {"-t", :border_radius_top},
          {"-r", :border_radius_right},
          {"-b", :border_radius_bottom},
          {"-l", :border_radius_left},
          {"-tl", :border_radius_top_left},
          {"-tr", :border_radius_top_right},
          {"-br", :border_radius_bottom_right},
          {"-bl", :border_radius_bottom_left}
        ] do
      assert Hob.Tailwind.normalize("rounded#{corner}#{size}") == %{
               style: [{key, {:px, px}}],
               unknown: []
             }
    end

    assert Hob.Tailwind.normalize("rounded-t-full").style == [border_radius_top: :full]

    for class <- ~w(roundedness rounded- rounded-t- rounded-tx rounded-md-lg),
        do: assert(Hob.Tailwind.normalize(class).unknown == [class])
  end

  test "shadows have the steps of Tailwind 4" do
    for step <- ~w(2xs xs sm md lg xl 2xl none),
        do:
          assert(
            Hob.Tailwind.normalize("shadow-#{step}") == %{
              style: [shadow: String.to_existing_atom(step)],
              unknown: []
            }
          )

    assert Hob.Tailwind.normalize("shadow").style == [shadow: :sm]
    assert Hob.Tailwind.normalize("hover:shadow-md").unknown == ["hover:shadow-md"]
  end

  test "a grid has columns, rows, and things that take several" do
    assert Hob.Tailwind.normalize("grid grid-cols-3 grid-rows-2 col-span-2 row-span-4") == %{
             style: [
               display: :grid,
               grid_columns: 3,
               grid_rows: 2,
               grid_column_span: 2,
               grid_row_span: 4
             ],
             unknown: []
           }

    assert Hob.Tailwind.normalize("col-span-full").style == [grid_column_span_full: true]

    for class <- ~w(grid-cols-0 grid-cols--1 grid-cols-1001 grid-cols-none col-span-2.5),
        do: assert(Hob.Tailwind.normalize(class).unknown == [class])
  end

  test "knows the rest that GPUI can do" do
    for {class, style} <- [
          {"self-end", [align_self: :end]},
          {"content-between", [align_content: :between]},
          {"aspect-square", [aspect_ratio: 1.0]},
          {"aspect-3/2", [aspect_ratio: 1.5]},
          {"aspect-[4/3]", [aspect_ratio: 4 / 3]},
          {"line-clamp-2", [line_clamp: 2]},
          {"font-thin", [font_weight: :thin]},
          {"cursor-grab", [cursor: :grab]},
          {"cursor-col-resize", [cursor: :col_resize]}
        ],
        do: assert(Hob.Tailwind.normalize(class) == %{style: style, unknown: []}, class)

    for class <- ~w(aspect-auto aspect-0/2 aspect-3 line-clamp-0),
        do: assert(Hob.Tailwind.normalize(class).unknown == [class])
  end

  test "every name in a style is one that the schema knows" do
    for class <- Hob.Tailwind.fixed(),
        {name, value} when is_atom(value) and value not in [true, :auto, :scroll] <-
          Hob.Tailwind.normalize(class).style,
        spec = Enum.find(Hob.Schema.style_specs(), &(&1.name == name)),
        {:enum_methods, methods} <- [spec.render] do
      assert List.keymember?(methods, Atom.to_string(value), 0), class
    end

    for class <- Hob.Tailwind.fixed(),
        {name, _value} <- Hob.Tailwind.normalize(class).style,
        do: assert(name in Hob.Schema.styles(), class)
  end

  test "a border and a corner can't be less than nothing" do
    for class <-
          ~w(border-[-5px] border-t-[-5px] border-x-[-1px] border--2 rounded-[-5px] rounded-t-[-4px] rounded-tl-[-4px]),
        do: assert(Hob.Tailwind.normalize(class) == %{style: [], unknown: [class]})

    assert Hob.Tailwind.normalize("border-t-[0px] rounded-tl-[0px]").unknown == []
  end

  test "in the dark a border, a corner or a margin for the whole replaces a part of the light one" do
    dark = fn classes ->
      Hob.Tailwind.normalize(classes).style |> Keyword.fetch!(:dark) |> Enum.sort()
    end

    for {both, alone} <- [
          {"border-b-4 dark:border-2", "border-2"},
          {"border-l-4 border-t dark:border-x-2", "border-t border-x-2"},
          {"rounded-tl-lg rounded-b-sm dark:rounded", "rounded"},
          {"rounded-tl-lg rounded-br-sm dark:rounded-t-none", "rounded-br-sm rounded-t-none"},
          {"overflow-y-auto dark:overflow-hidden", "overflow-hidden"},
          {"-mt-2 ml-auto dark:m-1", "m-1"},
          {"col-span-full dark:col-span-2", "col-span-2"},
          {"w-4 h-4 dark:w-auto", "h-4 w-auto"},
          {"dark:space-y-2", "space-y-2"},
          {"space-y-2 dark:grid", "space-y-2 grid"}
        ],
        do: assert(dark.(both) == Enum.sort(Hob.Tailwind.normalize(alone).style), both)

    assert Hob.Tailwind.normalize("w-4 dark:w-auto").unknown == []
  end

  test "a margin may be auto, a part or negative" do
    for {class, key} <- [
          {"m", :margin},
          {"mx", :margin_x},
          {"my", :margin_y},
          {"mt", :margin_top},
          {"mr", :margin_right},
          {"mb", :margin_bottom},
          {"ml", :margin_left}
        ] do
      assert Hob.Tailwind.normalize("#{class}-auto") == %{style: [{key, :auto}], unknown: []}
      assert Hob.Tailwind.normalize("#{class}-2") == %{style: [{key, {:px, 8.0}}], unknown: []}
      assert Hob.Tailwind.normalize("-#{class}-2") == %{style: [{key, {:px, -8.0}}], unknown: []}
      assert Hob.Tailwind.normalize("#{class}-1/2").style == [{key, {:fraction, 0.5}}]
    end
  end

  test "knows Tailwind's other names and sizes" do
    for {class, style} <- [
          {"text-4xl", [font_size: {:px, 36.0}]},
          {"text-9xl", [font_size: {:px, 128.0}]},
          {"max-w-md", [max_width: {:px, 448.0}]},
          {"w-3xs", [width: {:px, 256.0}]},
          {"w-px", [width: {:px, 1.0}]},
          {"p-px", [padding: {:px, 1.0}]},
          {"leading-6", [line_height: {:px, 24.0}]},
          {"leading-[18px]", [line_height: {:px, 18.0}]},
          {"w-[20rem]", [width: {:px, 320.0}]},
          {"text-[1.5rem]", [font_size: {:px, 24.0}]},
          {"text-nowrap", [white_space: :nowrap]},
          {"flex-grow", [flex_grow: 1.0]},
          {"flex-shrink-0", [flex_shrink: 0.0]},
          {"w-4 w-auto", [width: :auto]},
          {"size-4 size-auto p-1", [width: :auto, height: :auto, padding: {:px, 4.0}]},
          {"max-w-md max-w-none", [max_width: :none]}
        ],
        do: assert(Hob.Tailwind.normalize(class) == %{style: style, unknown: []}, class)

    for class <- ~w(h-md max-h-lg max-w-auto h-none p-none),
        do: assert(Hob.Tailwind.normalize(class).unknown == [class])
  end

  test "space-x and space-y are the gap of a row and of a column" do
    for {classes, style} <- [
          {"space-y-4", %{gap_y: {:px, 16.0}, display: :flex, flex_direction: :column}},
          {"space-x-2 p-1",
           %{gap_x: {:px, 8.0}, display: :flex, flex_direction: :row, padding: {:px, 4.0}}},
          {"flex space-x-2", %{gap_x: {:px, 8.0}, display: :flex}},
          {"space-y-4 flex", %{gap_y: {:px, 16.0}, display: :flex}},
          {"flex-col-reverse space-y-4",
           %{gap_y: {:px, 16.0}, display: :flex, flex_direction: :column_reverse}},
          {"hidden space-y-4", %{gap_y: {:px, 16.0}, display: :none}}
        ] do
      assert %{style: normalized, unknown: []} = Hob.Tailwind.normalize(classes)
      assert Map.new(normalized) == style, classes
    end

    assert Hob.Tailwind.normalize("space-y-wide").unknown == ["space-y-wide"]
  end

  test "normalizes native cursor behavior" do
    for {class, expected} <- [
          {"cursor-default", :default},
          {"cursor-pointer", :pointer},
          {"cursor-text", :text},
          {"cursor-move", :move},
          {"cursor-not-allowed", :not_allowed}
        ] do
      assert %{style: [cursor: ^expected], unknown: []} = Hob.Tailwind.normalize(class)
    end
  end

  test "normalizes numeric scales and safe arbitrary values" do
    assert %{
             style: [
               gap: {:px, 6.0},
               padding: {:px, 28.0},
               width: {:px, 500.0},
               height: {:fraction, 0.5},
               font_size: {:px, 13.0},
               line_height: {:px, 18.0},
               opacity: 0.65,
               background: {:rgb, 0x101828},
               color: {:rgb, 0x94A3B8},
               border_radius: {:px, 5.0}
             ],
             unknown: []
           } =
             Hob.Tailwind.normalize(
               "gap-1.5 p-7 w-[500px] h-[50%] text-[13px] leading-[18px] " <>
                 "opacity-[0.65] bg-[#101828] text-[#94a3b8] rounded-[5px]"
             )
  end

  test "normalizes column and row gaps on their own" do
    assert %{style: [gap_x: {:px, 10.0}, gap_y: {:px, 6.0}], unknown: []} =
             Hob.Tailwind.normalize("gap-x-[10px] gap-y-1.5")

    assert %{style: [gap: {:px, 16.0}, gap_x: {:px, 8.0}], unknown: []} =
             Hob.Tailwind.normalize("gap-4 gap-x-2")

    assert %{style: [], unknown: ["gap-x-wide"]} = Hob.Tailwind.normalize("gap-x-wide")
  end

  test "normalizes the complete pinned Tailwind palette" do
    assert Hob.Tailwind.Palette.tailwind_version() == "3.4.17"
    assert map_size(Hob.Tailwind.Palette.colors()) == 245

    for family <-
          ~w(slate gray zinc neutral stone red orange amber yellow lime green emerald teal cyan sky blue indigo violet purple fuchsia pink rose),
        shade <- ~w(50 100 200 300 400 500 600 700 800 900 950) do
      assert {:ok, {:rgb, rgb}} = Hob.Tailwind.Palette.fetch("#{family}-#{shade}")
      assert rgb in 0..0xFFFFFF
    end

    assert Hob.Tailwind.Palette.fetch!("slate-950") == {:rgb, 0x020617}
    assert Hob.Tailwind.Palette.fetch!("white") == {:rgb, 0xFFFFFF}
    assert Hob.Tailwind.Palette.fetch!("transparent") == {:rgba, 0x00000000}
  end

  test "normalizes named colors with deterministic alpha modifiers" do
    assert %{style: style, unknown: []} =
             Hob.Tailwind.normalize("bg-black/40 text-slate-300/70 border-white/5")

    assert style == [
             background: {:rgba, 0x00000066},
             color: {:rgba, 0xCBD5E1B3},
             border_color: {:rgba, 0xFFFFFF0D}
           ]
  end

  test "a colour of the theme keeps its name, with its opacity" do
    classes = "bg-background text-muted-foreground/70 border-input hover:bg-accent/50"
    assert %{style: style, unknown: []} = Hob.Tailwind.normalize(classes)

    assert style == [
             background: {:theme, :background, 100},
             color: {:theme, :muted_foreground, 70},
             border_color: {:theme, :input, 100},
             states: %{hover: %{background: {:theme, :accent, 50}}}
           ]

    for color <- Hob.Theme.colors(), prefix <- ~w(bg text border) do
      name = color |> Atom.to_string() |> String.replace("_", "-")
      assert %{style: [_one], unknown: []} = Hob.Tailwind.normalize("#{prefix}-#{name}")
    end

    wrong = ~w(bg-mutd text-muted_foreground bg-danger bg-muted/101)
    assert %{style: [], unknown: ^wrong} = Hob.Tailwind.normalize(Enum.join(wrong, " "))
  end

  describe "dark:" do
    defp modes(classes) do
      assert %{style: style, unknown: []} = Hob.Tailwind.normalize(classes)
      {dark, light} = Keyword.pop(style, :dark)
      # What the native side relies on.
      if dark, do: assert({:dark, _style} = List.last(style))
      {light, dark}
    end

    test "has the whole style of a dark app beside the light one" do
      assert modes("p-4 bg-white dark:bg-slate-900 dark:flex") ==
               {[padding: {:px, 16.0}, background: {:rgb, 0xFFFFFF}],
                [padding: {:px, 16.0}, background: {:rgb, 0x0F172A}, display: :flex]}

      assert {[background: _white], nil} = modes("bg-white")
      assert {[], [display: :none]} = modes("dark:hidden")
    end

    test "counts over a light class, wherever it stands" do
      assert {_light, [width: {:px, 8.0}]} = modes("dark:w-2 w-4")
      # And the whole over its parts, but not a part over another.
      assert {_light, [padding: {:px, 8.0}]} = modes("px-4 pt-1 dark:p-2")
      {_light, dark} = modes("pt-1 dark:px-2")
      assert Enum.sort(dark) == [padding_top: {:px, 4.0}, padding_x: {:px, 8.0}]
    end

    test "takes a state before or after it, over the light one" do
      for both <- ["dark:hover:bg-black", "hover:dark:bg-black"] do
        {light, dark} = modes("hover:bg-white hover:opacity-50 " <> both)
        assert light == [states: %{hover: %{background: {:rgb, 0xFFFFFF}, opacity: 0.5}}]
        assert dark == [states: %{hover: %{background: {:rgb, 0}, opacity: 0.5}}]
      end

      {_light, dark} = modes("hover:bg-white dark:bg-black")
      assert dark == [states: %{hover: %{background: {:rgb, 0xFFFFFF}}}, background: {:rgb, 0}]
    end

    test "takes every class but a group" do
      for class <-
            ~w(w-1/2 font-bold rounded-lg text-lg border shadow-none gap-x-2 truncate leading-tight
                      visible text-muted-foreground bg-[#0f172acc]/80 min-w-0 flex-1 cursor-pointer) do
        assert %{style: [_one | _] = style, unknown: []} = Hob.Tailwind.normalize(class)
        assert modes("dark:" <> class) == {[], style}
      end

      for wrong <- [
            "dark:group",
            "dark:group/a",
            "dark:bg-mutd",
            "dark:hover:flex",
            "dark:dark:flex",
            "dark:"
          ] do
        assert %{style: style, unknown: [^wrong]} = Hob.Tailwind.normalize("flex " <> wrong)
        assert Keyword.delete(style, :dark) == [display: :flex]
      end
    end
  end

  test "normalizes bounded arbitrary RGB and RGBA colors" do
    assert %{style: style, unknown: []} =
             Hob.Tailwind.normalize("bg-[#abc] text-[#abcd] border-[#0f172a] bg-[#0f172acc]/80")

    assert style == [
             color: {:rgba, 0xAABBCCDD},
             border_color: {:rgb, 0x0F172A},
             background: {:rgba, 0x0F172AA3}
           ]
  end

  test "preserves malformed color classes" do
    classes =
      "bg-red-500/101 text-slate-300/-1 border-white/foo bg-[#12] text-[#xyz] " <>
        "border-[#0f172a]extra bg-not-a-color"

    assert %{style: [], unknown: unknown} = Hob.Tailwind.normalize(classes)
    assert unknown == String.split(classes)
  end

  test "normalizes colors used by the counter example" do
    assert %{style: [background: {:rgb, 0x0F172A}], unknown: []} =
             Hob.Tailwind.normalize("bg-slate-900")

    assert %{style: [background: {:rgb, 0x2563EB}], unknown: []} =
             Hob.Tailwind.normalize("bg-blue-600")
  end

  test "normalizes expanded layout, typography, and box styles" do
    assert %{style: style, unknown: []} =
             Hob.Tailwind.normalize(
               "grid flex-row-reverse flex-wrap grow shrink-0 items-stretch justify-between " <>
                 "font-semibold leading-tight opacity-75 px-4 mb-2 min-w-10 max-h-12 " <>
                 "border border-red-500"
             )

    assert style == [
             display: :grid,
             flex_direction: :row_reverse,
             flex_wrap: :wrap,
             flex_grow: 1.0,
             flex_shrink: 0.0,
             align_items: :stretch,
             justify_content: :between,
             font_weight: :semibold,
             line_height: {:px, 20.0},
             opacity: 0.75,
             padding_x: {:px, 16.0},
             margin_bottom: {:px, 8.0},
             min_width: {:px, 40.0},
             max_height: {:px, 48.0},
             border_width: {:px, 1.0},
             border_color: {:rgb, 0xEF4444}
           ]
  end

  test "every normalized style is supported by the native schema" do
    classes =
      "flex block grid hidden flex-col-reverse flex-wrap grow shrink-0 items-baseline " <>
        "justify-evenly font-bold leading-normal opacity-50 p-2 px-3 mt-1 w-full h-full " <>
        "min-w-6 max-h-8 border border-blue-500 rounded-lg bg-slate-900 text-white"

    assert %{style: styles} = Hob.Tailwind.normalize(classes)
    assert Enum.all?(Keyword.keys(styles), &(&1 in Hob.Schema.styles()))
  end

  test "preserves unsupported classes exactly" do
    assert %{
             style: [display: :flex],
             unknown: ["hover:p-2", "w-[calc(100%-1rem)]", "card"]
           } = Hob.Tailwind.normalize("flex hover:p-2 w-[calc(100%-1rem)] card")
  end

  describe "state variants" do
    test "each variant collects its paint into the states style" do
      assert %{style: style, unknown: []} =
               Hob.Tailwind.normalize(
                 "bg-white hover:bg-slate-100 hover:text-blue-600 active:bg-slate-200 " <>
                   "focus:border-blue-500 focus-visible:opacity-80 focus-within:bg-blue-50 " <>
                   "group-hover:visible group-active:text-white"
               )

      assert style[:background] == {:rgb, 0xFFFFFF}

      assert style[:states] == %{
               hover: %{background: {:rgb, 0xF1F5F9}, color: {:rgb, 0x2563EB}},
               active: %{background: {:rgb, 0xE2E8F0}},
               focus: %{border_color: {:rgb, 0x3B82F6}},
               focus_visible: %{opacity: 0.8},
               focus_within: %{background: {:rgb, 0xEFF6FF}},
               group_hover: %{visibility: :visible},
               group_active: %{color: {:rgb, 0xFFFFFF}}
             }
    end

    test "group marks the group; named groups and their variants carry the name" do
      assert %{style: [group: true], unknown: []} = Hob.Tailwind.normalize("group")
      assert %{style: [group: "row"], unknown: []} = Hob.Tailwind.normalize("group/row")

      assert %{style: [visibility: :hidden, states: states], unknown: []} =
               Hob.Tailwind.normalize(
                 "invisible group-hover/row:visible group-active/row:bg-black/50"
               )

      assert states == %{
               {:group_hover, "row"} => %{visibility: :visible},
               {:group_active, "row"} => %{background: {:rgba, 0x00000080}}
             }
    end

    test "layout and other non-paint classes in a variant are unsupported" do
      classes = ~w(hover:p-2 hover:border-2 focus:w-4 active:text-sm hover:hidden hover:group)

      assert %{style: [], unknown: ^classes} = Hob.Tailwind.normalize(Enum.join(classes, " "))
    end

    test "unknown variants, stacked variants, bad group names and a second group are unsupported" do
      assert %{style: [], unknown: ["disabled:bg-white", "hover:focus:bg-white"]} =
               Hob.Tailwind.normalize("disabled:bg-white hover:focus:bg-white")

      assert %{style: [], unknown: ["group/a.b", "group-hover/:bg-white"]} =
               Hob.Tailwind.normalize("group/a.b group-hover/:bg-white")

      assert %{style: [states: %{group_hover: %{visibility: :visible}}], unknown: [second]} =
               Hob.Tailwind.normalize("group-hover:visible group-hover/row:bg-white")

      assert second == "group-hover/row:bg-white"
    end

    test "every state style is supported by the native schema" do
      assert %{style: style} = Hob.Tailwind.normalize("group invisible hover:bg-white")
      assert Enum.all?(Keyword.keys(style), &(&1 in Hob.Schema.styles()))
    end

    test "the strict policy names what a state variant takes" do
      Application.put_env(:hob, :unknown_classes, :error)

      assert_raise ArgumentError,
                   ~r/hob has no class hover:p-2: .*takes one class that only paints.*background, color, border_color, opacity, visibility/,
                   fn -> Hob.Tailwind.handle_unknown!(["hover:p-2"]) end
    end
  end

  test "describes state styles for agents" do
    assert Hob.StateStyle.describe(%{
             :hover => %{background: {:rgb, 0xF1F5F9}, opacity: 0.5},
             {:group_hover, "row"} => %{visibility: :visible, color: {:rgba, 0x11223380}}
           }) == %{
             "hover" => %{background: "#f1f5f9", opacity: 0.5},
             "group-hover/row" => %{visibility: :visible, color: "#11223380"}
           }

    assert Hob.StateStyle.describe(%{}) == nil
  end

  test "the class cache outlives the process that first used it" do
    # Starts from no cache (nothing else runs during a synchronous test), so the
    # short-lived process below is the one that needs it made. Stopping the table's owner
    # takes the table with it.
    with owner when is_pid(owner) <- :ets.info(Hob.Tailwind.Cache, :owner) do
      ref = Process.monitor(owner)
      Process.exit(owner, :kill)
      assert_receive {:DOWN, ^ref, :process, ^owner, :killed}
    end

    classes = "flex cache-owner-#{System.unique_integer([:positive])}"
    {pid, ref} = spawn_monitor(fn -> Hob.Tailwind.normalize(classes) end)
    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}

    assert [{^classes, %{style: [display: :flex]}}] =
             :ets.lookup(Hob.Tailwind.Cache, classes)
  end
end
