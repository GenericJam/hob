defmodule GPUI.Inspector.Args do
  @moduledoc false
  # Command arguments (string keys, as on the wire) that the endpoint
  # (`GPUI.Inspector.Server`) and the test generator (`GPUI.Inspector.Flow.Codegen`) must
  # read alike: a flow that fails to replay fails to convert, with the same message.

  @doc "`touch`'s `by`, the points a pan moves, as options."
  @spec by!(map()) :: [by: {number(), number()}]
  def by!(args) do
    case args["by"] do
      nil -> []
      [dx, dy] when is_number(dx) and is_number(dy) -> [by: {dx, dy}]
      other -> raise ArgumentError, "by must be [dx, dy] points, got: #{inspect(other)}"
    end
  end

  @doc "`move_window`'s `x` and `y`, or nil when it only names a display."
  @spec position!(map()) :: {number(), number()} | nil
  def position!(args) do
    case {args["x"], args["y"]} do
      {nil, nil} -> nil
      {x, y} when is_number(x) and is_number(y) -> {x, y}
      other -> raise ArgumentError, "move_window needs both x and y, got: #{inspect(other)}"
    end
  end
end
