defmodule Hob.Window.Pictures do
  @moduledoc """
  Lets go of the pictures a window has stopped showing.

  A process holds a `Hob.Picture` it dropped until its next garbage collection, and a window that
  sits still may not have one for hours. Ten pages of 25 megapixels, shown one after the other, were
  1 GB for as long as the window was left alone. So a window collects its garbage soon after a frame
  that no longer has a picture of the frame before.
  """

  # While somebody scrolls through thumbnails, some go with every frame. Once in this time is enough.
  @delay_ms 200

  @type t :: MapSet.t(reference())

  @doc "The pictures in a frame's tree, as `Hob.Window.Tree.encode/1` made it."
  @spec shown(term()) :: t()
  def shown(tree), do: tree |> shown([]) |> MapSet.new()

  defp shown(%{type: :img, attrs: %{raster: %{__type__: :picture, handle: handle}}}, handles),
    do: [handle | handles]

  defp shown(%{children: children}, handles) when is_list(children),
    do: Enum.reduce(children, handles, &shown/2)

  defp shown(_other, handles), do: handles

  @doc """
  Sees to it that the calling process is sent `:hob_collect` soon, if one of `before` isn't in
  `now`. Returns whether it did.
  """
  @spec collect_later?(t(), t()) :: boolean()
  def collect_later?(before, now) do
    gone? = not MapSet.subset?(before, now)
    if gone?, do: Process.send_after(self(), :hob_collect, @delay_ms)
    gone?
  end
end
