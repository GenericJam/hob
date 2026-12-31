defmodule Hob.Native.RefusedTransfer do
  @moduledoc """
  Says in the log that a paste or a drop was too large. The app is told too
  (`Hob.Transfer.Payload`), and may not have thought of it.
  """

  require Logger

  @doc "Logs a native event that brings nothing because it was refused. Any other is left alone."
  @spec log(map()) :: :ok
  def log(%{value: %{target_id: id, payload: %{refused: :too_large}}}) do
    Logger.warning(
      "[hob] files dropped on #{inspect(id)} weren't taken: they are more than 100,000, " <>
        "or their paths more than 16 MiB"
    )
  end

  def log(%{value: %{refused: :too_large}}),
    do:
      Logger.warning(
        "[hob] a paste wasn't taken: the clipboard has more than 16 MiB, or 100,000 files"
      )

  def log(_event), do: :ok
end
