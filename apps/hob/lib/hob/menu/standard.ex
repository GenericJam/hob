defmodule Hob.Menu.Standard do
  @moduledoc """
  What each system expects in its menus beyond what the author described. The guides behind each
  choice are in `decisions/2026-12-30-where-standard-menu-items-live.md`.

  About, Settings and Quit are in the app menu on a Mac. Windows and Linux have no app menu: Quit
  ends File (Windows calls it Exit), About ends Help, and Settings ends File on Windows and Edit
  on Linux, where it is called Preferences. Close is in File everywhere.

  Exit has no shortcut on Windows. Alt+F4 closes one window, and with several open a menu item
  holding it would quit the app instead.

  Menus are found by their English titles, "File", "Edit" and "Help". An app in another language
  describes `:about`, `:settings` and `:quit` items itself, and they stay where it put them; on a
  Mac they move to the app menu.
  """

  alias Hob.Menu.{Check, Shortcut}

  @type config :: %{system: Hob.Menu.system(), app_name: String.t(), settings: boolean()}

  @doc "The menus `Hob.Menu.Check` read, on `config.system`, with the letters asked for."
  @spec expand([Check.menu()], config()) :: [map()]
  def expand(menus, %{system: system} = config) do
    menus
    |> Enum.map(&menu(&1, config))
    |> give_usual_keys(system)
    |> add_close(List.keymember?(menus, :window, 0), system)
    |> add_app_items(config)
  end

  defp menu({title, items, letter, at}, %{system: system} = config) do
    items = Enum.map(items, &entry(&1, system))

    case title do
      :edit -> new_menu("Edit", extend(edit_items(system), items), letter, at)
      :window -> new_menu("Window", extend(window_items(system), items), letter, at)
      :help -> new_menu("Help", extend([help_item(config)], items), letter, at)
      title -> new_menu(title, items, letter, at)
    end
  end

  # Without `at` it is hob's own.
  defp new_menu(label, items, letter \\ nil, at \\ nil),
    do: %{kind: :menu, label: label, items: items, letter: letter, at: at}

  defp extend(standard, []), do: standard

  defp extend(standard, items),
    do: tidy(Enum.map(standard, &yield_letter(&1, items)) ++ [separator() | items])

  # Only `nil` asks for the usual shortcut: a list without this system asks for none.
  defp entry(%{kind: :item, key: nil} = item, _system), do: put_own(item, :usual)

  defp entry(%{kind: :item} = item, system),
    do: put_own(item, Shortcut.for_system(item.key, system))

  defp entry(%{items: items} = submenu, system),
    do: %{submenu | items: Enum.map(items, &entry(&1, system))}

  defp entry(separator, _system), do: separator

  # These tags stand for hob's own items, also when the author writes the item.
  defp put_own(item, key),
    do: %{item | key: key, os_action: item.os_action || own_action(item.tag)}

  defp own_action(tag) when tag in [:quit, :close_window], do: tag
  defp own_action(_tag), do: nil

  # One item with a tag has its shortcut, since two that do the same are no clash: the first that
  # can be chosen, or if none can, the first.
  defp give_usual_keys(menus, system) do
    {menus, given} = give_usual_keys(menus, [], true, system)
    {menus, _given} = give_usual_keys(menus, given, false, system)
    menus
  end

  defp give_usual_keys(entries, given, only_enabled?, system) do
    Enum.map_reduce(entries, given, fn
      %{key: :usual, disabled: true} = item, given when only_enabled? ->
        {item, given}

      %{key: :usual, tag: tag} = item, given ->
        {%{item | key: if(tag not in given, do: usual_key(tag, system))}, [tag | given]}

      %{items: _items, disabled: true} = submenu, given when only_enabled? ->
        {submenu, given}

      %{items: items} = menu, given ->
        {items, given} = give_usual_keys(items, given, only_enabled?, system)
        {%{menu | items: items}, given}

      entry, given ->
        {entry, given}
    end)
  end

  defp usual_key(:settings, _system), do: "primary-,"
  defp usual_key(:close_window, _system), do: "primary-w"
  defp usual_key(:quit, system) when system != :windows, do: "primary-q"
  defp usual_key(_tag, _system), do: nil

  defp edit_items(system) do
    redo = if system == :windows, do: "primary-y", else: "primary-shift-z"

    [
      item("Undo", :undo, letter: "u", key: "primary-z", os_action: :undo),
      item("Redo", :redo, letter: "r", key: redo, os_action: :redo),
      separator(),
      item("Cut", :cut, letter: "t", key: "primary-x", os_action: :cut),
      item("Copy", :copy, letter: "c", key: "primary-c", os_action: :copy),
      item("Paste", :paste, letter: "p", key: "primary-v", os_action: :paste)
    ] ++
      if(system == :macos, do: [], else: [separator()]) ++
      [item("Select All", :select_all, letter: "a", key: "primary-a", os_action: :select_all)]
  end

  defp window_items(:macos) do
    [
      item("Minimize", :minimize, key: "primary-m", os_action: :minimize),
      item("Zoom", :zoom, os_action: :zoom),
      separator(),
      item("Bring All to Front", :bring_all_to_front, os_action: :bring_all_to_front)
    ]
  end

  defp window_items(_system) do
    [
      item("Minimize", :minimize, letter: "n", os_action: :minimize),
      item("Maximize", :zoom, letter: "x", os_action: :zoom)
    ]
  end

  defp help_item(%{system: :linux}), do: item("Contents", :help, letter: "c", key: "f1")

  defp help_item(%{system: system, app_name: name}) do
    key = if system == :macos, do: "primary-?", else: "f1"
    item("#{name} Help", :help, letter: "h", key: key)
  end

  # A Mac app without a File menu has only Window left for it; elsewhere Quit needs File anyway.
  defp add_close(menus, wanted?, system) do
    home = if system == :macos and find(menus, "File") == nil, do: "Window", else: "File"
    add(menus, wanted?, home, own_item("Close", :close_window, system, letter: "c"))
  end

  defp add_app_items(menus, %{system: :macos} = config) do
    name = config.app_name
    {about, menus} = take(menus, :about)
    {settings, menus} = take(menus, :settings)
    {quit, menus} = take(menus, :quit)
    settings = settings || if(config.settings, do: own_item("Settings…", :settings, :macos))

    items =
      [about || item("About #{name}", :about), separator()] ++
        if(settings, do: [settings, separator()], else: []) ++
        [
          %{kind: :system_menu, type: :services, label: "Services"},
          separator(),
          item("Hide #{name}", :hide, key: "primary-h", os_action: :hide),
          item("Hide Others", :hide_others, key: "primary-alt-h", os_action: :hide_others),
          item("Show All", :show_all, os_action: :show_all),
          separator(),
          quit || own_item("Quit #{name}", :quit, :macos)
        ]

    [new_menu(name, items) | menus]
  end

  defp add_app_items(menus, %{system: system} = config) do
    {{settings, settings_letter}, settings_home, {quit, quit_letter}} =
      case system do
        :windows -> {{"Settings", nil}, "File", {"Exit", "x"}}
        :linux -> {{"Preferences", "e"}, "Edit", {"Quit", "q"}}
      end

    settings_home = if find(menus, settings_home), do: settings_home, else: "File"

    menus
    |> add(
      config.settings,
      settings_home,
      own_item(settings, :settings, system, letter: settings_letter)
    )
    |> add(true, "File", own_item(quit, :quit, system, letter: quit_letter))
    |> add(true, "Help", item("About #{config.app_name}", :about, letter: "a"))
  end

  defp add(menus, wanted?, home, item) do
    cond do
      not wanted? or tag?(menus, item.tag) -> menus
      find(menus, home) -> append(menus, home, item)
      home == "Help" -> menus ++ [new_menu(home, [item])]
      true -> [new_menu(home, [item]) | menus]
    end
  end

  defp append(menus, title, item) do
    List.update_at(menus, find(menus, title), fn menu ->
      %{menu | items: tidy(menu.items ++ [separator(), yield_letter(item, menu.items)])}
    end)
  end

  # The usual letter, Alt F X for Exit, unless the author gave it to an item of theirs.
  defp yield_letter(%{letter: letter} = item, others) do
    if Enum.any?(others, &(Map.get(&1, :letter) == letter)), do: %{item | letter: nil}, else: item
  end

  defp yield_letter(separator, _others), do: separator

  defp find(menus, title),
    do: Enum.find_index(menus, &(String.downcase(&1.label) == String.downcase(title)))

  defp tag?(entries, tag) do
    Enum.any?(entries, fn
      %{kind: :item} = item -> item.tag == tag
      %{items: items} -> tag?(items, tag)
      _other -> false
    end)
  end

  # Takes the first item with `tag` out, along with the menus and separators it leaves idle.
  defp take([], _tag), do: {nil, []}

  defp take([%{kind: :item, tag: tag} = item | rest], tag), do: {item, rest}

  defp take([%{items: items} = entry | rest], tag) do
    case {take(items, tag), Map.get(entry, :disabled, false)} do
      {{nil, _items}, _disabled} ->
        keep(entry, take(rest, tag))

      {{item, left}, disabled} ->
        left = tidy(left)
        item = %{item | disabled: item.disabled or disabled}
        {item, if(left == [], do: rest, else: [%{entry | items: left} | rest])}
    end
  end

  defp take([entry | rest], tag), do: keep(entry, take(rest, tag))

  defp keep(entry, {item, rest}), do: {item, [entry | rest]}

  defp tidy(items) do
    items |> Enum.reduce([], &put_tidy/2) |> drop_separator() |> Enum.reverse()
  end

  defp put_tidy(%{kind: :separator} = line, items),
    do: if(items == [] or hd(items).kind == :separator, do: items, else: [line | items])

  defp put_tidy(item, items), do: [item | items]

  defp drop_separator([%{kind: :separator} | rest]), do: rest
  defp drop_separator(items), do: items

  defp separator, do: %{kind: :separator}

  defp own_item(label, tag, system, opts \\ []),
    do: item(label, tag, [key: usual_key(tag, system), os_action: own_action(tag)] ++ opts)

  defp item(label, tag, opts \\ []),
    do: Check.put_options(%{kind: :item, label: label, tag: tag, at: nil}, opts)
end
