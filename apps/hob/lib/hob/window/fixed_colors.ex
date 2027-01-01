defmodule Hob.Window.FixedColors do
  @moduledoc """
  Finds the backgrounds on which a text can't be read once the system is light, or dark.

  `bg-white` stays white. A text without a colour has that of the theme, which turns light in the dark.
  In development a window that follows the system says so, by the class.

  Only what is sure is told: a text, on a background with a colour of its own that covers what is
  behind it, with no text colour on the text or on anything around it, and a contrast below 3 to 1 in one of
  the modes, by the default theme. Components are left out, for they draw surfaces of their own.
  """

  alias Hob.Tailwind.Palette
  alias Hob.Theme

  # Less opaque is a tint of what is behind it.
  @covers 0x80
  @least_contrast 3.0

  @doc "The classes of the backgrounds in an encoded tree that are at fault, each with its sentence."
  @spec problems(term()) :: %{(class :: String.t()) => String.t()}
  def problems(tree) do
    for color <- tree |> backgrounds(nil, MapSet.new()),
        mode = unreadable_in(color),
        into: %{} do
      class = class(color)
      {class, sentence(class, mode)}
    end
  end

  # `behind` is the fixed background around an element, or nil if there is none or its text has a
  # colour.
  defp backgrounds(%{type: type, attrs: attrs, children: children}, behind, found) do
    behind = behind(type, attrs[:style] || [], behind)

    if behind == :colored,
      do: found,
      else: Enum.reduce(children, found, &backgrounds(&1, behind, &2))
  end

  defp backgrounds(text, behind, found) when is_binary(text) and behind != nil do
    if String.trim(text) == "", do: found, else: MapSet.put(found, behind)
  end

  defp backgrounds(_other, _behind, found), do: found

  # The text inside inherits a colour, so nothing in there is of interest.
  defp behind(type, style, behind) do
    cond do
      style[:color] != nil -> :colored
      component?(type) -> nil
      true -> fixed(style[:background], behind)
    end
  end

  defp component?(type), do: match?("ui_" <> _name, Atom.to_string(type))

  defp fixed([:rgb, rgb], _behind), do: {:rgb, rgb}
  defp fixed([:rgba, rgba], _behind) when rem(rgba, 256) >= @covers, do: {:rgba, rgba}
  defp fixed([:rgba, _rgba], behind), do: behind
  defp fixed(nil, behind), do: behind
  defp fixed(_named, _behind), do: nil

  defp unreadable_in(background) do
    Enum.find([:light, :dark], fn mode ->
      {:ok, none} = Theme.parse(nil)
      <<text::24, _alpha>> = <<Theme.palette(mode, none).foreground::32>>
      contrast(rgb(background), text) < @least_contrast
    end)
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
  defp class(color) do
    case Enum.find(Enum.sort(Palette.colors()), fn {_name, known} -> known == color end) do
      {name, _color} -> "bg-" <> name
      nil -> "bg-[#" <> hex(color) <> "]"
    end
  end

  defp hex({unit, value}) do
    digits = if unit == :rgb, do: 6, else: 8
    value |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(digits, "0")
  end

  defp sentence(class, mode) do
    {text, beside} =
      if mode == :dark, do: {"light", "text-slate-900"}, else: {"dark", "text-slate-50"}

    "#{class} stays as it is, but a text on it has no colour, so it turns #{text} with a #{mode} " <>
      "system and can't be read. Write bg-background, or give the text a colour too " <>
      "(#{class} #{beside}), or keep the app as it is with appearance: :light or :dark of Hob.Windows"
  end
end
