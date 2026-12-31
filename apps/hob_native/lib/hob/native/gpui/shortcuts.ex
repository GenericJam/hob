defmodule Hob.Native.GPUI.Shortcuts do
  @moduledoc """
  Makes the commands the native side takes of the shortcuts in a frame, its menu items' included.

  An item the system or hob does something for, as Copy or Quit, isn't among them: the native side finds
  its shortcut in the menus (`Hob.Native.GPUI.Menus`).
  """

  alias Hob.Event.Tag

  @type command ::
          {tag :: String.t(), shortcut :: String.t(), window_priority? :: boolean(),
           repeat? :: boolean()}

  @spec to_payload(Hob.Native.frame()) :: [command()]
  def to_payload(%{menus: menus, shortcuts: shortcuts}) do
    items =
      for %{key: key, os_action: nil, tag: tag} when key != nil <- Hob.Menu.enabled_items(menus),
          do: %{key: key, tag: tag, priority: :control, repeat: repeat?(key)}

    for %{key: key, tag: tag, priority: priority, repeat: repeat} <- items ++ shortcuts,
        do: {Tag.encode(:click, tag), key, priority == :window, repeat}
  end

  defp repeat?(key), do: Hob.Command.repeat?(%Hob.Command{id: "", shortcut: key})
end
