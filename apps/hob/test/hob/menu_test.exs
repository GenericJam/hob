defmodule Hob.MenuTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Menu, only: [item: 2, item: 3, separator: 0, submenu: 2, submenu: 3]

  alias Hob.Menu
  alias Hob.TestSupport.MenuGenerators

  @systems [:macos, :windows, :linux]

  describe "what a description may not say" do
    test "titles must be text on one line" do
      for {title, place, why} <- [
            {" ", "item 0", "empty title"},
            {"a\nb", "a b", "control character"},
            {"a\0b", "a b", "control character"},
            {"a\u2028b", "a b", "control character"},
            {<<"a", 255>>, "a\uFFFD", "not valid UTF-8"},
            {:save, "item 0", "not a string"}
          ] do
        assert {:error, [message]} = Menu.validate([{"File", [item(title, :save)]}])
        assert message =~ "File > #{place} has"
        assert message =~ why
      end
    end

    test "an unknown option is refused, and can't replace a field of the item" do
      assert {:error, [message]} =
               Menu.validate([{"File", [item("Save", :save, kind: :submenu)]}])

      assert message =~ "File > Save has unknown option :kind"

      assert {:error, [message]} =
               Menu.validate([{"File", [submenu("Export", [], checked: true)]}])

      assert message =~ "File > Export has unknown option :checked"
    end

    test "options that are no keyword list are told, and the good ones in them kept" do
      for opts <- [:bad, "f", nil, %{letter: "f"}] do
        assert {:error, [message]} = Menu.validate([{"File", [], opts}])
        assert message == "File has options that must be a keyword list, got #{inspect(opts)}"
      end

      improper = [{:letter, "i"} | :bad]
      menus = [{"File", [item("Edit", :edit, improper)], improper}]
      assert {:error, [of_menu, of_item]} = Menu.validate(menus)
      assert of_menu =~ "File has options that must be a keyword list"
      assert of_item =~ "File > Edit has options that must be a keyword list"

      assert {[file | _help], [{[0], :bad_options}, {[0, 0], :bad_options}]} =
               Menu.normalize(menus, system: :linux)

      assert %{mnemonic: "i", items: [%{mnemonic: "i"} | _quit]} = file
    end

    test "an option given twice is told, and the first counts, as in any keyword list" do
      menus = [{"File", [item("Save", :save, key: "f1", key: "f2")], letter: "f", letter: "i"}]

      assert Menu.validate(menus) ==
               {:error,
                [
                  "File has the option :letter more than once",
                  "File > Save has the option :key more than once"
                ]}

      assert {[file | _help], [{[0], :repeated_option}, {[0, 0], :repeated_option}]} =
               Menu.normalize(menus, system: :linux)

      assert %{mnemonic: "f", items: [%{key: "f1"} | _quit]} = file
    end

    test "a tag must be plain data that names something" do
      for tag <- [
            nil,
            "",
            true,
            {},
            self(),
            make_ref(),
            &is_atom/1,
            %{a: 1},
            {:a, self()},
            <<1::1>>
          ] do
        assert {:error, [message]} = Menu.validate([{"File", [item("Run", tag)]}])
        assert message =~ "File > Run has the tag"
      end

      for tag <- [:run, 3, 1.5, "run", <<255>>, {:show_hidden, true}, {:sort, nil}] do
        assert Menu.validate([{"File", [item("Run", tag)]}]) == :ok
      end
    end

    test "a shortcut must be written in the one way" do
      for {shortcut, why} <- [
            {"primary-S", "lowercase"},
            {"shift-primary-s", "in the order"},
            {"primary-primary-s", "in the order"},
            {"super-s", "\"super\""},
            {"primary-f13", "\"f13\""},
            {"primary-é", "\"é\""},
            {"primary", "\"primary\""},
            {"--", "too many"},
            {"", "1 to 64 bytes"}
          ] do
        assert {:error, [message]} = Menu.validate([{"File", [item("Run", :run, key: shortcut)]}])
        assert message =~ "File > Run"
        assert message =~ why
      end
    end

    test "Shift with a digit or sign is refused: the keyboard reports another character" do
      assert {:error, [message]} =
               Menu.validate([{"File", [item("Run", :run, key: "primary-shift-1")]}])

      assert message =~ "would never fire"
      assert Menu.validate([{"File", [item("Run", :run, key: "primary-!")]}]) == :ok
    end

    test "improper lists are refused" do
      assert {:error, [message]} = Menu.validate([:edit | :window])
      assert message =~ "menus must be a list"
      assert {:error, [message]} = Menu.validate([{"File", [:separator | :oops]}])
      assert message =~ "the items of File must be a list"
    end

    test "a standard menu can't be given twice, nor beside a menu with its title" do
      assert {:error, [message]} = Menu.validate([:edit, {:edit, [item("Find…", :find)]}])
      assert message =~ ":edit is given more than once"

      assert {:error, [message]} = Menu.validate([{"Edit", [item("Find…", :find)]}, :edit])
      assert message =~ "{:edit, items}"
    end

    test "wrong options are refused" do
      assert {:error, [message]} = Menu.validate([], nope: 1)
      assert message =~ "unknown option :nope"
      assert {:error, [_message]} = Menu.validate([], system: :beos)
      assert {:error, [_message]} = Menu.validate([], app_name: "")
      assert {:error, [_message]} = Menu.validate([], settings: nil)
      assert {:error, [_message]} = Menu.validate([], [:system])
    end

    test "Tab alone is refused, because it moves the focus" do
      for shortcut <- ["tab", "shift-tab"] do
        assert {:error, [message]} = Menu.validate([{"Go", [item("Next", :next, key: shortcut)]}])
        assert message =~ "moves the focus"
      end

      for shortcut <- ["ctrl-tab", "ctrl-shift-tab", "insert"] do
        assert Menu.validate([{"Go", [item("Next", :next, key: shortcut)]}]) == :ok
      end
    end
  end

  describe "a description with something wrong still gives the menus" do
    test "file names are shown, whatever is in them" do
      names = ["Q&A.pdf", "AT&T & R&&D.txt", "A&ファイル (&B)", "&\u0301", "a\nb.txt", "Caf\xE9.txt"]
      recent = Enum.map(names, &item(&1, {:open, &1}))
      menus = [{"File", [submenu("Open Recent", recent), item("Save", :save)]}, :edit]

      for system <- @systems do
        assert {normal, problems} = Menu.normalize(menus, system: system)
        assert problems == [{[0, 0, 4], :label_unprintable}, {[0, 0, 5], :label_not_utf8}]
        file = Enum.find(normal, &(&1.label == "File"))
        assert [%{items: shown}, %{tag: :save} | _rest] = file.items

        assert Enum.map(shown, & &1.label) ==
                 Enum.take(names, 4) ++ ["a b.txt", "Caf\uFFFD.txt"]

        assert Enum.map(shown, & &1.tag) == Enum.map(names, &{:open, &1})
        assert tag?(normal, :quit)
        assert tag?(normal, :copy)
      end
    end

    test "labels that once made normalize/2 raise on a Mac are shown as written" do
      labels = ["R & (&D)開発", "検索 & (&F)置換", "&(&a)フ", "x&(&a)b"]
      menus = for label <- labels, do: {label, [item(label, :a)]}
      assert Menu.validate(menus) == :ok

      for system <- @systems, label <- labels do
        assert %{items: [%{label: ^label} | _rest]} = menu(menus, label, system)
      end
    end

    test "only the entry that can't be shown or sent is left out" do
      menus = [
        {"File",
         [
           item("Save", :save),
           item("", :blank),
           item(nil, :nothing),
           item("Run", self()),
           :oops,
           submenu("Export", [item("PDF", :pdf), %{}]),
           item("Open", :open)
         ]},
        :oops,
        :edit
      ]

      assert {[file, %{label: "Edit"}, %{label: "Help"}], problems} =
               Menu.normalize(menus, system: :windows)

      assert [%{tag: :save}, %{items: [%{tag: :pdf}]}, %{tag: :open}, _line, %{tag: :quit}] =
               file.items

      assert problems == [
               {[0, 1], :no_label},
               {[0, 2], :label_not_text},
               {[0, 3], :bad_tag},
               {[0, 4], :not_an_item},
               {[0, 5, 1], :not_an_item},
               {[1], :not_a_menu}
             ]
    end

    test "even a term that is no list at all leaves the user a way out" do
      for {term, problem} <- [
            {nil, {[], :not_a_list}},
            {:oops, {[], :not_a_list}},
            {[:edit | :oops], {[], :not_a_list}},
            {[:oops], {[0], :not_a_menu}},
            {[:edit, {"File", :oops}], {[1], :not_a_list}}
          ],
          system <- @systems do
        assert {normal, [^problem]} = Menu.normalize(term, system: system)
        assert tag?(normal, :quit)
      end
    end

    test "only the shortcut that can't work is left out: the first in the bar keeps it" do
      menus = [
        {"File",
         [
           item("Save", :save, key: "primary-s"),
           item("Sync", :sync, key: "primary-s"),
           item("Run", :run, key: "primary-shift-1"),
           item("Hint", :hint, key: "primary-h")
         ]}
      ]

      assert {[_app, file], problems} = Menu.normalize(menus, system: :macos)

      assert Enum.map(file.items, &{&1.tag, &1.key}) ==
               [save: "primary-s", sync: nil, run: nil, hint: nil]

      assert problems == [
               {[0, 2], :bad_shortcut},
               {[0, 1], :shortcut_taken},
               {[0, 3], :shortcut_taken}
             ]
    end

    test "the same mistake is told once for each item, and in one sentence for the same name" do
      run = item("Run", self(), nope: 1, never: 1)
      menus = [{"File", [run, run]}]

      assert {_normal, problems} = Menu.normalize(menus, system: :linux)

      assert Enum.sort(problems) ==
               for(i <- 0..1, k <- [:bad_tag, :unknown_option], do: {[0, i], k})

      assert {:error, [_tag, _nope, _never] = messages} = Menu.validate(menus)
      assert Enum.all?(messages, &String.starts_with?(&1, "File > Run has"))
    end

    test "an icon is looked up, and a wrong name told with the nearest" do
      icons = [icon: "trash", icon: :save, icon: Hob.Icon.get!("x"), icon: nil]
      items = for {icon, n} <- Enum.with_index(icons), do: item("Item #{n}", {:item, n}, [icon])
      more = submenu("More", [item("A", :a)], icon: "folder")

      assert %{items: [trash, save, x, none, more | _hobs]} =
               menu([{"File", items ++ [more]}], "File", :macos)

      assert Enum.map([trash, save, x, more], & &1.icon.name) == ~w(trash save x folder)
      assert none.icon == nil

      assert {:error, [message]} = Menu.validate([{"File", [item("A", :a, icon: "trahs")]}])
      assert message =~ ~s(there is no icon "trahs"; did you mean "trash"?)

      # Bytes that are no text are told too, and the menus still come.
      for icon <- [<<255>>, "", true, 1] do
        assert {:error, [message]} = Menu.validate([{"File", [item("A", :a, icon: icon)]}])
        assert message =~ "has icon: #{inspect(icon)}"
      end
    end

    test "an option that can't be used falls back" do
      save = item("Save", :save, disabled: nil, checked: "yes", icon: 1, os_action: :fly, nope: 1)
      assert {[file | _rest], problems} = Menu.normalize([{"File", [save]}], system: :linux)

      assert %{disabled: false, checked: true, icon: nil, os_action: nil} = hd(file.items)

      assert Enum.sort(problems) ==
               for(
                 kind <- [:bad_checked, :bad_disabled, :bad_icon, :bad_os_action, :unknown_option],
                 do: {[0, 0], kind}
               )

      assert {[%{label: "File"}, help], problems} =
               Menu.normalize([{"File", []}], system: :linux, app_name: "", settings: 1, nope: 1)

      assert [%{label: "About App"}] = help.items

      assert Enum.sort(problems) == [
               {[], :bad_app_name},
               {[], :bad_settings},
               {[], :unknown_option}
             ]

      assert {_menus, [{[], :bad_options}]} = Menu.normalize([], 5)
      assert {_menus, [{[], :bad_system}]} = Menu.normalize([], system: :beos)
    end

    test "of two items that ask for one letter the first has it, and the second gets another" do
      menus = [{"File", [item("Save", :a, letter: "s"), item("Special", :b, letter: "s")]}]
      assert {[file | _help], [{[0, 1], :letter_taken}]} = Menu.normalize(menus, system: :linux)
      assert {:error, [message]} = Menu.validate(menus, system: :linux)
      assert message =~ ~s("Save" and "Special" in File both ask for the letter "s")
      assert [{"Save", "s"}, {"Special", "p"} | _quit] = letters(file)
      assert Menu.validate(menus, system: :macos) == :ok

      menus = [
        {"File", [separator(), submenu("A", [], letter: "x"), submenu("B", [], letter: "x")]}
      ]

      assert {_normal, [{[0, 2], :letter_taken}]} = Menu.normalize(menus, system: :linux)
    end
  end

  describe "a problem" do
    test "is told by the place in the description as given, though entries were moved or left out" do
      menus = [
        :oops,
        {"File", [:oops, separator(), item("Settings", :settings, key: "f99"), item("A", :a)]},
        {:edit, [item("Find", :find, icon: 1), submenu("More", [item("B", :b, letter: "??")])]},
        :window,
        :window,
        {"Help", [item("Cut", :x, key: "primary-x")]},
        :help
      ]

      assert {_normal, problems} = Menu.normalize(menus, system: :macos)

      assert Enum.sort(problems) ==
               Enum.sort([
                 {[0], :not_a_menu},
                 {[1, 0], :not_an_item},
                 {[1, 2], :bad_shortcut},
                 {[2, 0], :bad_icon},
                 {[2, 1, 0], :bad_letter},
                 {[4], :menu_repeated},
                 {[5], :menu_beside_standard},
                 {[5, 0], :shortcut_edits_text}
               ])
    end

    test "with one of hob's own items is told at the author's, whichever loses" do
      close_tab = item("Close Tab", :close_tab, key: "primary-w")
      menus = [:window, {"File", [separator(), close_tab]}]

      for system <- @systems do
        assert {normal, [{[1, 1], :shortcut_taken}]} = Menu.normalize(menus, system: system)
        assert Menu.lookup_shortcut(normal, "primary-w") == {:ok, :close_tab}
      end

      menus = [{"Go", [item("Hint", :hint, key: "primary-h")]}]
      assert {_normal, [{[0, 0], :shortcut_taken}]} = Menu.normalize(menus, system: :macos)
    end

    test "with a shortcut says which kind it is" do
      for {key, system, kind} <- [
            {"primary-S", :linux, :bad_shortcut},
            {5, :linux, :bad_key},
            {"alt-f4", :linux, :shortcut_of_system},
            {"primary-ctrl-f", :linux, :shortcut_one_key},
            {"alt-t", :macos, :shortcut_types},
            {"primary-c", :linux, :shortcut_edits_text}
          ] do
        menus = [{"Go", [item("Go", :go, key: key)]}]
        assert {_normal, [{[0, 0], ^kind}]} = Menu.normalize(menus, system: system)
      end

      menus = [{"File", [item("Find", :find, key: "alt-f")], letter: "f"}]
      assert {_normal, [{[0], :letter_is_shortcut}]} = Menu.normalize(menus, system: :linux)
    end

    test "never has what the author or a user wrote in it" do
      secret = "Kündigung Müller\n.pdf"

      menus = [
        {"File", [item(secret, {:open, self(), secret}, [{secret, secret}, {:key, secret}])]}
      ]

      assert {_normal, [_, _, _, _] = problems} = Menu.normalize(menus, system: :linux)
      assert Enum.all?(problems, &match?({[0, 0], kind} when is_atom(kind), &1))
    end

    test "has one of the kinds that logs and other modules may count on" do
      kinds =
        ~w(not_a_list not_a_menu not_an_item menu_repeated menu_beside_standard no_label
           label_not_text label_not_utf8 label_unprintable bad_tag bad_options unknown_option
           repeated_option bad_checked bad_disabled bad_in_dialog bad_repeat bad_icon bad_letter bad_os_action bad_key
           bad_shortcut shortcut_of_system shortcut_one_key shortcut_types shortcut_altgr
           shortcut_edits_text
           shortcut_taken letter_taken letter_is_shortcut bad_system bad_app_name bad_settings)a

      for kind <- kinds, do: assert(String.ends_with?(Menu.explain(kind), "."))
      assert Menu.explain(:something_else) == nil
    end
  end

  describe "a shortcut for each system" do
    test "one description can hold them all, and passes on all three systems" do
      menus = [
        {"Edit", [item("Replace…", :replace, key: [macos: "primary-alt-f", other: "primary-h"])]},
        {"Go", [item("Back", :back, key: [macos: "primary-[", windows: "alt-left"])]}
      ]

      assert Menu.validate(menus) == :ok

      assert keys(menus, :macos) == %{replace: "primary-alt-f", back: "primary-["}
      assert keys(menus, :windows) == %{replace: "primary-h", back: "alt-left"}
      assert keys(menus, :linux) == %{replace: "primary-h", back: nil}
    end

    test "each is checked where it is used, and its spelling everywhere" do
      menus = [{"Edit", [item("Replace…", :replace, key: [macos: "primary-h", other: "f2"])]}]
      assert Menu.validate(menus, system: :linux) == :ok
      assert {:error, [message]} = Menu.validate(menus)
      assert message =~ "on macOS: "

      menus = [{"Edit", [item("Go", :go, key: [windows: "f99", other: "f2"])]}]
      assert {:error, [message]} = Menu.validate(menus)
      assert message =~ ~s("f99")
      assert {[%{items: [%{key: nil} | _]} | _], [_]} = Menu.normalize(menus, system: :windows)
      assert {normal, [_]} = Menu.normalize(menus, system: :linux)
      assert Menu.lookup_shortcut(normal, "f2") == {:ok, :go}
    end

    test "other forms are refused" do
      for key <- [[], [:macos], [beos: "f2"], [other: "f2", other: "f3"], [other: 1], 5] do
        assert {:error, [message]} = Menu.validate([{"Go", [item("Go", :go, key: key)]}])
        assert message =~ "Go > Go has"
      end
    end
  end

  describe "shortcuts that clash" do
    test "with another item, naming both" do
      menus = [
        {"File", [item("Save", :save, key: "primary-s")]},
        {"More", [submenu("Export", [item("Snapshot", :snap, key: "primary-s")])]}
      ]

      assert {:error, [message]} = Menu.validate(menus)
      assert message =~ ~s("primary-s" is on both File > Save and More > Export > Snapshot)
    end

    test "ctrl and primary are one key on Windows and Linux only" do
      menus = [{"File", [item("A", :a, key: "primary-e"), item("B", :b, key: "ctrl-e")]}]
      assert Menu.validate(menus, system: :macos) == :ok
      assert {:error, [message]} = Menu.validate(menus, system: :windows)
      assert message =~ "File > A and File > B"

      both = [{"File", [item("A", :a, key: "primary-ctrl-f")]}]
      assert Menu.validate(both, system: :macos) == :ok
      assert {:error, [message]} = Menu.validate(both)
      assert message =~ "on Windows and Linux: File > A"
    end

    test "with a standard item of another system than this one" do
      menus = [{"Search", [item("Replace…", :replace, key: "primary-h")]}]
      assert {:error, [message]} = Menu.validate(menus, app_name: "Notes")
      assert message =~ "on macOS: "
      assert message =~ "Notes > Hide Notes and Search > Replace…"
      assert Menu.validate(menus, system: :windows) == :ok
    end

    test "with editing in a text field, unless the item does the same" do
      connect = [{"Device", [item("Connect", :connect, key: "primary-c")]}]

      for system <- @systems do
        assert {:error, [message]} = Menu.validate(connect, system: system)
        assert message =~ "is Copy in every text field"
      end

      copy = [{"Device", [item("Copy", :copy_id, key: "primary-c", os_action: :copy)]}]
      assert Menu.validate(copy) == :ok

      history = [{"View", [item("History", :history, key: "primary-y")]}]
      assert Menu.validate(history, system: :macos) == :ok
      assert {:error, [message]} = Menu.validate(history)
      assert message =~ "on Windows and Linux: View > History"
    end

    test "with characters typed with Option on a Mac" do
      menus = [{"Go", [item("Top", :top, key: "alt-t"), item("Back", :back, key: "alt-left")]}]
      assert {:error, [message]} = Menu.validate(menus)
      assert message =~ "on macOS: Go > Top"
    end

    test "with AltGr and a character on Windows, where the item keeps it" do
      menus = [{"Go", [item("Quick", :quick, key: "primary-alt-q")]}]
      assert {:error, [message]} = Menu.validate(menus)
      assert message =~ "on Windows: Go > Quick"

      assert {normal, [{[0, 0], :shortcut_altgr}]} = Menu.normalize(menus, system: :windows)
      assert Menu.lookup_shortcut(normal, "primary-alt-q") == {:ok, :quick}
    end

    test "with keys the system takes" do
      taken = [
        macos:
          ~w(primary-space primary-tab primary-shift-q primary-alt-escape primary-` primary-#),
        windows: ~w(alt-f4 alt-tab primary-escape primary-shift-escape ctrl-alt-delete),
        linux: ~w(alt-f4 alt-f7 alt-space alt-shift-tab ctrl-alt-delete)
      ]

      for {system, shortcuts} <- taken, shortcut <- shortcuts do
        menus = [{"File", [item("Run", :run, key: shortcut)]}]
        assert {:error, [message]} = Menu.validate(menus, system: system)
        assert message =~ "taken by the system"
      end
    end

    test "with the letter that opens a menu" do
      menus = [{"File", [item("Find", :find, key: "alt-f")], letter: "f"}]
      assert {:error, [message]} = Menu.validate(menus, system: :windows)
      assert message =~ "Alt+f"

      # Not asked for by the author, the menu takes another letter.
      menus = [{"File", [item("Find", :find, key: "alt-f")]}]

      assert {[%{label: "File", mnemonic: "i"} | _], []} =
               Menu.normalize(menus, system: :windows)
    end
  end

  describe "each system's own items" do
    @menus [{"File", [item("Save", :save, key: "primary-s")]}, :edit, :window, :help]

    test "macOS" do
      assert outline(@menus, system: :macos, app_name: "Notes", settings: true) == [
               {"Notes",
                [
                  {"About Notes", :about, nil},
                  :separator,
                  {"Settings…", :settings, "primary-,"},
                  :separator,
                  :services,
                  :separator,
                  {"Hide Notes", :hide, "primary-h"},
                  {"Hide Others", :hide_others, "primary-alt-h"},
                  {"Show All", :show_all, nil},
                  :separator,
                  {"Quit Notes", :quit, "primary-q"}
                ]},
               {"File",
                [
                  {"Save", :save, "primary-s"},
                  :separator,
                  {"Close", :close_window, "primary-w"}
                ]},
               {"Edit",
                [
                  {"Undo", :undo, "primary-z"},
                  {"Redo", :redo, "primary-shift-z"},
                  :separator,
                  {"Cut", :cut, "primary-x"},
                  {"Copy", :copy, "primary-c"},
                  {"Paste", :paste, "primary-v"},
                  {"Select All", :select_all, "primary-a"}
                ]},
               {"Window",
                [
                  {"Minimize", :minimize, "primary-m"},
                  {"Zoom", :zoom, nil},
                  :separator,
                  {"Bring All to Front", :bring_all_to_front, nil}
                ]},
               {"Help", [{"Notes Help", :help, "primary-?"}]}
             ]
    end

    test "Windows" do
      assert [
               {"File", file},
               {"Edit", edit},
               {"Window", window},
               {"Help", help}
             ] = outline(@menus, system: :windows, app_name: "Notes", settings: true)

      assert file == [
               {"Save", :save, "primary-s"},
               :separator,
               {"Close", :close_window, "primary-w"},
               :separator,
               {"Settings", :settings, "primary-,"},
               :separator,
               {"Exit", :quit, nil}
             ]

      assert {"Redo", :redo, "primary-y"} in edit
      assert window == [{"Minimize", :minimize, nil}, {"Maximize", :zoom, nil}]
      assert help == [{"Notes Help", :help, "f1"}, :separator, {"About Notes", :about, nil}]
    end

    test "Linux" do
      assert [
               {"File", [_save, :separator, close, :separator, quit]},
               {"Edit", edit},
               {"Window", _window},
               {"Help", [{"Contents", :help, "f1"}, :separator, {"About Notes", :about, nil}]}
             ] = outline(@menus, system: :linux, app_name: "Notes", settings: true)

      assert close == {"Close", :close_window, "primary-w"}
      assert quit == {"Quit", :quit, "primary-q"}
      assert {"Redo", :redo, "primary-shift-z"} in edit
      assert Enum.take(edit, -2) == [:separator, {"Preferences", :settings, "primary-,"}]
    end

    test "a window that describes no menus has no bar, except the Mac's app menu" do
      assert Menu.normalize([], system: :windows, settings: true) == {[], []}
      assert Menu.normalize([], system: :linux) == {[], []}
      assert [{"App", _items}] = outline([], system: :macos)
    end

    test "a standard menu takes more items" do
      find = [
        item("Find…", :find, key: "primary-f"),
        item("Paste as Text", :paste_text, letter: "p")
      ]

      menus = [{:edit, find}, {:window, [item("Zen", :zen)]}, {:help, [item("News", :news)]}]
      assert Menu.validate(menus, settings: true) == :ok

      assert [{"File", _file}, {"Edit", edit}, {"Window", window}, {"Help", help}] =
               outline(menus, system: :linux, settings: true)

      assert Enum.take(edit, -6) == [
               {"Select All", :select_all, "primary-a"},
               :separator,
               {"Find…", :find, "primary-f"},
               {"Paste as Text", :paste_text, nil},
               :separator,
               {"Preferences", :settings, "primary-,"}
             ]

      assert List.last(window) == {"Zen", :zen, nil}
      assert [_contents, :separator, {"News", :news, nil}, :separator, _about] = help

      # The author's letter wins over the usual one.
      assert %{"Paste" => "s", "Paste as Text" => "p"} =
               Map.new(letters(menu(menus, "Edit", :linux)))
    end

    test "missing menus are made where they are needed" do
      view = {"View", [item("Reload", :reload)]}

      assert [{"Notes", _app}, {"View", _view}] =
               outline([view], system: :macos, app_name: "Notes")

      assert [
               {"File", [{"Quit", :quit, _key}]},
               {"View", _view},
               {"Help", [{_about, :about, nil}]}
             ] =
               outline([view], system: :linux)

      assert [{"File", [{_, :settings, _}, :separator, {_, :quit, _}]}, _view, _help] =
               outline([view], system: :linux, settings: true)
    end

    test "the editing items say what the system can do for them" do
      {[_app, %{items: items}], []} = Menu.normalize([:edit], system: :macos)

      assert for(%{os_action: action} <- items, do: action) ==
               [:undo, :redo, :cut, :copy, :paste, :select_all]
    end

    test "an author's own Quit replaces hob's, and moves to the app menu on a Mac" do
      menus = [
        {"ファイル", [item("保存", :save), separator(), item("終了", :quit)]},
        {"ヘルプ", [item("メモ帳について", :about, disabled: true)]}
      ]

      assert outline(menus, system: :windows) == [
               {"ファイル", [{"保存", :save, nil}, :separator, {"終了", :quit, nil}]},
               {"ヘルプ", [{"メモ帳について", :about, nil}]}
             ]

      assert [{"ファイル", [_save, _line, {"終了", :quit, "primary-q"}]}, _help] =
               outline(menus, system: :linux)

      assert [{"App", app}, {"ファイル", [{"保存", :save, nil}]}] = outline(menus, system: :macos)
      assert hd(app) == {"メモ帳について", :about, nil}
      assert List.last(app) == {"終了", :quit, "primary-q"}

      {[%{items: items} | _rest], []} = Menu.normalize(menus, system: :macos)
      assert %{disabled: true} = hd(items)
      assert %{os_action: :quit} = List.last(items)
    end

    test "an item moved out of a disabled submenu stays disabled" do
      menus = [{"File", [submenu("More", [item("Settings", :settings)], disabled: true)]}]
      {[%{items: [_about, _line, settings | _rest]}], []} = Menu.normalize(menus, system: :macos)
      assert %{tag: :settings, disabled: true} = settings
    end

    test "an author's own Settings and Close have the usual shortcut on every system" do
      menus = [{"Datei", [item("Schließen", :close_window), item("Einstellungen", :settings)]}]

      for system <- @systems do
        assert %{close_window: "primary-w", settings: "primary-,"} = keys(menus, system)
      end

      none = [{"Datei", [item("Schließen", :close_window, key: [other: nil])]}]
      assert keys(none, :linux).close_window == nil
    end

    test "a usual shortcut that another item has is told, unless the author wants none" do
      quote_ = item("Zitat", :quote, key: "primary-q")
      menus = [{"Datei", [quote_, item("Beenden", :quit)]}]

      for system <- [:macos, :linux] do
        assert {:error, [message]} = Menu.validate(menus, system: system)
        assert message =~ "Beenden" and message =~ "Datei > Zitat"
      end

      close_tab = item("Close Tab", :close_tab, key: "primary-w")
      assert {:error, [message]} = Menu.validate([{"File", [close_tab]}, :window])
      assert message =~ "File > Close Tab and File > Close"

      close = item("Close Window", :close_window, key: [other: nil])
      menus = [{"File", [close, close_tab]}, :window]
      assert Menu.validate(menus) == :ok
      assert %{close_window: nil, close_tab: "primary-w"} = keys(menus, :linux)
    end

    test "two items with one of hob's tags don't share its shortcut" do
      menus = [{"File", [item("Close", :close_window), item("Done", :close_window)]}]
      assert Menu.validate(menus) == :ok
      assert Menu.lookup_shortcut(normal(menus, :linux), "primary-w") == {:ok, :close_window}
    end

    test "the usual shortcut goes to the first item that can be chosen" do
      off = submenu("More", [item("Quit", :quit)], disabled: true)
      menus = [{"File", [off, item("Quit Now", :quit), item("Leave", :quit)]}]
      assert Menu.lookup_shortcut(normal(menus, :linux), "primary-q") == {:ok, :quit}
      assert [_more, %{key: "primary-q"}, %{key: nil}] = menu(menus, "File", :linux).items

      # With none that can, the first shows it.
      menus = [{"File", [off, item("Quit Now", :quit, disabled: true)]}]
      assert Menu.lookup_shortcut(normal(menus, :linux), "primary-q") == {:error, :disabled}
      assert [%{items: [%{key: "primary-q"}]}, %{key: nil}] = menu(menus, "File", :linux).items
    end

    test "an app's name may have & in it" do
      for system <- @systems do
        {menus, []} = Menu.normalize([:help], system: system, app_name: "R&D")
        labels = for %{items: items} <- menus, %{label: label} <- items, do: label
        assert "About R&D" in labels
      end
    end
  end

  describe "mnemonics" do
    test "the usual letters of Edit and Exit" do
      menus = [{"File", [item("Export", :export)]}, :edit]
      assert {[file, edit | _help], []} = Menu.normalize(menus, system: :windows)
      assert letters(file) == [{"Export", "e"}, {"Exit", "x"}]

      assert letters(edit) ==
               [
                 {"Undo", "u"},
                 {"Redo", "r"},
                 {"Cut", "t"},
                 {"Copy", "c"},
                 {"Paste", "p"},
                 {"Select All", "a"}
               ]
    end

    test "hob's own items leave Save its letter" do
      menus = [
        {"File", [item("Save", :save), item("Close Tab", :close_tab, letter: "c")]},
        :window
      ]

      for system <- [:windows, :linux] do
        {normal, []} = Menu.normalize(menus, system: system, settings: true)
        file = Enum.find(normal, &(&1.label == "File"))
        assert [{"Save", "s"}, {"Close Tab", "c"}, {"Close", "l"} | _rest] = letters(file)
      end
    end

    test "the usual letters of Window and Close" do
      menus = [{"File", []}, :window]
      assert letters(menu(menus, "Window", :windows)) == [{"Minimize", "n"}, {"Maximize", "x"}]
      assert [{"Close", "c"}, {"Exit", "x"}] = letters(menu(menus, "File", :windows))
    end

    test "none is left for the last label when the others took all of its letters" do
      # Found by the property, with another seed than the first runs had.
      labels = ["表示(V)", {"Save", "s"}, {"Save As…", "a"}, "Save", "Save As…"]
      assert List.last(mnemonics(labels)) == {"Save As…", nil, nil}
    end

    test "of Greek vowels: the ones with an accent last, as they take two presses" do
      assert mnemonics(["Άνοιγμα", "Έξοδος", "Αρχείο"]) ==
               [{"Άνοιγμα", "ν", 2}, {"Έξοδος", "ξ", 2}, {"Αρχείο", "α", 0}]

      # й and ё have keys of their own.
      assert mnemonics(["Йога", "Ёлка"]) == [{"Йога", "й", 0}, {"Ёлка", "ё", 0}]
    end

    test "hob's Exit gives way to an author's x" do
      menus = [{"File", [item("Export", :export, letter: "x")]}]
      assert {[file | _help], []} = Menu.normalize(menus, system: :windows)
      assert letters(file) == [{"Export", "x"}, {"Exit", "e"}]
    end

    test "are the one asked for, or a free one, the start of a word first" do
      labels = [{"Save As", "A"}, "Save", "Add", "Save", "R&D", "Find & Replace", "Aaa"]

      assert mnemonics(labels) ==
               [{"Save As", "a", 5}, {"Save", "s", 0}, {"Add", "d", 1}] ++
                 [
                   {"Save", "v", 2},
                   {"R&D", "r", 0},
                   {"Find & Replace", "f", 0},
                   {"Aaa", nil, nil}
                 ]
    end

    test "with accents: the plain letters first, the accented one when asked for or alone" do
      assert mnemonics(["Édition"]) == [{"Édition", "d", 2}]
      assert mnemonics([{"Édition", "é"}]) == [{"Édition", "é", 0}]
      assert mnemonics([{"D", "d"}, "É"]) == [{"D", "d", 0}, {"É", "é", 0}]
      # Written with a combining accent, it is the same key.
      assert mnemonics([{"E\u0301dition", "É"}]) == [{"E\u0301dition", "é", 0}]
    end

    test "in scripts with letters of their own on the keyboard" do
      assert mnemonics(["Файл", {"Правка", "р"}]) == [{"Файл", "ф", 0}, {"Правка", "р", 2}]
    end

    test "of Japanese labels only come from a Latin letter" do
      assert mnemonics(["ファイル", "表示(V)", "Ｖ", "ー"]) ==
               [{"ファイル", nil, nil}, {"表示(V)", "v", 7}, {"Ｖ", nil, nil}, {"ー", nil, nil}]
    end

    test "not in the label are added in brackets, before the dots, and not on a Mac" do
      labels = [{"開く…", "o"}, {"保存", "S"}, {"Print...", "z"}, {"Straße", "é"}]

      assert mnemonics(labels) ==
               [{"開く(O)…", "o", 7}, {"保存(S)", "s", 7}] ++
                 [{"Print(Z)...", "z", 6}, {"Straße(É)", "é", 8}]

      menus = [{"ファイル", [item("開く…", :open, letter: "o")], letter: "f"}]
      assert [_app, %{label: "ファイル", items: [%{label: "開く…"}]}] = normal(menus, :macos)
      assert [%{label: "ファイル(F)", mnemonic: "f"} | _] = Enum.take(normal(menus, :linux), -2)
    end

    test "can be asked for on a standard menu, a submenu and beside a disabled Alt shortcut" do
      menus = [{:edit, [submenu("Find", [], letter: "d")], letter: "i"}]
      assert %{mnemonic: "i", items: items} = menu(menus, "Edit", :linux)
      assert %{label: "Find", mnemonic: "d"} = List.last(items)

      menus = [{"File", [item("Find", :find, key: "alt-f", disabled: true)], letter: "f"}]
      assert {:error, [message]} = Menu.validate(menus, system: :linux)
      assert message =~ "Alt+f"
    end

    test "must be one letter that a keyboard types by itself" do
      for letter <- ["", "ab", "&", " ", "フ", "Ｖ", "ﬁ", "𝐚", <<255>>, :a, 1] do
        menus = [{"File", [item("Save", :save, letter: letter)], letter: letter}]
        assert {:error, [menu, item]} = Menu.validate(menus)
        assert menu =~ "File has letter: "
        assert item =~ "File > Save has letter: "
      end

      assert {:error, [message]} = Menu.validate([{"File", [], key: "f2"}])
      assert message =~ "File has unknown option :key; it takes :letter"
    end
  end

  describe "changed?/2" do
    test "sees any difference in descriptions and in normal forms, and equal copies as equal" do
      menus = fn opts -> [{"File", [item("Save #{1}", {:save, 1}, opts)]}, :edit] end
      base = menus.([])
      refute Menu.changed?(base, menus.([]))
      assert Menu.changed?(nil, base)

      for opts <- [[disabled: true], [checked: true], [key: "f2"], [icon: "save"]] do
        assert Menu.changed?(base, menus.(opts))
        assert Menu.changed?(normal(base, :linux), normal(menus.(opts), :linux))
      end

      refute Menu.changed?(normal(base, :linux), normal(menus.([]), :linux))

      assert Menu.changed?([{"File", [item("Save", {:save, 1.0})]}], [
               {"File", [item("Save", {:save, 1})]}
             ])
    end
  end

  describe "looking up" do
    @nested [
      {"File",
       [
         item("Save", :save, key: "primary-s", disabled: true),
         separator(),
         submenu("Export", [item("PDF", {:export, :pdf}, key: "primary-e")], disabled: true),
         item("Open", :open, key: "ctrl-o")
       ]}
    ]

    test "a path counts separators and finds disabled items" do
      menus = normal(@nested, :linux)
      assert Menu.lookup_path(menus, [0, 0]) == {:ok, :save}
      assert Menu.lookup_path(menus, [0, 2, 0]) == {:ok, {:export, :pdf}}
      assert Menu.lookup_path(menus, [0, 1]) == {:error, :not_an_item}
      assert Menu.lookup_path(menus, [0, 2]) == {:error, :not_an_item}

      for path <- [[9, 0], [0, 9], [0, 0, 0], [0, -1], [-1, 0], []] do
        assert Menu.lookup_path(menus, path) == {:error, :not_found}
      end
    end

    test "a shortcut finds enabled items, spelled as in the normal form" do
      menus = normal(@nested, :linux)
      assert Menu.lookup_shortcut(menus, "primary-s") == {:error, :disabled}
      assert Menu.lookup_shortcut(menus, "primary-e") == {:error, :disabled}
      assert Menu.lookup_shortcut(menus, "primary-o") == {:ok, :open}
      assert Menu.lookup_shortcut(menus, "primary-9") == {:error, :not_found}
      assert Menu.lookup_shortcut(normal(@nested, :macos), "ctrl-o") == {:ok, :open}
    end
  end

  property "a description every system accepts has no problems, and normalising twice equals once" do
    check all(menus <- MenuGenerators.description(), opts <- MenuGenerators.options()) do
      assert {once, []} = Menu.normalize(menus, opts)
      assert Menu.normalize(once, opts) == {once, []}
    end
  end

  property "every item in the description is reached by a path, with its own label" do
    check all(menus <- MenuGenerators.description(), opts <- MenuGenerators.options()) do
      {normal, []} = Menu.normalize(menus, opts)

      reached =
        for path <- paths(normal), {:ok, tag} <- [Menu.lookup_path(normal, path)] do
          {tag, at(normal, path).label}
        end

      written =
        described(menus, fn item, _off -> {item.tag, item.label} end)

      assert written -- reached == []
    end
  end

  property "every shortcut in the description finds its item, or says it is disabled" do
    check all(menus <- MenuGenerators.description(), opts <- MenuGenerators.options()) do
      {normal, []} = Menu.normalize(menus, opts)

      for {key, tag, disabled} <- described(menus, &{key(&1, opts[:system]), &1.tag, &2}),
          key != nil do
        expected = if disabled, do: {:error, :disabled}, else: {:ok, tag}
        assert Menu.lookup_shortcut(normal, key) == expected
      end
    end
  end

  property "no two items share a shortcut, and every one left out is told" do
    check all(menus <- MenuGenerators.clashing(), opts <- MenuGenerators.options()) do
      {normal, problems} = Menu.normalize(menus, opts)
      keys = for path <- paths(normal), %{key: key} when key != nil <- [at(normal, path)], do: key
      assert keys == Enum.uniq(keys)

      # Each item has its place as its tag, so one that lost its shortcut can be told apart.
      for {key, tag} <- described(menus, fn i, _ -> {key(i, opts[:system]), i.tag} end),
          key != nil,
          Enum.any?(paths(normal), &match?(%{tag: ^tag, key: nil}, at(normal, &1))) do
        assert {Tuple.to_list(tag), :shortcut_taken} in problems
      end
    end
  end

  property "a label is shown as written, but for a letter added in brackets off a Mac" do
    check all(
            labels <- MenuGenerators.labels_with_letters(MenuGenerators.odd_label()),
            system <- member_of(@systems)
          ) do
      {normal, problems} = Menu.normalize([{"View", items(labels)}], system: system)
      assert Enum.all?(problems, &match?({[_menu, _item | _], :letter_taken}, &1))
      shown = Enum.find(normal, &(&1.label == "View")).items

      if system != :macos and problems == [] do
        for {{_label, letter}, item} when letter != nil <- Enum.zip(labels, shown),
            do: assert(item.mnemonic == String.downcase(letter))
      end

      for {{label, letter}, item} <- Enum.zip(labels, shown), item.label != label do
        assert system != :macos and letter != nil
        at = item.mnemonic_at
        <<before::binary-size(^at), rest::binary>> = item.label
        assert String.ends_with?(before, "(")
        <<shown::utf8, ")", rest::binary>> = rest
        assert String.downcase(<<shown::utf8>>) == item.mnemonic
        assert binary_part(before, 0, byte_size(before) - 1) <> rest == label
      end
    end
  end

  property "mnemonics are unique in their menu, stand in the label, and are missing only for want of a letter" do
    check all(
            labels <- MenuGenerators.labels_with_letters(MenuGenerators.label()),
            menus <- MenuGenerators.description(),
            opts <- MenuGenerators.options(),
            opts = Keyword.replace!(opts, :system, :windows)
          ) do
      {normal, problems} = Menu.normalize([{"Letters", items(labels)} | menus], opts)
      assert_scopes(normal)
      assert Enum.all?(problems, &match?({[_menu, _item | _], :letter_taken}, &1))
    end
  end

  property "any term gives menus to show and a way out, and a message for all that is wrong" do
    check all(
            term <- MenuGenerators.anything(),
            opts <- one_of([MenuGenerators.options(), MenuGenerators.junk()])
          ) do
      {normal, problems} = Menu.normalize(term, opts)
      Enum.each(normal, &assert_normal/1)
      assert normal == [] or tag?(normal, :quit)
      assert {^normal, _problems} = Menu.normalize(normal, opts)
      assert problems == Enum.uniq(problems)

      for {path, kind} <- problems do
        assert given?(term, path)
        assert String.ends_with?(Menu.explain(kind), ".")
      end

      if Keyword.keyword?(opts) and opts[:system] in @systems do
        assert problems == [] == (Menu.validate(term, opts) == :ok)
      end
    end
  end

  # Whether there is something at `path` in a description, whatever that is.
  defp given?(_term, []), do: true
  defp given?({_title, items}, path), do: given?(items, path)
  defp given?({_title, items, _opts}, path), do: given?(items, path)
  defp given?(%{items: items}, path), do: given?(items, path)
  defp given?([entry | _rest], [0 | path]), do: given?(entry, path)
  defp given?([_entry | rest], [index | path]), do: given?(rest, [index - 1 | path])
  defp given?(_term, _path), do: false

  defp normal(menus, system) do
    {normal, []} = Menu.normalize(menus, system: system)
    normal
  end

  defp menu(menus, label, system), do: menus |> normal(system) |> Enum.find(&(&1.label == label))

  defp keys(menus, system) do
    normal = normal(menus, system)

    for path <- paths(normal),
        %{kind: :item, tag: tag, key: key, os_action: action} <- [at(normal, path)],
        tag in [:close_window, :settings] or (action == nil and tag not in [:about]),
        into: %{},
        do: {tag, key}
  end

  defp tag?(menus, tag), do: Enum.any?(paths(menus), &(Menu.lookup_path(menus, &1) == {:ok, tag}))

  # What the native side may count on.
  defp assert_normal(%{kind: :separator} = entry), do: assert(map_size(entry) == 1)

  defp assert_normal(entry) do
    assert String.valid?(entry.label) and String.trim(entry.label) != ""
    refute entry.label =~ ~r/[\x{0}-\x{1F}\x{7F}-\x{9F}\x{2028}\x{2029}]/u

    fields =
      case entry.kind do
        :menu -> [:items]
        :submenu -> [:disabled, :icon, :items]
        :system_menu -> [:type]
        :item -> [:checked, :disabled, :icon, :in_dialog, :key, :os_action, :repeat, :tag]
      end

    assert Enum.sort(Map.keys(entry) -- [:kind, :label, :mnemonic, :mnemonic_at]) == fields

    for flag <- [:checked, :disabled],
        is_map_key(entry, flag),
        do: assert(entry[flag] in [true, false])

    if entry[:key], do: assert(byte_size(entry.key) > 0)
    Enum.each(Map.get(entry, :items, []), &assert_normal/1)
  end

  defp key(%{key: key}, system) do
    key = if is_list(key), do: Keyword.get(key, system, key[:other]), else: key

    if key == nil or system == :macos,
      do: key,
      else: String.replace_prefix(key, "ctrl-", "primary-")
  end

  defp outline(menus, opts) do
    {normal, []} = Menu.normalize(menus, opts)

    for %{label: label, items: items} <- normal do
      {label,
       Enum.map(items, fn
         %{kind: :item} = item -> {item.label, item.tag, item.key}
         %{kind: :system_menu, type: type} -> type
         %{kind: kind} -> kind
       end)}
    end
  end

  defp letters(menu),
    do: for(%{label: label, mnemonic: letter} <- menu.items, do: {label, letter})

  defp items(labels) do
    Enum.map(labels, fn
      {label, letter} -> item(label, :a, letter: letter)
      label -> item(label, :a)
    end)
  end

  defp mnemonics(labels) do
    [%{items: items} | _rest] = normal([{"View", items(labels)}, {"File", []}], :linux)
    for item <- items, do: {item.label, item.mnemonic, item.mnemonic_at}
  end

  defp described(menus, fun), do: Enum.flat_map(menus, &described(&1, false, fun))

  defp described({_label, items}, disabled, fun),
    do: Enum.flat_map(items, &described(&1, disabled, fun))

  defp described(%{kind: :item} = item, disabled, fun),
    do: [fun.(item, disabled or item.disabled)]

  defp described(%{items: items} = submenu, disabled, fun),
    do: Enum.flat_map(items, &described(&1, disabled or submenu.disabled, fun))

  defp described(_standard, _disabled, _fun), do: []

  defp paths(entries) do
    entries
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{items: items}, index} -> [[index] | Enum.map(paths(items), &[index | &1])]
      {_entry, index} -> [[index]]
    end)
  end

  defp at(entries, [index]), do: Enum.at(entries, index)
  defp at(entries, [index | rest]), do: at(Enum.at(entries, index).items, rest)

  defp assert_scopes(entries) do
    letters = for %{mnemonic: letter} when letter != nil <- entries, do: letter
    assert letters == Enum.uniq(letters)

    for %{label: label, mnemonic: letter, mnemonic_at: at} <- entries do
      if letter do
        <<_before::binary-size(^at), rest::binary>> = label
        shown = rest |> String.normalize(:nfc) |> String.downcase()
        assert String.starts_with?(shown, letter)
      else
        assert ~r/[a-z0-9]/
               |> Regex.scan(String.downcase(label))
               |> List.flatten()
               |> Enum.uniq()
               |> Kernel.--(letters) == []
      end
    end

    for %{items: items} <- entries, do: assert_scopes(items)
  end
end
