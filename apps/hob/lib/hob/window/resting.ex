defmodule Hob.Window.Resting do
  @moduledoc """
  What rests while a dialog is open: `UI.Overlay.dialog` is modal, so the page behind it hears no key.

  The window's shortcuts are left out of the frame, and the items of its menus that only send a click
  are disabled in it. `in_dialog: true` on one keeps it. What the system or hob does itself goes on:
  Copy in a field of the dialog, Close, Quit.

  It is done in the frame, so it holds from the moment the window asks for the dialog, before that is
  drawn, and for every native side alike.
  """

  @spec rest(Hob.Native.frame()) :: Hob.Native.frame()
  def rest(%{menus: [], shortcuts: []} = frame), do: frame

  def rest(%{tree: tree, menus: menus, shortcuts: shortcuts} = frame) do
    if dialog_open?(tree) do
      %{frame | menus: resting(menus), shortcuts: Enum.filter(shortcuts, & &1.in_dialog)}
    else
      frame
    end
  end

  # What is in a closed dialog isn't on the screen.
  defp dialog_open?(%{type: :ui_dialog, attrs: %{open: true}}), do: true

  defp dialog_open?(%{type: :ui_dialog, children: children}),
    do: Enum.any?(children, &(match?(%{type: :ui_dialog_trigger}, &1) and dialog_open?(&1)))

  defp dialog_open?(%{children: children}) when is_list(children),
    do: Enum.any?(children, &dialog_open?/1)

  defp dialog_open?(_text), do: false

  # `:read_menus` can be the app's own, and give anything.
  defp resting(menus) when is_list(menus), do: Enum.map(menus, &entry/1)
  defp resting(menus), do: menus

  defp entry(%{kind: :item, os_action: nil, in_dialog: false} = item),
    do: %{item | disabled: true}

  defp entry(%{items: items} = menu), do: %{menu | items: resting(items)}
  defp entry(entry), do: entry
end
