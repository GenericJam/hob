defmodule Hob.Native.GPUI.Gaps do
  @moduledoc """
  Says once what the windows of `Hob.Native.GPUI` can't do yet, where nothing is refused
  (`Hob.Window.Tree`). Its docs have the whole list.
  """

  require Logger

  @doc "Runs in the window's process, and says it once for each window."
  @spec warn_of_event(atom()) :: :ok
  def warn_of_event(type),
    do: warn_once(type, "a native event #{inspect(type)} has no place in Hob.Native; left out")

  @doc "Runs in the window's process, and says it once for each window, when it first has menus."
  @spec warn_of_menus(Hob.Native.window_id(), [map()]) :: :ok
  def warn_of_menus(window_id, menus) do
    # On a Mac hob's own app menu is always there.
    if Enum.drop(menus, if(match?({:unix, :darwin}, :os.type()), do: 1, else: 0)) != [],
      do: warn_once(:menus, "window #{window_id} has menus, which can't be shown yet"),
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
