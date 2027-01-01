defmodule Hob.TestSupport.MenuGenerators do
  @moduledoc """
  Generators for `Hob.Menu`: descriptions that every system accepts, and terms that mostly none
  does.
  """

  import StreamData

  alias Hob.Menu

  # "E" with a combining accent is one letter made of two characters.
  @labels [
    "New",
    "Open…",
    "Save",
    "Save As…",
    "Find & Replace",
    "R&D",
    "2 Columns",
    "Édition",
    "E\u0301diter",
    "Übersicht",
    "Файл",
    "Правка",
    "Άνοιγμα",
    "Αρχείο",
    "ファイル",
    "編集",
    "表示(V)",
    "開く…"
  ]

  # None of these is a standard shortcut on any system, and no two are the same keys anywhere.
  @shortcuts ~w(primary-1 primary-2 primary-3 primary-! primary-- primary-+ primary-[ primary-]
                primary-e primary-shift-e primary-shift-s primary-alt-home ctrl-shift-k ctrl-t
                primary-delete shift-delete alt-left alt-right f2 f5 shift-f5 delete r
                ctrl-tab ctrl-shift-tab insert)

  @tags [:new, :export, 7, 1.5, "paper", {:open, "/tmp/ä"}, {:show_hidden, true}] ++
          [:about, :settings, :quit, :close_window]

  @doc "Options for `Hob.Menu.normalize/2`."
  @spec options() :: StreamData.t(keyword())
  def options do
    {member_of([:macos, :windows, :linux]), member_of(["Demo", "R&D", "Q & A", "メモ帳"]), boolean()}
    |> map(fn {system, name, settings} ->
      [system: system, app_name: name, settings: settings]
    end)
  end

  @doc "A description every system accepts."
  @spec description() :: StreamData.t(list())
  def description do
    standard =
      map({subset([:edit, :window, :help]), list_of(entry(1), max_length: 3)}, fn
        {[], _items} -> []
        {[title | titles], []} -> [title | titles]
        {[title | titles], items} -> [{title, items} | titles]
      end)

    {list_of(menu(member_of(@labels)), max_length: 4), standard, shuffle(@shortcuts)}
    |> map(fn {menus, standard, shortcuts} ->
      {menus, _left} =
        Enum.map_reduce(menus ++ standard, shortcuts, fn
          {title, entries}, left ->
            {entries, left} = give_shortcuts(entries, left)
            {{title, entries}, left}

          title, left ->
            {title, left}
        end)

      menus
    end)
  end

  @doc """
  Descriptions with shortcuts given twice, or hob's own. The tag of each item is its number, so
  that it can be found again.
  """
  @spec clashing() :: StreamData.t(list())
  def clashing do
    shortcut =
      member_of(
        ~w(primary-s ctrl-s f2 primary-h primary-q primary-w f1 primary-?) ++
          ["primary-,", nil, [macos: "f2", other: "primary-s"], [linux: "primary-h"]]
      )

    {list_of(list_of(shortcut, max_length: 5), max_length: 3), subset([:edit, :window, :help])}
    |> map(fn {menus, standard} ->
      menus =
        for {items, menu} <- Enum.with_index(menus) do
          {"Menu #{menu}",
           for {key, index} <- Enum.with_index(items) do
             Menu.item("Item #{menu}.#{index}", {menu, index}, key: key)
           end}
        end

      menus ++ standard
    end)
  end

  @doc "An ordinary label."
  @spec label() :: StreamData.t(String.t())
  def label, do: member_of(@labels)

  @doc "A label of `&`, brackets, letters, kana and marks that join the character before them."
  @spec odd_label() :: StreamData.t(String.t())
  def odd_label do
    [
      "&",
      "&",
      "(",
      ")",
      "（",
      "）",
      " ",
      "a",
      "B",
      "é",
      "フ",
      "開",
      "…",
      "\u0301",
      "\uFE0F",
      "\u200D"
    ]
    |> member_of()
    |> list_of(min_length: 1, max_length: 12)
    |> map(&Enum.join/1)
    |> filter(&(String.trim(&1) != ""))
  end

  @doc "Labels from `label`, some with a letter asked for."
  @spec labels_with_letters(StreamData.t(String.t())) :: StreamData.t([{String.t(), String.t()}])
  def labels_with_letters(label) do
    letter = member_of([nil, nil, "a", "B", "s", "é", "ф", "ώ", "7", "ß"])
    list_of(tuple({label, letter}), min_length: 1, max_length: 8)
  end

  @doc "Anything: plain terms, and descriptions with something wrong at any place."
  @spec anything() :: StreamData.t(term())
  def anything do
    label = one_of([label(), odd_label(), junk()])

    entry =
      one_of([
        junk(),
        constant(:separator),
        map({label, junk(), wrong_options()}, fn {label, tag, opts} ->
          Menu.item(label, tag, opts)
        end),
        map({label, one_of([junk(), list_of(junk(), max_length: 2)]), wrong_options()}, fn
          {label, items, opts} -> Menu.submenu(label, items, opts)
        end),
        map({member_of([:item, :submenu, :separator, :system_menu]), wrong_options()}, fn
          {kind, opts} ->
            Map.merge(
              %{kind: kind, label: "A", tag: :a, items: []},
              if(List.improper?(opts), do: %{opts: opts}, else: Map.new(opts))
            )
        end)
      ])

    items = one_of([junk(), list_of(entry, max_length: 4)])

    menu =
      one_of([tuple({label, items}), tuple({label, items, one_of([junk(), wrong_options()])})])

    one_of([junk(), list_of(one_of([menu, menu, junk(), constant(:edit)]), max_length: 3)])
  end

  defp menu(label), do: tuple({label, list_of(entry(2), max_length: 7)})

  defp entry(0), do: frequency([{1, constant(:separator)}, {5, item()}])

  defp entry(depth) do
    submenu =
      map({member_of(@labels), list_of(entry(depth - 1), max_length: 4), boolean()}, fn
        {label, items, disabled} -> Menu.submenu(label, items, disabled: disabled)
      end)

    frequency([{1, constant(:separator)}, {5, item()}, {2, submenu}])
  end

  # `key: true` and `key: :each` (one for macOS, one for the others) are replaced by shortcuts of
  # their own once the whole description is known.
  defp item do
    map(
      {member_of(@labels), member_of(@tags), boolean(), boolean(), member_of([nil, true, :each])},
      fn
        {label, tag, checked, disabled, key} ->
          Menu.item(label, tag, checked: checked, disabled: disabled, key: key)
      end
    )
  end

  defp give_shortcuts(entries, shortcuts) do
    Enum.map_reduce(entries, shortcuts, fn
      %{key: true} = item, [shortcut | left] ->
        {%{item | key: shortcut}, left}

      %{key: :each} = item, [mac, other | left] ->
        {%{item | key: [macos: mac, other: other]}, left}

      %{kind: :item} = item, left ->
        {%{item | key: nil}, left}

      %{items: items} = submenu, left ->
        {items, left} = give_shortcuts(items, left)
        {%{submenu | items: items}, left}

      :separator, left ->
        {:separator, left}
    end)
  end

  defp subset(list) do
    list_of(member_of(list), max_length: length(list)) |> map(&Enum.uniq/1)
  end

  defp wrong_options do
    option = member_of([:key, :checked, :disabled, :icon, :letter, :os_action, :unknown, :kind])
    options = list_of(tuple({option, junk()}), max_length: 2)
    one_of([options, options, map(options, &([{:letter, "a"} | &1] ++ :end))])
  end

  @doc "Terms that mostly belong nowhere in a description."
  @spec junk() :: StreamData.t(term())
  def junk do
    # Capped: at the sizes a long run reaches, `term/0` takes minutes to make its terms.
    [
      term(),
      string(:utf8, max_length: 4),
      maybe_improper_list_of(term(), term()),
      member_of([
        "primary-s",
        "ctrl-s",
        "--",
        "-",
        "&",
        "&&",
        "",
        " ",
        "a\nb",
        <<255>>,
        <<1::1>>
      ]),
      member_of([nil, true, [], {}, %{}, [], [:edit | :window], {"File", [:separator | 1]}]),
      map(constant(nil), fn _nil -> self() end),
      constant(&is_atom/1)
    ]
    |> one_of()
    |> scale(&min(&1, 20))
  end
end
