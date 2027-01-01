defmodule Hob.Native.GPUI.Places do
  @moduledoc "Makes what the native side takes of the size and place in a window's options."

  @type place :: %{x: float(), y: float(), maximized: boolean(), display: String.t() | nil}

  @doc "The size a window opens with, and where, if it was somewhere before."
  @spec to_native(Hob.Native.options(), {pos_integer(), pos_integer()}) ::
          {{pos_integer(), pos_integer()}, place() | nil}
  def to_native(%{place: nil, size: size}, default), do: {size || default, nil}

  def to_native(%{place: placement}, _default) do
    size = {max(round(placement.width), 1), max(round(placement.height), 1)}

    {size,
     %{
       x: placement.x / 1,
       y: placement.y / 1,
       maximized: placement.maximized,
       display: display(placement.display)
     }}
  end

  # An ID from another native side means nothing here.
  defp display(%{id: id}) when is_binary(id), do: id
  defp display(_none), do: nil
end
