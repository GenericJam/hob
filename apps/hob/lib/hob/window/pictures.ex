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

  # The attributes that take a picture, by element.
  @attributes for component <- Hob.Schema.components(),
                  names =
                    for(
                      {name, type} <- component.attrs,
                      type in [:resource, :resource_or_id],
                      do: name
                    ),
                  names != [],
                  into: %{},
                  do: {component.tag, names}

  @type t :: MapSet.t(reference())

  @doc "The pictures in a frame's tree, as `Hob.Window.Tree.encode/1` made it."
  @spec shown(term()) :: t()
  def shown(tree), do: tree |> shown([]) |> MapSet.new()

  defp shown(%{type: type, attrs: attrs, children: children}, handles) do
    handles =
      for name <- Map.get(@attributes, type, []),
          %{__type__: :picture, handle: handle} <- [attrs[name]],
          reduce: handles,
          do: (handles -> [handle | handles])

    Enum.reduce(children, handles, &shown/2)
  end

  defp shown(_other, handles), do: handles

  @doc """
  Sees to it that the calling process is sent `:hob_collect` soon, if `now` isn't what it showed
  `before`. Returns whether it did. Also when one is only new: others may have come with it, in the
  messages before, that were never in a frame.
  """
  @spec collect_later?(t(), t()) :: boolean()
  def collect_later?(before, now) do
    changed? = not MapSet.equal?(before, now)
    if changed?, do: Process.send_after(self(), :hob_collect, @delay_ms)
    changed?
  end
end
