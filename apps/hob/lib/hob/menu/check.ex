defmodule Hob.Menu.Check do
  @moduledoc """
  Reads what an app author wrote in `menus/1`, whatever the system: what can be shown of it, and
  what is wrong with the rest.

  Any term gets an answer. A title that can't be shown as it is becomes one that can, an option
  that can't be used gets its default, and only an entry with nothing to show or to send is left
  out: file names and other text from outside end up in menus.
  """

  alias Hob.Menu.{Mnemonic, Problem, Shortcut}

  @standard [:edit, :window, :help]
  @systems [:macos, :windows, :linux, :other]
  @defaults %{
    item: %{
      key: nil,
      checked: false,
      disabled: false,
      icon: nil,
      letter: nil,
      os_action: nil,
      in_dialog: false,
      repeat: false
    },
    submenu: %{disabled: false, icon: nil, letter: nil},
    menu: %{letter: nil}
  }
  @fields %{item: [:kind, :label, :tag], submenu: [:kind, :label, :items], menu: [:kind]}
  @os_actions [:undo, :redo, :cut, :copy, :paste, :select_all] ++
                [:hide, :hide_others, :show_all, :quit] ++
                [:minimize, :zoom, :close_window, :bring_all_to_front]

  @type menu ::
          {String.t() | :edit | :window | :help, [map()], letter :: String.t() | nil,
           at :: Hob.Menu.path()}

  @doc """
  `entry` with what can be used of `opts`. If that isn't all, `opts` stay in the entry as they are,
  for `read/1` to say what is wrong with them.
  """
  @spec put_options(map(), term()) :: map()
  def put_options(entry, opts) do
    defaults = @defaults[entry.kind]

    known =
      for {option, value} when is_map_key(defaults, option) <- proper(opts), do: {option, value}

    # Of an option given twice the first counts, as with `Keyword.get/2`.
    entry = defaults |> Map.merge(known |> Enum.reverse() |> Map.new()) |> Map.merge(entry)
    if opts_problems(opts, defaults) == [], do: entry, else: Map.put(entry, :opts, opts)
  end

  defp opts_problems(opts, defaults) do
    entries = proper(opts)
    names = for {option, _value} when is_map_key(defaults, option) <- entries, do: option

    malformed =
      if entries === opts,
        do: [],
        else: [bad_options: "has options that must be a keyword list, got #{inspect(opts)}"]

    repeated =
      for option <- Enum.uniq(names -- Enum.uniq(names)),
          do: {:repeated_option, "has the option #{inspect(option)} more than once"}

    allowed = defaults |> Map.keys() |> Enum.map_join(", ", &inspect/1)

    unknown =
      Enum.flat_map(entries, fn
        {option, _value} when is_map_key(defaults, option) ->
          []

        {option, _value} ->
          [unknown_option: "has unknown option #{inspect(option)}; it takes #{allowed}"]

        other ->
          [bad_options: "has #{inspect(other)} among its options; write them as key: value"]
      end)

    malformed ++ unknown ++ repeated
  end

  @doc """
  The usable part of `menus`, and what is wrong with the rest. Each entry has the place where it
  was given in `:at`, since hob moves some and adds its own.
  """
  @spec read(term()) :: {[menu()], [Problem.t()]}
  def read(menus) do
    {menus, problems} = list(menus, [], "menus", &menu/2)

    once =
      Enum.uniq_by(menus, fn {title, _items, _letter, _at} ->
        if title in @standard, do: title, else: make_ref()
      end)

    repeated =
      for {title, _items, _letter, at} <- menus -- once,
          do: {at, :menu_repeated, "#{inspect(title)} is given more than once"}

    beside =
      for {title, _items, _letter, at} <- once,
          is_binary(title),
          standard <- @standard,
          List.keymember?(once, standard, 0),
          String.downcase(title) == Atom.to_string(standard) do
        {at, :menu_beside_standard,
         "the menu #{inspect(title)} is given beside #{inspect(standard)}; put its items in " <>
           "{#{inspect(standard)}, items}"}
      end

    {once, problems ++ repeated ++ beside}
  end

  @doc "`text` as it can be shown in a menu, `nil` if there is nothing to show, and what is wrong with it."
  @spec text(term()) :: {String.t() | nil, [{atom(), String.t()}]}
  def text(text) when is_binary(text) do
    valid = String.replace_invalid(text)
    shown = if unprintable?(valid), do: replace_unprintable(valid), else: valid

    cond do
      String.trim(shown) == "" ->
        {nil, [no_label: "has an empty title"]}

      valid != text ->
        {shown, [label_not_utf8: "has a title that is not valid UTF-8: #{inspect(text)}"]}

      shown != text ->
        {shown, [label_unprintable: "has a line break or other control character in its title"]}

      true ->
        {text, []}
    end
  end

  def text(other),
    do: {nil, [label_not_text: "has a title that is not a string: #{inspect(other)}"]}

  defguardp is_unprintable(char)
            when char in 0..31 or char in 127..159 or char in [0x2028, 0x2029]

  defp unprintable?(<<char::utf8, _rest::binary>>) when is_unprintable(char), do: true
  defp unprintable?(<<_char::utf8, rest::binary>>), do: unprintable?(rest)
  defp unprintable?(<<>>), do: false

  defp replace_unprintable(text) do
    for <<char::utf8 <- text>>, into: "" do
      if is_unprintable(char), do: " ", else: <<char::utf8>>
    end
  end

  # `read` gives an entry, or `nil` to leave it out, and its problems.
  defp list(term, path, name, read) do
    entries = proper(term)

    {entries_read, problems} =
      entries
      |> Enum.with_index()
      |> Enum.map(fn {entry, index} -> read.(entry, path ++ [index]) end)
      |> Enum.unzip()

    wrong =
      if entries === term,
        do: [],
        else: [{path, :not_a_list, "#{name} must be a list, got #{inspect(term)}"}]

    {Enum.reject(entries_read, &is_nil/1), wrong ++ Enum.concat(problems)}
  end

  defp proper([entry | rest]), do: [entry | proper(rest)]
  defp proper(_end), do: []

  defp menu(standard, path) when standard in @standard, do: {{standard, [], nil, path}, []}
  defp menu({title, items}, path), do: menu({title, items, []}, path)

  defp menu({title, items, opts}, path) do
    {title, place, title_problems} =
      if title in @standard,
        do: {title, {path, inspect(title)}, []},
        else: label(title, "", path)

    {options, option_problems} = %{kind: :menu} |> put_options(opts) |> options(place)
    {items, item_problems} = items(items, place)

    {if(title, do: {title, items, options.letter, path}),
     title_problems ++ option_problems ++ item_problems}
  end

  defp menu(other, path) do
    text =
      "must be {title, items}, {title, items, letter: \"f\"}, :edit, :window or :help, " <>
        "got #{inspect(other)}"

    {nil, Problem.at([not_a_menu: text], {path, unnamed("", path)})}
  end

  defp items(items, {path, where}),
    do: list(items, path, "the items of #{where}", &entry(&1, where, &2))

  defp entry(:separator, _parent, _path), do: {%{kind: :separator}, []}

  defp entry(%{kind: :item, label: label, tag: tag} = item, parent, path) do
    {label, place, label_problems} = label(label, "#{parent} > ", path)
    {options, option_problems} = options(item, place)
    tag_problems = tag |> tag_problems() |> Problem.at(place)
    item = Map.merge(options, %{kind: :item, label: label, tag: tag, at: path})

    {if(label && tag_problems == [], do: item), label_problems ++ tag_problems ++ option_problems}
  end

  defp entry(%{kind: :submenu, label: label, items: items} = submenu, parent, path) do
    {label, place, label_problems} = label(label, "#{parent} > ", path)
    {options, option_problems} = options(submenu, place)
    {items, item_problems} = items(items, place)
    submenu = Map.merge(options, %{kind: :submenu, label: label, items: items, at: path})
    {if(label, do: submenu), label_problems ++ option_problems ++ item_problems}
  end

  defp entry(other, parent, path) do
    text = "must be made with item/3, submenu/3 or separator/0, got #{inspect(other)}"
    {nil, Problem.at([not_an_item: text], {path, unnamed("#{parent} > ", path)})}
  end

  # The label as it can be shown, and the place it names.
  defp label(label, parent, path) do
    {label, problems} = text(label)
    place = {path, if(label, do: parent <> label, else: unnamed(parent, path))}
    {label, place, Problem.at(problems, place)}
  end

  defp unnamed("", [index]), do: "menu #{index}"
  defp unnamed(parent, path), do: "#{parent}item #{List.last(path)}"

  defp options(%{kind: kind} = entry, place) do
    defaults = @defaults[kind]
    {opts, entry} = Map.pop(entry, :opts, [])

    {options, problems} =
      Enum.map_reduce(defaults, [], fn {option, default}, problems ->
        {value, wrong} = option(option, Map.get(entry, option, default))
        {{option, value}, Enum.reverse(wrong, problems)}
      end)

    # The constructors leave no other fields, but anyone can write a map.
    others = Map.to_list(Map.drop(entry, @fields[kind] ++ Map.keys(defaults)))
    unknown = opts_problems(opts, defaults) ++ opts_problems(others, defaults)
    {Map.new(options), Problem.at(unknown ++ Enum.reverse(problems), place)}
  end

  defp option(:checked, value), do: boolean(value, :checked, :bad_checked)
  defp option(:disabled, value), do: boolean(value, :disabled, :bad_disabled)
  defp option(:in_dialog, value), do: boolean(value, :in_dialog, :bad_in_dialog)
  defp option(:repeat, value), do: boolean(value, :repeat, :bad_repeat)

  defp option(:icon, nil), do: {nil, []}
  defp option(:icon, %Hob.Icon{} = icon), do: {icon, []}

  defp option(:icon, icon) do
    with {:ok, name} <- icon_name(icon),
         {:ok, icon} <- Hob.Icon.fetch(name) do
      {icon, []}
    else
      {:error, message} -> {nil, [bad_icon: "has icon: #{inspect(icon)}; #{message}"]}
    end
  end

  defp option(:letter, nil), do: {nil, []}

  defp option(:letter, letter) do
    case Mnemonic.read(letter) do
      {:ok, letter} ->
        {letter, []}

      :error ->
        {nil,
         [
           bad_letter:
             "has letter: #{inspect(letter)}; it must be one letter or digit that a keyboard " <>
               ~s(types without an input method, as in letter: "o")
         ]}
    end
  end

  defp option(:os_action, action) when action in [nil | @os_actions], do: {action, []}

  defp option(:os_action, action) do
    allowed = Enum.map_join(@os_actions, ", ", &inspect/1)
    {nil, [bad_os_action: "has os_action: #{inspect(action)}; it must be one of #{allowed}"]}
  end

  defp option(:key, key) when is_binary(key) or is_nil(key), do: shortcut(key)

  defp option(:key, keys) do
    systems = if keys != [] and Keyword.keyword?(keys), do: Keyword.keys(keys), else: [:none]

    if systems -- @systems == [] do
      {keys, problems} =
        Enum.map_reduce(keys, [], fn {system, key}, problems ->
          {key, wrong} = shortcut(key)
          {{system, key}, Enum.reverse(wrong, problems)}
        end)

      {keys, Enum.reverse(problems)}
    else
      {nil,
       [
         bad_key:
           "has key: #{inspect(keys)}; it must be a string, or one for each system, as in " <>
             ~s([macos: "primary-[", other: "alt-left"])
       ]}
    end
  end

  defp icon_name(name) when is_atom(name) and not is_boolean(name), do: {:ok, to_string(name)}

  defp icon_name(name) do
    if is_binary(name) and String.valid?(name),
      do: {:ok, name},
      else: {:error, "it must be the name of an icon"}
  end

  defp boolean(value, _option, _kind) when is_boolean(value), do: {value, []}

  defp boolean(value, option, kind),
    do: {value != nil, [{kind, "has #{option}: #{inspect(value)}; it must be true or false"}]}

  defp shortcut(nil), do: {nil, []}

  defp shortcut(key) when is_binary(key) do
    case Shortcut.check(key) do
      :ok ->
        {key, []}

      {:error, problem} ->
        {nil, [bad_shortcut: "has the shortcut #{inspect(key)}, which #{problem}"]}
    end
  end

  defp shortcut(key),
    do: {nil, [bad_shortcut: "has the shortcut #{inspect(key)}, which is not a string"]}

  defp tag_problems(tag) when tag in [nil, true, false, "", {}],
    do: [bad_tag: "has the tag #{inspect(tag)}, which names nothing; use one such as :save"]

  defp tag_problems(tag) do
    if plain_data?(tag),
      do: [],
      else: [
        bad_tag:
          "has the tag #{inspect(tag)}, which can't be sent; use an atom, a number, " <>
            "a string or other bytes, or a tuple of those"
      ]
  end

  defp plain_data?(tag) when is_tuple(tag),
    do: tag |> Tuple.to_list() |> Enum.all?(&plain_data?/1)

  # Any bytes: on Linux a file's path need not be UTF-8.
  defp plain_data?(tag), do: is_atom(tag) or is_number(tag) or is_binary(tag)
end
