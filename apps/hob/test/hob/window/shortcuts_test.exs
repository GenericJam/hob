defmodule Hob.Window.ShortcutsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Menu, only: [item: 3]

  alias Hob.Menu
  alias Hob.Menu.Shortcut
  alias Hob.Window.Shortcuts

  defp read(described, menus \\ [], system \\ :linux),
    do: Shortcuts.normalize(described, menus, system)

  test "a shortcut has its key, any tag but nil, and the defaults of Hob.Command" do
    tag = {:open, <<255, 0>>, self()}

    assert read([{"primary-r", :refresh}, {"space", tag, priority: :window, in_dialog: true}]) ==
             {[
                %{
                  key: "primary-r",
                  tag: :refresh,
                  priority: :control,
                  repeat: true,
                  in_dialog: false
                },
                %{key: "space", tag: tag, priority: :window, repeat: false, in_dialog: true}
              ], []}

    assert {[%{repeat: false}, %{repeat: true}], []} =
             read([{"delete", :trash, repeat: false}, {"enter", :next, repeat: true}])

    assert read([]) == {[], []}
  end

  test "a key can be another on each system, or none" do
    described = [{[macos: "primary-[", other: "alt-left"], :back}, {[macos: "primary-,"], :set}]
    assert {[%{key: "alt-left"}], []} = read(described, [], :linux)
    assert {[%{key: "primary-["}, %{key: "primary-,"}], []} = read(described, [], :macos)
    assert {[%{key: "primary-r"}], []} = read([{"ctrl-r", :a}], [], :windows)
    assert {[%{key: "ctrl-r"}], []} = read([{"ctrl-r", :a}], [], :macos)
  end

  test "the keys that edit text are free for a window" do
    keys = ~w(primary-c primary-x primary-v primary-a primary-z)
    assert {found, []} = read(Enum.map(keys, &{&1, :a}))
    assert Enum.map(found, & &1.key) == keys
  end

  test "a menu item keeps its key, disabled or not, and so does the first of two shortcuts" do
    items = [
      item("Save", :save, key: "primary-s"),
      item("Print", :p, key: "primary-p", disabled: true)
    ]

    {menus, []} = Menu.normalize([{"File", items}], system: :linux)

    described = [{"primary-s", :a}, {"primary-p", :b}, {"f5", :c}, {"f5", :d}, {"primary-q", :e}]
    assert {[%{key: "f5", tag: :c}], problems} = read(described, menus)
    assert problems == for(at <- [0, 1, 3, 4], do: {[at], :shortcut_taken})
  end

  test "what can't work is left out, and told by its place and kind" do
    wrong = [
      {:nothing, :not_a_shortcut},
      {{"f1", nil}, :not_a_shortcut},
      {{:f1, :a}, :bad_key},
      {{[], :a}, :bad_key},
      {{[linux: 1], :a}, :bad_key},
      {{"Primary-R", :a}, :bad_shortcut},
      {{"tab", :a}, :bad_shortcut},
      {{"alt-f4", :a}, :shortcut_of_system},
      {{"primary-ctrl-r", :a}, :shortcut_one_key}
    ]

    for {entry, kind} <- wrong do
      assert read([entry, {"f9", :kept}]) ==
               {[%{key: "f9", tag: :kept, priority: :control, repeat: true, in_dialog: false}],
                [{[0], kind}]}

      assert Shortcuts.explain(kind) =~ ~r/\.$/
    end

    assert read([{"alt-e", :a}], [], :macos) == {[], [{[0], :shortcut_types}]}

    for list <- [nil, %{}, "a", [{"f1", :a} | :b]],
        do: assert(read(list) == {[], [{[], :not_a_list}]})
  end

  test "AltGr with a character is kept on Windows, and told of" do
    described = [{"primary-alt-q", :a}, {"primary-alt-left", :b}]
    assert {[%{key: "primary-alt-q"}, _], problems} = read(described, [], :windows)
    assert problems == [{[0], :shortcut_altgr}]
    assert Shortcuts.explain(:shortcut_altgr) =~ ~r/\.$/
    assert {[_, _], []} = read(described, [], :linux)
  end

  test "a wrong option costs the option and not the shortcut" do
    for {options, kind} <- [
          {:nothing, :bad_options},
          {[icon: :x], :bad_options},
          {[priority: :high], :bad_priority},
          {[repeat: 1], :bad_repeat},
          {[in_dialog: 1], :bad_in_dialog}
        ] do
      assert read([{"f1", :a, options}]) ==
               {[%{key: "f1", tag: :a, priority: :control, repeat: true, in_dialog: false}],
                [{[0], kind}]}

      assert Shortcuts.explain(kind) =~ ~r/\.$/
    end
  end

  property "whatever is described, each key is there once, can work, and nothing raises" do
    key =
      one_of([
        member_of(~w(f1 a A - tab primary-r ctrl-r primary-ctrl-r alt-f4 alt-e shift-1 ? é)),
        list_of({member_of([:macos, :linux, :other]), member_of(["f2", "primary-r", nil, 1])}),
        term()
      ])

    options =
      one_of([constant([]), list_of({member_of([:priority, :repeat, :x]), term()}), term()])

    entry = one_of([{key, term()}, {key, term(), options}, term()])

    check all described <- one_of([list_of(entry), maybe_improper_list_of(entry, term()), term()]),
              system <- member_of([:macos, :windows, :linux]) do
      {shortcuts, problems} = Shortcuts.normalize(described, [], system)
      keys = Enum.map(shortcuts, & &1.key)
      assert keys == Enum.uniq(keys)

      for %{key: key, tag: tag, priority: priority, repeat: repeat} <- shortcuts do
        assert Shortcut.check(key) == :ok
        assert Shortcut.for_system(key, system) == key
        assert tag != nil and priority in [:control, :window] and is_boolean(repeat)
      end

      for {path, kind} <- problems,
          do: assert(is_list(path) and Shortcuts.explain(kind) =~ ~r/\.$/)
    end
  end
end
