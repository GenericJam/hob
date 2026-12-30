defmodule Hob.History.ShortcutsTest do
  use ExUnit.Case, async: true

  import Hob.Menu, only: [item: 3]

  alias Hob.History.Shortcuts
  alias Hob.Menu

  test "macOS uses Cmd+[ and Cmd+], not Cmd+Left/Right" do
    assert %{shortcut: "primary-[", label: "⌘["} = Shortcuts.keyboard(:macos, :back)
    assert %{shortcut: "primary-]", label: "⌘]"} = Shortcuts.keyboard(:macos, :forward)
  end

  test "Windows and Linux use Alt+Left and Alt+Right" do
    for platform <- [:windows, :linux] do
      assert %{shortcut: "alt-left", label: "Alt+Left"} = Shortcuts.keyboard(platform, :back)

      assert %{shortcut: "alt-right", label: "Alt+Right"} =
               Shortcuts.keyboard(platform, :forward)
    end
  end

  test "every platform includes both mouse navigation buttons" do
    for platform <- [:macos, :windows, :linux] do
      assert Shortcuts.mouse(platform, :back).button == :back
      assert Shortcuts.mouse(platform, :forward).button == :forward
    end
  end

  test "every platform has distinct keyboard and mouse bindings for back and forward" do
    table = Shortcuts.table()
    assert Map.keys(table) |> Enum.sort() == [:linux, :macos, :windows]

    for {_platform, bindings} <- table do
      keyboard_keys = for %{kind: :keyboard, shortcut: k} <- bindings, do: k
      mouse_buttons = for %{kind: :mouse, button: b} <- bindings, do: b

      assert [k1, k2] = keyboard_keys
      assert k1 != k2
      assert [b1, b2] = mouse_buttons
      assert b1 != b2
    end
  end

  test "a menu item takes every shortcut, beside the standard menus" do
    keys = fn action ->
      for platform <- [:macos, :windows, :linux],
          do: {platform, Shortcuts.keyboard(platform, action).shortcut}
    end

    items = for action <- [:back, :forward], do: item("Go", action, key: keys.(action))
    menus = [{"Go", items}, :edit, :window, :help]
    assert Menu.validate(menus, settings: true) == :ok

    for platform <- [:macos, :windows, :linux], action <- [:back, :forward] do
      {normal, []} = Menu.normalize(menus, system: platform)
      %{shortcut: shortcut} = Shortcuts.keyboard(platform, action)
      assert Menu.lookup_shortcut(normal, shortcut) == {:ok, action}
    end
  end

  test "platform_for/1 maps Erlang OS tuples, any other Unix to Linux" do
    assert Shortcuts.platform_for({:unix, :darwin}) == :macos
    assert Shortcuts.platform_for({:unix, :linux}) == :linux
    assert Shortcuts.platform_for({:unix, :freebsd}) == :linux
    assert Shortcuts.platform_for({:win32, :nt}) == :windows
  end

  test "platform/0 agrees with platform_for(:os.type())" do
    assert Shortcuts.platform() == Shortcuts.platform_for(:os.type())
  end

  test "for_platform/1 raises on unknown platform" do
    assert_raise ArgumentError, fn -> Shortcuts.for_platform(:solaris) end
  end

  test "for_platform/2 filters bindings by action on every platform" do
    for platform <- [:macos, :windows, :linux], action <- [:back, :forward] do
      filtered = Shortcuts.for_platform(platform, action)
      assert Enum.all?(filtered, &(&1.action == action))
      assert Enum.map(filtered, & &1.kind) |> Enum.sort() == [:keyboard, :mouse]
    end
  end
end
