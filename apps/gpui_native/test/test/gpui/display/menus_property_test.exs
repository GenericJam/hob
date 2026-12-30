Code.require_file("../../../../../gpui/test/support/generators.ex", __DIR__)

defmodule GPUI.Display.Native.MenusPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias GPUI.Display.Native
  alias GPUI.Inspector.NativeUI
  alias GPUI.TestSupport.Generators

  property "menus are refused for a text that breaks lines, or read back from them as given" do
    check all menus <- list_of({text(), list_of(item(), max_length: 4)}, max_length: 3) do
      case Native.menu_lines(menus) do
        {:ok, lines} ->
          assert Enum.all?(lines, &String.valid?/1)
          assert Enum.count(lines, &(&1 == "separator")) == length(separators(menus))
          assert NativeUI.put_menus(NativeUI.new(), lines).menus == described(menus)

        {:error, {:invalid_menu_text, text}} ->
          assert text in texts(menus)
          assert not String.valid?(text) or text =~ ~r/[\t\n\r]/
      end
    end
  end

  test "text that would break the lines is refused, naming it" do
    for text <- ["Save\tas", "Save\nas", "Save\r", <<255>>] do
      assert Native.menu_lines([{text, []}]) == {:error, {:invalid_menu_text, text}}

      for item <- [{text, "save", nil}, {"Save", text, nil}, {"Save", "save", text}] do
        assert Native.menu_lines([{"File", [item]}]) == {:error, {:invalid_menu_text, text}}
      end
    end
  end

  defp item do
    one_of([
      constant(:separator),
      {text(), text(), one_of([constant(nil), member_of(["primary-s", "f1"]), text()])}
    ])
  end

  # Mostly text a menu may have, so that whole menus are often accepted.
  defp text do
    frequency([
      {20, string(:printable, min_length: 1, max_length: 8)},
      {1, filter(Generators.any_string(), &(&1 != ""))},
      {1, map(member_of(["\t", "\n", "\r"]), &"Save#{&1}as")}
    ])
  end

  defp separators(menus), do: for({_name, items} <- menus, :separator <- items, do: :separator)

  defp texts(menus) do
    Enum.flat_map(menus, fn {name, items} ->
      [
        name
        | for({label, command, shortcut} <- items, text <- [label, command, shortcut], do: text)
      ]
    end)
  end

  # As the inspector lists menus: without the separators.
  defp described(menus) do
    for {name, items} <- menus do
      items =
        for {label, command, shortcut} <- items,
            do: %{label: label, command: command, shortcut: shortcut}

      %{name: name, items: items}
    end
  end
end
