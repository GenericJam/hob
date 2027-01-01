defmodule Hob.Menu do
  @moduledoc """
  The menus a window describes in `menus/1`, and what becomes of them on each system.

  These are the menus of a `Hob.Window`; an app on `Hob.Runtime` sets its own with
  `Hob.Display.Native.set_menus/2`.

      [
        {"File", [item("Save", :save, key: "primary-s"), separator(), submenu("Export", [...])]},
        :edit,
        :window
      ]

  `normalize/2` turns a description into plain maps for one system, with that system's standard
  items added. What may surprise:

    * `normalize/2` always gives menus. A user must not lose Quit and Copy because one file name
      has a line break in it, so it repairs or leaves out as little as it can and returns the
      problems beside the menus. `validate/2` is the strict one, for tests.
    * `:about`, `:settings`, `:quit` and `:close_window` are hob's own tags. An item with one of
      them replaces the item hob would have added, and has its usual shortcut.
    * The same description can be right on one system and wrong on another, because their standard
      shortcuts differ. `validate/2` checks all three from any of them.
    * Labels are shown as they are. `&` means nothing in them; the letter that chooses an entry
      with Alt is found by hob, or asked for with `:letter`.
    * A path from `lookup_path/2` belongs to the list it was made for: menus change, and an old
      path can name another item in the new list.
  """

  alias Hob.Menu.{Check, Mnemonic, Problem, Shortcut, Standard}

  @systems [:macos, :windows, :linux]
  @names %{macos: "macOS", windows: "Windows", linux: "Linux"}

  @type system :: :macos | :windows | :linux
  @typedoc """
  What a click carries: an atom, a number, bytes, or a tuple of those. A tag need not be text: on
  Linux a file's path can be any bytes, and it has to come back as it was.
  """
  @type tag :: atom() | number() | binary() | tuple()
  @type path :: [non_neg_integer()]

  @typedoc """
  Where in the description something is wrong, and the kind: `{[0, 2], :no_label}` is the third
  entry of the first menu. `[]` is the whole description or an option of `normalize/2`. Of two
  entries that clash it is the one that loses out, or the author's if that is hob's own.
  """
  @type problem :: {path(), kind :: atom()}

  @typedoc """
  What hob or the system does for the item. The window hears `{:click, tag, info}` for an editing
  action only when no text field took it.
  """
  @type os_action ::
          :undo
          | :redo
          | :cut
          | :copy
          | :paste
          | :select_all
          | :hide
          | :hide_others
          | :show_all
          | :quit
          | :minimize
          | :zoom
          | :close_window
          | :bring_all_to_front

  @typedoc """
  An entry of the normal form. `label` is the text to show; `mnemonic` is the lowercase letter
  that chooses it with Alt, and `mnemonic_at` the byte in `label` where that letter begins.
  """
  @type normal_entry ::
          %{kind: :separator}
          | %{
              kind: :item,
              label: String.t(),
              mnemonic: String.t() | nil,
              mnemonic_at: non_neg_integer() | nil,
              tag: tag(),
              key: String.t() | nil,
              checked: boolean(),
              disabled: boolean(),
              icon: Hob.Icon.t() | nil,
              os_action: os_action() | nil,
              in_dialog: boolean(),
              repeat: boolean()
            }
          | %{
              kind: :submenu,
              label: String.t(),
              mnemonic: String.t() | nil,
              mnemonic_at: non_neg_integer() | nil,
              disabled: boolean(),
              icon: Hob.Icon.t() | nil,
              items: [normal_entry()]
            }
          | %{
              kind: :system_menu,
              type: :services,
              label: String.t(),
              mnemonic: nil,
              mnemonic_at: nil
            }

  @type normal_menu :: %{
          kind: :menu,
          label: String.t(),
          mnemonic: String.t() | nil,
          mnemonic_at: non_neg_integer() | nil,
          items: [normal_entry()]
        }

  @doc """
  An item that sends `{:click, tag, info}`, as a button does. Options: `:key`, `:checked`,
  `:disabled`, `:icon`, `:letter`, `:os_action`, `:in_dialog`, `:repeat`.

  `:key` is a shortcut, or one for each system: `[macos: "primary-[", other: "alt-left"]`.
  `nil` keeps the usual shortcut of a tag hob knows; `[other: nil]` means none.
  `:icon` is the name of an icon, as in `icon: "trash"` (`Hob.Icon`), or `Hob.Icon.from_file/1`. A name that
  isn't there leaves the item without one; `validate/2` says so, with the nearest. On Windows and Linux a
  checked item shows its tick in the icon's place.
  `:letter` is the letter that chooses the item with Alt on Windows and Linux. One that is not in
  the label is added to it there, in brackets.
  `repeat: true` sends a click again and again while the key of an item is held down.
  `in_dialog: true` keeps an item that sends a click while a dialog is open in the window; the others
  are disabled then.
  """
  @spec item(String.t(), tag(), keyword()) :: map()
  def item(label, tag, opts \\ []) when is_list(opts),
    do: Check.put_options(%{kind: :item, label: label, tag: tag}, opts)

  @doc "A menu inside a menu. Options: `:disabled`, `:icon`, `:letter`."
  @spec submenu(String.t(), list(), keyword()) :: map()
  def submenu(label, items, opts \\ []) when is_list(opts),
    do: Check.put_options(%{kind: :submenu, label: label, items: items}, opts)

  @doc "A line between items."
  @spec separator() :: :separator
  def separator, do: :separator

  @doc """
  Checks a description on every system, for an app's tests: a shortcut can be free on the
  developer's system and taken on another.

  Options as in `normalize/2`; with `:system`, only that one is checked.
  """
  @spec validate(term(), keyword()) :: :ok | {:error, [String.t()]}
  def validate(menus, opts \\ []) do
    runs =
      if Keyword.keyword?(opts) and not Keyword.has_key?(opts, :system),
        do: Enum.map(@systems, &{&1, Keyword.put(opts, :system, &1)}),
        else: [{nil, opts}]

    found =
      for {system, opts} <- runs,
          message <- menus |> read(opts) |> elem(1) |> Enum.map(&elem(&1, 2)) |> Enum.uniq(),
          do: {message, system}

    case found do
      [] -> :ok
      found -> {:error, name_systems(found, length(runs))}
    end
  end

  @doc """
  The plain maps for one system, and what was wrong with the description.

  The maps have the system's standard items added, shortcuts in one spelling, labels ready to
  show, and mnemonics on Windows and Linux. A list this function returned comes back unchanged,
  whatever the options, and is not checked again. An empty description gives no menus, except the
  app menu on a Mac.

  With something wrong, the menus are as near to the description as they can be:

    * a label that can't be shown as it is gets a space or `�` for what can't;
    * an item without a label or a tag that can be sent is left out;
    * a shortcut that can't work is left out and its item stays. One that only types something on
      some keyboards stays too. Of two items with the same one,
      the first in the bar keeps it;
    * an option that can't be used gets its default.

  A problem has no text of the description in it, because it is made to be logged while the app
  runs, and a label can be the name of somebody's file. `explain/1` says what a kind means, and
  `validate/2` tells the same problems in full. Log each once: a description that changes brings
  the same ones again.

  Options: `:system` (this one by default), `:app_name` (`"App"`) for About, Hide and Quit, and
  `:settings`, `true` when the app has settings to open.
  """
  @spec normalize(term(), keyword()) :: {[normal_menu()], [problem()]}
  def normalize(menus, opts \\ []) do
    {menus, problems} = read(menus, opts)
    {menus, problems |> Enum.map(fn {path, kind, _message} -> {path, kind} end) |> Enum.uniq()}
  end

  @doc """
  What a kind of problem from `normalize/2` means, in one sentence for a log. `nil` for any other
  atom.

  #{Enum.map_join(Problem.kinds(), "\n", fn {kind, sentence} -> "  * `#{inspect(kind)}`: #{sentence}" end)}
  """
  @spec explain(atom()) :: String.t() | nil
  def explain(kind), do: Problem.kinds()[kind]

  @doc """
  Whether two descriptions, or two normal forms, differ.

  Compare descriptions first: an equal one needs no `normalize/2`, which costs far more.
  """
  @spec changed?(term(), term()) :: boolean()
  def changed?(previous, current), do: previous !== current

  @doc """
  The tag of the item at `path`: the menu's index, then an index into each list of items.
  Separators count. A disabled item has a tag too.
  """
  @spec lookup_path([normal_menu()], path()) :: {:ok, tag()} | {:error, :not_found | :not_an_item}
  def lookup_path(menus, path) do
    case entry_at(menus, path) do
      %{kind: :item, tag: tag} -> {:ok, tag}
      nil -> {:error, :not_found}
      _entry -> {:error, :not_an_item}
    end
  end

  @doc """
  The tag of the item with `shortcut`, spelled as in the normal form, unless the item or a menu
  around it is disabled.
  """
  @spec lookup_shortcut([normal_menu()], String.t()) ::
          {:ok, tag()} | {:error, :not_found | :disabled}
  def lookup_shortcut(menus, shortcut) when is_binary(shortcut) do
    case Enum.find(items(menus, false), fn {item, _disabled} -> item.key == shortcut end) do
      nil -> {:error, :not_found}
      {_item, true} -> {:error, :disabled}
      {item, false} -> {:ok, item.tag}
    end
  end

  @doc "Every shortcut in the menus, those of disabled items included."
  @spec keys([normal_menu()]) :: [String.t()]
  def keys(menus),
    do: for({%{key: key}, _disabled} when key != nil <- items(menus, false), do: key)

  @doc "Every item that can be chosen: neither it nor a menu around it is disabled."
  @spec enabled_items([normal_menu()]) :: [normal_entry()]
  def enabled_items(menus), do: for({item, false} <- items(menus, false), do: item)

  defp read(menus, opts) do
    if normal?(menus) do
      {menus, []}
    else
      {config, option_problems} = config(opts)
      {menus, problems} = build(menus, config)
      {menus, option_problems ++ problems}
    end
  end

  # A problem on every system checked is told once, without a system.
  defp name_systems(found, checked) do
    systems = Enum.group_by(found, &elem(&1, 0), &elem(&1, 1))

    for problem <- found |> Enum.map(&elem(&1, 0)) |> Enum.uniq() do
      if length(systems[problem]) == checked,
        do: problem,
        else: "on #{Enum.map_join(systems[problem], " and ", &@names[&1])}: #{problem}"
    end
  end

  defp normal?([_ | _] = menus) do
    not List.improper?(menus) and
      Enum.all?(menus, &match?(%{kind: :menu, label: _, items: _, mnemonic_at: _}, &1))
  end

  defp normal?(_menus), do: false

  defp config(opts) do
    keyword? = Keyword.keyword?(opts)
    given = if keyword?, do: Map.new(opts), else: %{}
    config = Map.merge(%{system: Shortcut.this_system(), app_name: "App", settings: false}, given)
    {app_name, name_problems} = Check.text(config.app_name)

    problems =
      for {false, kind, message} <- [
            {keyword?, :bad_options, "options must be a keyword list, got #{inspect(opts)}"},
            {config.system in @systems, :bad_system,
             "option :system must be :macos, :windows or :linux, got #{inspect(config.system)}"},
            {is_boolean(config.settings), :bad_settings,
             "option :settings must be true or false, got #{inspect(config.settings)}"}
          ],
          do: {[], kind, message}

    name_problems =
      for {_kind, text} <- name_problems, do: {[], :bad_app_name, "option :app_name #{text}"}

    unknown =
      for option <- Map.keys(given) -- [:system, :app_name, :settings] do
        {[], :unknown_option,
         "unknown option #{inspect(option)}; the options are :system, :app_name and :settings"}
      end

    {%{
       system: if(config.system in @systems, do: config.system, else: Shortcut.this_system()),
       app_name: app_name || "App",
       settings: config.settings not in [nil, false]
     }, problems ++ name_problems ++ unknown}
  end

  defp build([], %{system: system}) when system != :macos, do: {[], []}

  defp build(menus, %{system: system} = config) do
    {menus, problems} = Check.read(menus)

    {menus, {_seen, clashes}} =
      menus |> Standard.expand(config) |> settle_keys([], {%{}, []}, system)

    alt = for {item, _} <- items(menus, false), key = Shortcut.alt_character(item.key), do: key
    {menus, letter_problems} = Mnemonic.assign(menus, system, alt)
    {menus, problems ++ Enum.reverse(clashes, letter_problems)}
  end

  # Takes away the shortcuts that can't work on `system`. `seen` has the item with each kept
  # one, and the labels that lead to it.
  defp settle_keys(entries, path, acc, system) do
    Enum.map_reduce(entries, acc, fn
      %{key: key} = item, {seen, problems} when key != nil ->
        path = [item.label | path]

        case key_problem(item, path, seen, system) do
          nil ->
            {item, {Map.put(seen, key, {item, path}), warned(item, path, system) ++ problems}}

          problem ->
            {%{item | key: nil}, {seen, [problem | problems]}}
        end

      %{items: items} = menu, acc ->
        {items, acc} = settle_keys(items, [menu.label | path], acc, system)
        {%{menu | items: items}, acc}

      entry, acc ->
        {entry, acc}
    end)
  end

  defp key_problem(%{key: key} = item, path, seen, system) do
    case {Shortcut.problem(key, item.os_action, system), seen} do
      {{kind, reason}, _seen} ->
        {item.at, kind, "#{place(path)} has the shortcut #{inspect(key)}, which #{reason}"}

      {nil, %{^key => {other, other_path}}} ->
        {item.at || other.at, :shortcut_taken,
         "the shortcut #{inspect(key)} is on both #{place(other_path)} and #{place(path)}; give " <>
           "one of them another"}

      _free ->
        nil
    end
  end

  defp warned(item, path, system) do
    case Shortcut.warning(item.key, system) do
      nil ->
        []

      {kind, reason} ->
        [{item.at, kind, "#{place(path)} has the shortcut #{inspect(item.key)}, which #{reason}"}]
    end
  end

  defp place(path), do: path |> Enum.reverse() |> Enum.join(" > ")

  # Every item, and whether it is disabled by itself or by a menu around it.
  defp items(entries, disabled) do
    Enum.flat_map(entries, fn
      %{kind: :item} = item -> [{item, disabled or item.disabled}]
      %{items: items} = menu -> items(items, disabled or Map.get(menu, :disabled, false))
      _other -> []
    end)
  end

  defp entry_at(entries, [index | rest]) when is_integer(index) and index >= 0 do
    case {Enum.fetch(entries, index), rest} do
      {{:ok, entry}, []} -> entry
      {{:ok, %{items: items}}, rest} -> entry_at(items, rest)
      _other -> nil
    end
  end

  defp entry_at(_entries, _path), do: nil
end
