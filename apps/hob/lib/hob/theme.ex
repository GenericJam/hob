defmodule Hob.Theme do
  @moduledoc """
  The colours an app has by name. They are others in the light and in the dark.

  ## In a class

  `bg-`, `text-` and `border-` take them, as in shadcn: `bg-background`, `text-muted-foreground`,
  `border-border`, `hover:bg-accent`, `bg-primary/90`. What is drawn with one changes by itself when the
  app turns light or dark. In a style they are `{:theme, :muted, 100}`, with the opacity in percent.

  | Name | For |
  |---|---|
  | `background`, `foreground` | the window, and the text on it |
  | `card`, `card-foreground` | a box on the window. The background's colours, unless the app gives it some |
  | `popover`, `popover-foreground` | what opens over the window |
  | `muted`, `muted-foreground` | a quiet surface, and text that matters less, on any of those above |
  | `primary`, `primary-foreground` | what matters most |
  | `secondary`, `secondary-foreground` | what matters less |
  | `accent`, `accent-foreground` | what the pointer is over, or what is chosen |
  | `destructive`, `success`, `warning`, `info`, each with its `-foreground` | as a surface, or as text on the window |
  | `border`, `input`, `ring` | lines, the border of a field, and the mark of the focus |

  A text in a name's `-foreground` can be read on it, with a contrast of 4.5 to 1 in the default
  colours.

  ## Colours of the app's own

  The option `:theme_colors` of `Hob.Windows` and `Hob.Display.Native` has them for each mode:
  `%{light: %{primary: 0x0F766E}, dark: %{primary: 0x2DD4BF}}`. The names are `option_names/0`. Here
  `destructive` is called `danger`, as in the components; both are taken.
  """

  # `apps/hob/native/src/theme.rs` has the same.
  @colors ~w(
    background foreground card card_foreground popover popover_foreground
    primary primary_foreground secondary secondary_foreground muted muted_foreground
    accent accent_foreground destructive destructive_foreground success success_foreground
    warning warning_foreground info info_foreground border input ring
  )a
  @by_class Map.new(@colors, &{String.replace(Atom.to_string(&1), "_", "-"), &1})

  # 0xRRGGBBAA, as `apps/hob/native/src/theme.rs` has them: `theme_names_test.exs` of hob_native
  # compares them in a real window.
  @default %{
    light: %{
      background: 0xFFFFFFFF,
      foreground: 0x0A0A0AFF,
      card: 0xFFFFFFFF,
      card_foreground: 0x0A0A0AFF,
      popover: 0xFFFFFFFF,
      popover_foreground: 0x0A0A0AFF,
      primary: 0x171717FF,
      primary_foreground: 0xFAFAFAFF,
      secondary: 0xE5E5E5FF,
      secondary_foreground: 0x171717FF,
      muted: 0xF5F5F5FF,
      muted_foreground: 0x6B6B6BFF,
      accent: 0xF5F5F5FF,
      accent_foreground: 0x171717FF,
      destructive: 0xDC2626FF,
      destructive_foreground: 0xFAFAFAFF,
      success: 0x15803DFF,
      success_foreground: 0xFAFAFAFF,
      warning: 0xB45309FF,
      warning_foreground: 0xFAFAFAFF,
      info: 0x0E7490FF,
      info_foreground: 0xFAFAFAFF,
      border: 0xE5E5E5FF,
      input: 0xE5E5E5FF,
      ring: 0x737373FF
    },
    dark: %{
      background: 0x0A0A0AFF,
      foreground: 0xFAFAFAFF,
      card: 0x0A0A0AFF,
      card_foreground: 0xFAFAFAFF,
      popover: 0x0A0A0AFF,
      popover_foreground: 0xFAFAFAFF,
      primary: 0xFAFAFAFF,
      primary_foreground: 0x171717FF,
      secondary: 0x262626FF,
      secondary_foreground: 0xFAFAFAFF,
      muted: 0x262626FF,
      muted_foreground: 0xA3A3A3FF,
      accent: 0x262626FF,
      accent_foreground: 0xFAFAFAFF,
      destructive: 0xF87171FF,
      destructive_foreground: 0x0A0A0AFF,
      success: 0x4ADE80FF,
      success_foreground: 0x0A0A0AFF,
      warning: 0xFACC15FF,
      warning_foreground: 0x0A0A0AFF,
      info: 0x22D3EEFF,
      info_foreground: 0x0A0A0AFF,
      border: 0x262626FF,
      input: 0x2F2F2FFF,
      ring: 0x737373FF
    }
  }

  # What a colour is where the app gives only another one.
  @from %{
    card: :background,
    card_foreground: :foreground,
    accent: :secondary,
    accent_foreground: :secondary_foreground
  }

  # `native/src/theme_colors.rs` of hob_native maps each to what it colours.
  @names ~w(
    background foreground border input ring caret selection
    card card_foreground
    primary primary_foreground secondary secondary_foreground muted muted_foreground
    accent accent_foreground popover popover_foreground danger danger_foreground progress_bar overlay
    scrollbar scrollbar_thumb scrollbar_thumb_hover
    table_head table_head_foreground table_head_border table_row_border
    table_selected table_selected_foreground table_selected_border
  )a

  @also_called %{destructive: :danger, destructive_foreground: :danger_foreground}

  @typedoc "A colour's name, as in `{:theme, name, percent}`."
  @type color :: atom()

  @none %{colors: [], overlay_opacity: nil}

  @type mode_colors :: %{
          colors: [{String.t(), 0..0xFFFFFF}],
          overlay_opacity: float() | nil
        }
  @typedoc "`:theme_colors`, checked, as the native side takes them."
  @type t :: %{light: mode_colors(), dark: mode_colors()}

  @doc "The colours a class can name."
  @spec colors() :: [color()]
  def colors, do: @colors

  @doc "The colour a class calls `name`, such as `\"muted-foreground\"`."
  @spec fetch(String.t()) :: {:ok, color()} | :error
  def fetch(name), do: Map.fetch(@by_class, name)

  @doc "A colour of a style as a class has it: `\"muted/50\"`."
  @spec to_class({:theme, color(), 0..100}) :: String.t()
  def to_class({:theme, color, percent}) do
    name = color |> Atom.to_string() |> String.replace("_", "-")
    if percent == 100, do: name, else: "#{name}/#{percent}"
  end

  @doc "Returns a style's `{:theme, name, percent}` if it is right, and raises otherwise."
  @spec check!(tuple()) :: {:theme, color(), 0..100}
  def check!({:theme, color, percent} = named)
      when color in @colors and is_integer(percent) and percent in 0..100,
      do: named

  def check!({:theme, color, percent}) when color in @colors do
    raise ArgumentError,
          "the opacity of {:theme, #{inspect(color)}, #{inspect(percent)}} must be a whole number " <>
            "from 0 to 100"
  end

  def check!(other) do
    raise ArgumentError,
          "#{inspect(other)} is no colour of the theme. It is {:theme, name, percent}, with one of " <>
            Enum.map_join(@colors, ", ", &inspect/1)
  end

  @typedoc "Each colour in one mode, as 0xRRGGBBAA."
  @type palette :: %{color() => 0..0xFFFFFFFF}

  @doc "The colours of a mode, with the app's own (`parse/1`) over the default ones."
  @spec palette(:light | :dark, t()) :: palette()
  def palette(mode, colors) do
    given = Map.new(colors[mode].colors)
    given = fn name -> given[Atom.to_string(Map.get(@also_called, name, name))] end

    Map.new(@default[mode], fn {name, default} ->
      case given.(name) || (@from[name] && given.(@from[name])) do
        nil -> {name, default}
        rgb -> {name, rgb * 256 + 255}
      end
    end)
  end

  @doc "What a colour of a style is in `palette`, as 0xRRGGBBAA."
  @spec drawn({:theme, color(), 0..100}, palette()) :: 0..0xFFFFFFFF
  def drawn({:theme, color, percent}, palette) do
    <<rgb::24, alpha>> = <<Map.fetch!(palette, color)::32>>
    rgb * 256 + div(alpha * percent + 50, 100)
  end

  @doc """
  A tree as it is drawn in a mode: each style with `dark:` classes is the one of that mode.

  It takes what `Hob.Element.to_payload/1` makes, and leaves everything else alone.
  """
  @spec tree_in(term(), :light | :dark) :: term()
  def tree_in(%{attrs: attrs, children: children} = node, mode)
      when is_map(attrs) and is_list(children) do
    attrs =
      case attrs do
        %{style: [_ | _] = style} -> %{attrs | style: style_in(style, mode)}
        _none -> attrs
      end

    %{node | attrs: attrs, children: Enum.map(children, &tree_in(&1, mode))}
  end

  def tree_in(other, _mode), do: other

  defp style_in(style, mode) do
    case {Keyword.pop(style, :dark), mode} do
      {{nil, style}, _mode} -> style
      {{dark, _light}, :dark} -> dark
      {{_dark, light}, :light} -> light
    end
  end

  @doc """
  The named colours of a style, for a person or an agent to read: each with its name and what it is
  in `palette`, as in `%{background: "muted #f5f5f5"}`. `nil` if it has none.
  """
  @spec describe(Enumerable.t(), palette()) :: %{atom() => String.t()} | nil
  def describe(style, palette) do
    # An encoded tree has a list for the tuple.
    named =
      for {key, color} <- style,
          [:theme, name, percent] <- [if(is_tuple(color), do: Tuple.to_list(color), else: color)],
          into: %{},
          do: {key, text({:theme, name, percent}, palette)}

    if named != %{}, do: named
  end

  @doc "One named colour of a style as `describe/2` writes it."
  @spec text({:theme, color(), 0..100}, palette()) :: String.t()
  def text(color, palette) do
    <<rgb::binary-size(6), alpha::binary-size(2)>> =
      color
      |> drawn(palette)
      |> Integer.to_string(16)
      |> String.downcase()
      |> String.pad_leading(8, "0")

    "#{to_class(color)} ##{rgb}#{if alpha != "ff", do: alpha}"
  end

  @doc "The names `:theme_colors` can give a colour."
  @spec option_names() :: [atom()]
  def option_names, do: @names

  @doc "Whether neither mode has a colour or overlay opacity of the application's own."
  @spec none?(t()) :: boolean()
  def none?(colors), do: colors == %{light: @none, dark: @none}

  @doc "Checks the option and returns each mode's colours as the native library takes them."
  @spec parse(term()) :: {:ok, t()} | {:error, {:invalid_theme_colors, String.t()}}
  def parse(nil), do: {:ok, %{light: @none, dark: @none}}

  def parse(modes) when is_map(modes) and not is_struct(modes) do
    with :ok <- check_modes(Map.keys(modes) -- [:light, :dark]),
         {:ok, light} <- parse_mode(:light, Map.get(modes, :light, %{})),
         {:ok, dark} <- parse_mode(:dark, Map.get(modes, :dark, %{})),
         do: {:ok, %{light: light, dark: dark}}
  end

  def parse(other),
    do: invalid("expected a map with :light and :dark colours, got: #{inspect(other)}")

  defp check_modes([]), do: :ok

  defp check_modes([mode | _rest]),
    do: invalid("unknown mode #{inspect(mode)}, expected :light or :dark")

  defp parse_mode(mode, given) when is_map(given) and not is_struct(given) do
    twice = Enum.find(@also_called, fn {name, other} -> given[name] && given[other] end)
    given = Map.new(given, fn {name, color} -> {Map.get(@also_called, name, name), color} end)

    case twice || Enum.find_value(given, &problem/1) do
      {name, other} ->
        invalid("#{mode}: #{inspect(name)} and #{inspect(other)} are the same colour")

      nil ->
        {:ok, mode_colors(Map.pop(given, :overlay_opacity))}

      problem ->
        invalid("#{mode}: #{problem}")
    end
  end

  defp parse_mode(mode, other),
    do: invalid("#{mode}: expected a map of colours, got: #{inspect(other)}")

  defp mode_colors({opacity, colors}) do
    %{
      colors: Enum.map(colors, fn {name, rgb} -> {Atom.to_string(name), rgb} end),
      overlay_opacity: opacity && opacity / 1
    }
  end

  defp problem({:overlay_opacity, opacity})
       when is_number(opacity) and opacity >= 0 and opacity <= 1,
       do: nil

  defp problem({:overlay_opacity, opacity}),
    do: ":overlay_opacity must be a number from 0.0 to 1.0, got: #{inspect(opacity)}"

  defp problem({name, _rgb}) when name not in @names do
    names = Enum.map_join(@names ++ [:overlay_opacity], ", ", &inspect/1)
    "unknown colour #{inspect(name)}, expected one of #{names}"
  end

  defp problem({_name, rgb}) when is_integer(rgb) and rgb in 0..0xFFFFFF, do: nil

  defp problem({name, rgb}),
    do: "#{inspect(name)} must be a colour from 0 to 0xFFFFFF, got: #{inspect(rgb)}"

  defp invalid(message), do: {:error, {:invalid_theme_colors, message}}
end
