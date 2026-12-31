defmodule Hob.Native.GPUI.Gaps do
  @moduledoc """
  Says once what the windows of `Hob.Native.GPUI` can't do yet, where nothing is refused
  (`Hob.Window.Tree`). Its docs have the whole list.
  """

  require Logger

  alias Hob.Native.GPUI.Menus

  @doc "Runs in the window's process, and says it once for each window."
  @spec warn_of_event(atom()) :: :ok
  def warn_of_event(type),
    do: warn_once(type, "a native event #{inspect(type)} has no place in Hob.Native; left out")

  @doc "Runs in the window's process, and says it once for each window, when a menu first has an icon."
  @spec warn_of_icons(Hob.Native.window_id(), [map()]) :: :ok
  def warn_of_icons(window_id, menus) do
    if Menus.icon?(menus),
      do: warn_once(:icons, "a menu of window #{window_id} has an icon, which isn't drawn yet"),
      else: :ok
  end

  @doc "Runs once, as `Hob.Windows` starts."
  @spec warn_of_inspector() :: :ok
  def warn_of_inspector do
    if Hob.Inspector.Server.enabled?(),
      do: Logger.warning("[hob] the inspector can't see the windows of Hob.Windows yet"),
      else: :ok
  end

  defp warn_once(what, message) do
    if Process.put({__MODULE__, what}, true) == nil,
      do: Logger.warning("[hob] " <> message),
      else: :ok
  end
end
