defmodule Hob.Native.GPUI.Menus do
  @moduledoc """
  Makes what the native side takes of a frame's menus, the normal form of `Hob.Menu`.

  The shortcuts of items that are only a click go with the window's own (`Hob.Native.GPUI.Shortcuts`).
  """

  alias Hob.Event.Tag

  @type letter :: {at :: non_neg_integer(), letter :: String.t()} | nil
  @type menu :: %{label: String.t(), letter: letter(), items: [entry()]}
  @type entry :: :separator | {:item, map()} | {:submenu, map()} | {:services, String.t()}

  @spec to_payload([Hob.Menu.normal_menu()]) :: [menu()]
  def to_payload(menus) do
    for menu <- menus, do: %{label: menu.label, letter: letter(menu), items: entries(menu.items)}
  end

  @doc "Whether an entry has an icon, which isn't drawn yet."
  @spec icon?([Hob.Menu.normal_menu() | Hob.Menu.normal_entry()]) :: boolean()
  def icon?(entries),
    do: Enum.any?(entries, &(Map.get(&1, :icon) != nil or icon?(Map.get(&1, :items, []))))

  defp entries(entries), do: Enum.map(entries, &entry/1)

  defp entry(%{kind: :separator}), do: :separator
  defp entry(%{kind: :system_menu, type: :services, label: label}), do: {:services, label}

  defp entry(%{kind: :submenu} = submenu) do
    {:submenu,
     %{
       label: submenu.label,
       letter: letter(submenu),
       disabled: submenu.disabled,
       items: entries(submenu.items)
     }}
  end

  defp entry(%{kind: :item} = item) do
    {:item,
     %{
       label: item.label,
       letter: letter(item),
       tag: Tag.encode(:click, item.tag),
       key: item.key,
       checked: item.checked,
       disabled: item.disabled,
       does: item.os_action && Atom.to_string(item.os_action)
     }}
  end

  defp letter(%{mnemonic: nil}), do: nil
  defp letter(%{mnemonic: letter, mnemonic_at: at}), do: {at, letter}
end
