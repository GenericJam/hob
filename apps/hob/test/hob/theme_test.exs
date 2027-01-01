defmodule Hob.ThemeTest do
  use ExUnit.Case, async: true

  alias Hob.Theme

  @none %{colors: [], overlay_opacity: nil}

  test "no colours are none in either mode" do
    for option <- [nil, %{}, %{light: %{}}] do
      assert {:ok, colors} = Theme.parse(option)
      assert colors == %{light: @none, dark: @none}
      assert Theme.none?(colors)
    end
  end

  test "each mode's colours are kept apart, by name" do
    assert {:ok, colors} =
             Theme.parse(%{
               light: %{primary: 0x0F766E, overlay_opacity: 1},
               dark: %{primary: 0, table_selected: 0xFFFFFF}
             })

    refute Theme.none?(colors)
    assert colors.light == %{colors: [{"primary", 0x0F766E}], overlay_opacity: 1.0}

    assert %{colors: dark, overlay_opacity: nil} = colors.dark
    assert Enum.sort(dark) == [{"primary", 0}, {"table_selected", 0xFFFFFF}]
  end

  test "an overlay opacity alone is something the application gave" do
    assert {:ok, colors} = Theme.parse(%{dark: %{overlay_opacity: 0.5}})
    assert colors == %{light: @none, dark: %{colors: [], overlay_opacity: 0.5}}
    refute Theme.none?(colors)
  end

  test "an unknown name is an error naming it and the mode" do
    assert message(%{light: %{primary: 0}, dark: %{primry: 0}}) =~
             "dark: unknown colour :primry, expected one of :background,"

    assert message(%{light: %{"primary" => 0}}) =~ ~s(unknown colour "primary")
  end

  test "a value that isn't 0xRRGGBB is an error naming the colour" do
    for value <- [-1, 0x1000000, 1.0, "#0F766E", nil, {15, 118, 110}] do
      assert message(%{light: %{input: value}}) ==
               "light: :input must be a colour from 0 to 0xFFFFFF, got: #{inspect(value)}"
    end
  end

  test "an overlay opacity outside 0.0..1.0 is an error naming it" do
    for value <- [-0.1, 1.1, 50, "0.5", nil] do
      assert message(%{dark: %{overlay_opacity: value}}) ==
               "dark: :overlay_opacity must be a number from 0.0 to 1.0, got: #{inspect(value)}"
    end
  end

  test "anything but maps of :light and :dark colours is an error" do
    assert message(%{lihgt: %{}}) == "unknown mode :lihgt, expected :light or :dark"
    assert message(primary: 0) =~ "expected a map with :light and :dark colours"
    assert message(%{light: [primary: 0]}) =~ "light: expected a map of colours"
  end

  test "destructive is danger, and both are not one" do
    assert {:ok, %{dark: %{colors: [{"danger", 1}]}}} = Theme.parse(%{dark: %{destructive: 1}})

    assert message(%{dark: %{destructive: 1, danger: 1}}) ==
             "dark: :destructive and :danger are the same colour"
  end

  test "a card is the background's colour until it has its own, and an accent the secondary's" do
    {:ok, colors} = Theme.parse(%{dark: %{background: 1, secondary_foreground: 2}})
    assert %{card: 0x1FF, accent_foreground: 0x2FF} = Theme.palette(:dark, colors)
    none = %{light: @none, dark: @none}
    assert Theme.palette(:light, colors) == Theme.palette(:light, none)

    {:ok, colors} = Theme.parse(%{dark: %{background: 1, card: 3}})
    assert %{card: 0x3FF, background: 0x1FF} = Theme.palette(:dark, colors)
  end

  test "a style says the name of each colour and what it is now" do
    light = Theme.palette(:light, %{light: @none, dark: @none})
    style = [background: {:theme, :muted_foreground, 50}, color: [:theme, :ring, 100], gap: 1]

    assert Theme.describe(style, light) ==
             %{background: "muted-foreground/50 #6b6b6b80", color: "ring #a3a3a3"}

    assert Theme.describe([background: {:rgb, 1}], light) == nil
  end

  test "a wrong colour of the theme in a style says what is wrong, also in a state" do
    wrong = fn style ->
      element = %Hob.Element{type: :div, attrs: [style: style]}
      assert_raise(ArgumentError, fn -> Hob.Element.to_payload(element) end).message
    end

    assert wrong.(background: {:theme, :mutd, 100}) =~
             ~r/^{:theme, :mutd, 100} is no colour .*:muted/

    assert wrong.(background: {:theme, :muted}) =~ "{:theme, :muted} is no colour"
    assert wrong.(states: %{hover: %{color: {:theme, :muted, 101}}}) =~ "from 0 to 100"
  end

  defp message(option) do
    assert {:error, {:invalid_theme_colors, message}} = Theme.parse(option)
    message
  end
end
