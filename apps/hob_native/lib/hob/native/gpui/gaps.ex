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

  defp warn_once(what, message) do
    if Process.put({__MODULE__, what}, true) == nil,
      do: Logger.warning("[hob] " <> message),
      else: :ok
  end
end
