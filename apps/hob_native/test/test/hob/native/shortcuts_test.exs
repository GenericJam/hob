defmodule Hob.Native.GPUI.ShortcutsTest do
  use ExUnit.Case, async: true

  import Hob.Menu, only: [item: 2, item: 3, submenu: 2, submenu: 3]

  alias Hob.Event.Tag
  alias Hob.Native.GPUI.Shortcuts

  defp payload(menus, shortcuts) do
    {menus, []} = Hob.Menu.normalize(menus, system: :linux)
    {shortcuts, []} = Hob.Window.Shortcuts.normalize(shortcuts, menus, :linux)

    for {tag, key, priority, repeat} <-
          Shortcuts.to_payload(%{menus: menus, shortcuts: shortcuts}),
        do: {elem(Tag.decode(tag), 1), key, priority, repeat}
  end

  test "the items that can be chosen come first, then the window's own" do
    menus = [
      {"File",
       [
         item("Save", {:save, 1}, key: "primary-s"),
         item("Next", :next, key: "primary-n", repeat: true),
         item("No key", :none),
         item("Print", :print, key: "primary-p", disabled: true),
         submenu("Export", [item("PDF", :pdf, key: "primary-e")]),
         submenu("Closed", [item("CSV", :csv, key: "primary-k")], disabled: true)
       ]}
    ]

    assert payload(menus, [{"space", :mark, priority: :window}, {"left", :back, repeat: false}]) ==
             [
               {{:save, 1}, "primary-s", false, false},
               {:next, "primary-n", false, true},
               {:pdf, "primary-e", false, false},
               {:mark, "space", true, false},
               {:back, "left", false, false}
             ]
  end

  test "what the system or hob does isn't a click" do
    assert payload([:edit, :window], []) == []
  end
end
