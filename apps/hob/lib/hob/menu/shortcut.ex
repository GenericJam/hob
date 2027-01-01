defmodule Hob.Menu.Shortcut do
  @moduledoc """
  The shortcuts of menu items, written as `"primary-shift-s"`.

  `primary` is Command on a Mac and Ctrl elsewhere, so `"ctrl-s"` and `"primary-s"` are the same
  keys on Windows and Linux and different ones on a Mac.

  A digit or sign can't have `shift`: macOS and Linux report Shift+1 as `!` without Shift (see
  `parse_keystroke` in GPUI's platform crates), so `"primary-shift-1"` would never fire. The
  shifted character itself is the key: `"primary-!"`.
  """

  @modifiers ~w(primary ctrl alt shift)
  @named_keys ~w(up down left right home end pageup pagedown delete backspace space enter escape
                tab insert) ++
                Enum.map(1..12, &"f#{&1}")
  @key_names Enum.join(@named_keys, ", ")
  @max_bytes 64

  # What the system, or the program that manages its windows, acts on before an app sees it.
  # macOS: https://support.apple.com/en-us/102650 and
  # https://developer.apple.com/design/human-interface-guidelines/keyboards
  # Windows: https://support.microsoft.com/en-us/accessibility/windows/keyboard-shortcuts-in-windows
  # Linux: "reserved" in https://developer.gnome.org/hig/reference/keyboard.html
  @system_keys %{
    macos:
      ~w(primary-space primary-alt-space primary-ctrl-space ctrl-space ctrl-alt-space
         primary-tab primary-shift-tab primary-` primary-~ primary-alt-escape
         primary-shift-q primary-alt-shift-q primary-ctrl-q primary-alt-d primary-f5
         primary-# primary-$ primary-% primary-ctrl-# primary-ctrl-$ ctrl-up ctrl-down f11) ++
        Enum.map(1..8, &"ctrl-f#{&1}"),
    windows:
      ~w(alt-f4 alt-space alt-tab alt-shift-tab alt-escape primary-escape primary-shift-escape
         primary-alt-tab primary-alt-delete),
    linux: ~w(alt-f4 alt-f5 alt-f6 alt-shift-f6 alt-f7 alt-f8 alt-space alt-tab alt-shift-tab
         primary-alt-tab primary-alt-shift-tab primary-alt-delete)
  }

  @edit_keys %{
    "primary-z" => :undo,
    "primary-shift-z" => :redo,
    "primary-x" => :cut,
    "primary-c" => :copy,
    "primary-v" => :paste,
    "primary-a" => :select_all
  }

  @doc "The system this runs on."
  @spec this_system() :: Hob.Menu.system()
  def this_system do
    case :os.type() do
      {:unix, :darwin} -> :macos
      {:win32, _name} -> :windows
      _other -> :linux
    end
  end

  @doc "Checks how `shortcut` is written, whatever the system."
  @spec check(String.t()) :: :ok | {:error, String.t()}
  def check(shortcut) do
    cond do
      not String.valid?(shortcut) ->
        {:error, "is not valid UTF-8"}

      shortcut == "" or byte_size(shortcut) > @max_bytes ->
        {:error, "must be 1 to #{@max_bytes} bytes long"}

      shortcut != String.downcase(shortcut) ->
        {:error, ~s(must be lowercase; write Shift as "shift-")}

      shortcut in ["tab", "shift-tab"] ->
        {:error, "moves the focus in every window; add ctrl or another modifier"}

      true ->
        {modifiers, key} = split(shortcut)

        with :ok <- check_dashes(shortcut, modifiers, key),
             :ok <- check_modifiers(modifiers),
             :ok <- check_key(key),
             do: check_shift(modifiers, key)
    end
  end

  @doc "The shortcut on `system`, in its one spelling there, of a checked `:key`: one for all, or a list."
  @spec for_system(String.t() | keyword() | nil, Hob.Menu.system()) :: String.t() | nil
  def for_system(keys, system) when is_list(keys),
    do: keys |> Keyword.get(system, keys[:other]) |> for_system(system)

  def for_system("ctrl-" <> rest, system) when system != :macos, do: "primary-" <> rest
  def for_system(key, _system), do: key

  @doc "What kind of problem a canonical `shortcut` is on `system` for an item with `os_action`, and why."
  @spec problem(String.t(), atom(), Hob.Menu.system()) :: {atom(), String.t()} | nil
  def problem(shortcut, os_action, system) do
    {modifiers, key} = split(shortcut)
    edit = edit_action(shortcut, system)

    cond do
      shortcut in @system_keys[system] ->
        {:shortcut_of_system, "is taken by the system itself; choose another"}

      one_key_twice?(modifiers, system) ->
        {:shortcut_one_key, "has both primary and ctrl, which are one key there; choose another"}

      types_character?(modifiers, key, system) ->
        {:shortcut_types,
         "types a character, as Option does with every letter and sign; add primary or ctrl"}

      edit not in [nil, os_action] ->
        {:shortcut_edits_text,
         "is #{edit_name(edit)} in every text field; choose another, or give the item " <>
           "os_action: #{inspect(edit)} if that is what it does"}

      true ->
        nil
    end
  end

  @doc """
  What to say of a `shortcut` that works on `system`, but not everywhere. Unlike with a `problem/3`,
  the item keeps it.

  On Windows Ctrl+Alt is AltGr, which types a sign on many keyboards: with Q the @ of a German one.
  """
  @spec warning(String.t(), Hob.Menu.system()) :: {atom(), String.t()} | nil
  def warning(shortcut, :windows) do
    {modifiers, key} = split(shortcut)

    if "primary" in modifiers and "alt" in modifiers and character?(key),
      do:
        {:shortcut_altgr,
         "is AltGr with a character, which types a sign on many keyboards; choose another"}
  end

  def warning(_shortcut, _system), do: nil

  defp one_key_twice?(modifiers, system),
    do: system != :macos and "primary" in modifiers and "ctrl" in modifiers

  defp types_character?(modifiers, key, system),
    do: system == :macos and List.first(modifiers) == "alt" and character?(key)

  @doc "The character `shortcut` presses together with Alt alone, which a menu title can't have too."
  @spec alt_character(String.t() | nil) :: String.t() | nil
  def alt_character("alt-" <> key), do: if(character?(key), do: key)
  def alt_character(_shortcut), do: nil

  defp split(shortcut) do
    # The key can be "-" itself.
    case String.split_at(shortcut, -1) do
      {modifiers, "-"} -> {String.split(modifiers, "-", trim: true), "-"}
      _other -> shortcut |> String.split("-") |> List.pop_at(-1) |> then(fn {k, m} -> {m, k} end)
    end
  end

  defp check_dashes(shortcut, modifiers, key) do
    if Enum.join(modifiers ++ [key], "-") == shortcut,
      do: :ok,
      else: {:error, "has a \"-\" too many"}
  end

  defp check_modifiers(modifiers) do
    case Enum.reject(modifiers, &(&1 in @modifiers)) do
      [] ->
        if modifiers == Enum.filter(@modifiers, &(&1 in modifiers)),
          do: :ok,
          else:
            {:error, "must have its modifiers once each, in the order primary, ctrl, alt, shift"}

      [unknown | _rest] ->
        {:error, "has #{inspect(unknown)}, which is not one of primary, ctrl, alt and shift"}
    end
  end

  defp check_key(key) do
    if key in @named_keys or character?(key),
      do: :ok,
      else:
        {:error,
         "ends in #{inspect(key)}, which is not a key; use one ASCII character or one of " <>
           @key_names}
  end

  defp check_shift(modifiers, <<char>> = key) when char not in ?a..?z do
    if "shift" in modifiers,
      do:
        {:error,
         "would never fire, because Shift with #{inspect(key)} types another character; " <>
           ~s(name that character instead, as in "primary-!")},
      else: :ok
  end

  defp check_shift(_modifiers, _key), do: :ok

  defp character?(<<char>>), do: char in ?!..?~
  defp character?(_key), do: false

  # GPUI's text fields redo with both Ctrl+Y and Ctrl+Shift+Z outside macOS.
  defp edit_action("primary-y", system) when system != :macos, do: :redo
  defp edit_action(shortcut, _system), do: Map.get(@edit_keys, shortcut)

  defp edit_name(:select_all), do: "Select All"
  defp edit_name(action), do: action |> Atom.to_string() |> String.capitalize()
end
