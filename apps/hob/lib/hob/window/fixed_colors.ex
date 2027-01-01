defmodule Hob.Window.FixedColors do
  @moduledoc """
  Finds the backgrounds on which a text can't be read once the system is light, or dark.

  `bg-white` stays white. A text without a colour has that of the theme, which turns light in the dark.
  In development a window that follows the system says so, by the class.

  A control, such as a checkbox, has the theme's colour for its text in any case.

  Only what is sure is told: a text, or the label of a control, on a background with a colour of its own
  that covers what is behind it, and a contrast below 3 to 1 in one of the modes, by the default theme. A
  text with a colour on it or around it is the author's, and what is hidden nobody reads.
  """

  alias Hob.Tailwind.Palette
  alias Hob.Theme

  # Less opaque is a tint of what is behind it.
  @covers 0x80
  @least_contrast 3.0

  # Their text is the theme's, and stands on what is behind them.
  @controls [:ui_checkbox, :ui_radio_group]
  @plain_buttons [nil, "ghost"]

  @doc "The classes of the backgrounds in an encoded tree that are at fault, each with its sentence."
  @spec problems(term()) :: %{(class :: String.t()) => String.t()}
  def problems(tree) do
    # Of a text and a control on one background the control comes later, and is told.
    for mode <- [:dark, :light],
        {what, color} <- tree |> Theme.tree_in(mode) |> found(),
        contrast(rgb(color), text(mode)) < @least_contrast,
        into: %{} do
      class = class(color)
      {class, sentence(what, class, mode)}
    end
  end

  defp found(tree),
    do: tree |> find({nil, false}, MapSet.new()) |> Enum.sort_by(&elem(&1, 0), :desc)

  # Around an element: the fixed background, or nil, and whether its text has a colour.
  defp find(%{type: type, attrs: attrs, children: children}, {behind, colored?}, found) do
    style = attrs[:style] || []
    behind = fixed(style[:background], behind)

    cond do
      hidden?(style) -> found
      control?(type, attrs) -> put(found, :control, behind)
      component?(type) -> find_in(children, {nil, false}, found)
      true -> find_in(children, {behind, colored? or style[:color] != nil}, found)
    end
  end

  defp find(text, {behind, false}, found) when is_binary(text),
    do: if(String.trim(text) == "", do: found, else: put(found, :text, behind))

  defp find(_other, _around, found), do: found

  defp find_in(children, around, found), do: Enum.reduce(children, found, &find(&1, around, &2))

  defp put(found, _what, nil), do: found
  defp put(found, what, behind), do: MapSet.put(found, {what, behind})

  defp hidden?(style) do
    style[:display] == :none or style[:visibility] == :hidden or
      (is_number(style[:opacity]) and style[:opacity] == 0)
  end

  defp control?(:ui_button, attrs),
    do: attrs[:variant] in @plain_buttons and attrs[:label] not in [nil, ""]

  defp control?(type, _attrs), do: type in @controls

  defp component?(type), do: match?("ui_" <> _name, Atom.to_string(type))

  defp fixed([:rgb, rgb], _behind), do: {:rgb, rgb}
  defp fixed([:rgba, rgba], _behind) when rem(rgba, 256) >= @covers, do: {:rgba, rgba}
  defp fixed([:rgba, _rgba], behind), do: behind
  defp fixed(nil, behind), do: behind
  defp fixed(_named, _behind), do: nil

  defp text(mode) do
    {:ok, none} = Theme.parse(nil)
    rgb({:rgba, Theme.palette(mode, none).foreground})
  end

  defp rgb({:rgb, rgb}), do: rgb
  defp rgb({:rgba, rgba}), do: div(rgba, 256)

  defp contrast(one, other) do
    [darker, lighter] = Enum.sort([luminance(one), luminance(other)])
    (lighter + 0.05) / (darker + 0.05)
  end

  defp luminance(rgb) do
    <<red, green, blue>> = <<rgb::24>>
    0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  end

  defp linear(channel) do
    channel = channel / 255
    if channel <= 0.04045, do: channel / 12.92, else: :math.pow((channel + 0.055) / 1.055, 2.4)
  end

  # The tree has the colour, not the class. Of two names for one colour it is the first.
  defp class({:rgba, rgba} = color) do
    percent = round(rem(rgba, 256) * 100 / 255)

    case name({:rgb, rgb(color)}) do
      nil -> "bg-[#" <> hex(rgba, 8) <> "]"
      name -> "bg-#{name}/#{percent}"
    end
  end

  defp class({:rgb, rgb} = color), do: "bg-" <> (name(color) || "[#" <> hex(rgb, 6) <> "]")

  defp name(color) do
    Enum.find_value(Enum.sort(Palette.colors()), fn {name, known} -> known == color && name end)
  end

  defp hex(value, digits),
    do: value |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(digits, "0")

  defp sentence(what, class, mode) do
    turns = if mode == :dark, do: "light", else: "dark"

    {has, otherwise} =
      case what do
        :text ->
          beside = if mode == :dark, do: "text-slate-900", else: "text-slate-50"
          {"a text on it has no colour", "give the text a colour too (#{class} #{beside}), or "}

        :control ->
          {"a control on it has the theme's text", ""}
      end

    for_the_dark =
      if mode == :dark, do: "#{class} dark:bg-slate-900", else: "bg-white dark:#{class}"

    "#{class} stays as it is, but #{has}, so that turns #{turns} with a #{mode} system and can't be " <>
      "read. Write bg-card or bg-background, or one for each mode (#{for_the_dark}), or " <>
      "#{otherwise}fix the app's appearance (:light or " <>
      ":dark, Hob.Windows). A window that picks its classes by the appearance can ignore this"
  end
end
