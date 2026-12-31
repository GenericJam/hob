defmodule Hob.History do
  @moduledoc """
  Back and forward navigation history over plain data (any term).

  Unlike a navigation stack, going back keeps the forward entries so the user can return to
  them; visiting a different place clears those forward entries.

  Things that may surprise you:

  - Calling `go/2` with the current place (`===`) is a no-op: it does not push a duplicate
    and does not clear the forward entries.
  - Equality uses `===` (not `==`), so `1` and `1.0` are treated as distinct places.
  - `jump/2` clamps at both ends so it always matches stepping `back/1` or `forward/1`
    repeatedly. This differs from browser `history.go(delta)`, which ignores out-of-range
    deltas.
  - A history starts non-empty, but `remove/2` or `reject/2` can remove every entry, leaving
    an empty history where `empty?/1` is `true` and `current/1` is `nil`. Because `nil` is
    also a valid place term, check `empty?/1` if your places can be `nil`.
  - Calling `replace/2` on an empty history inserts `place` as the new current entry instead
    of acting as a no-op.
  - When `remove/2` or `reject/2` drops the current place, it lands on the nearest surviving
    entry behind it, or ahead of it if none remain behind.
  - No step goes nowhere. After A, B, A, removing B leaves one A, and replacing B in A, B
    with A (a redirect back) leaves nothing to go back to. An entry equal to the current one
    beside it counts as not there, and is forgotten with the next step. Until then another
    `replace/2` brings it back, so a search that passes an earlier one as it is typed
    doesn't lose it.
  - The default limit is 50 entries, matching Chromium's and Firefox's per-tab session
    history limit. Older entries at the back end are dropped first.
  """

  # Matches Chromium's and Firefox's per-tab session history limit.
  @default_limit 50

  @enforce_keys [:limit]
  defstruct back: [], future: [], limit: @default_limit

  @typedoc "Any term representing a place the user can visit."
  @type place :: term()

  @typedoc "Direction from the current place for drop-down entries."
  @type direction :: :back | :forward

  @typedoc "Navigation history storing `back` (nearest first) and `future` (`[current | forward]`)."
  @type t :: %__MODULE__{
          back: [place()],
          future: [place()],
          limit: pos_integer()
        }

  @doc """
  Creates a history starting at `place`.

  Options:

  - `:limit` — maximum number of entries kept, including the current place
    (default `#{@default_limit}`). Must be a positive integer.
  """
  @spec new(place(), keyword()) :: t()
  def new(place, opts \\ []) when is_list(opts) do
    [limit: limit] = Keyword.validate!(opts, limit: @default_limit)

    unless is_integer(limit) and limit >= 1 do
      raise ArgumentError, "history limit must be a positive integer; got: #{inspect(limit)}"
    end

    %__MODULE__{back: [], future: [place], limit: limit}
  end

  @doc "Moves to `place`, clearing forward entries and dropping the oldest entries past `:limit`."
  @spec go(t(), place()) :: t()
  def go(%__MODULE__{future: [place | _]} = history, place), do: history

  def go(%__MODULE__{back: [], future: []} = history, place),
    do: %{history | future: [place]}

  def go(%__MODULE__{limit: limit} = history, place) do
    %{back: back, future: [cur | _]} = settle(history)
    new_back = Enum.take([cur | back], limit - 1)
    %{history | back: new_back, future: [place]}
  end

  @doc "Steps one place back, or returns `history` unchanged at the oldest entry."
  @spec back(t()) :: t()
  def back(%__MODULE__{} = history), do: jump(history, -1)

  @doc "Steps one place forward, or returns `history` unchanged at the newest entry."
  @spec forward(t()) :: t()
  def forward(%__MODULE__{} = history), do: jump(history, 1)

  @doc "Moves `steps` forward (positive) or back (negative), clamping at either end."
  @spec jump(t(), integer()) :: t()
  def jump(%__MODULE__{} = history, steps) when is_integer(steps) and steps < 0 do
    %{back: back, future: future} = settle(history)

    case Enum.split(back, -steps) do
      {[], _} -> history
      {moved, rest} -> %{history | back: rest, future: Enum.reverse(moved, future)}
    end
  end

  def jump(%__MODULE__{} = history, steps) when is_integer(steps) do
    %{back: back, future: future} = settle(history)

    case Enum.split(future, min(steps, length(future) - 1)) do
      {[_ | _] = moved, [_ | _] = rest} ->
        %{history | back: Enum.reverse(moved, back), future: rest}

      _nowhere_to_go ->
        history
    end
  end

  @doc """
  Puts `place` where the current one is, without going anywhere; the entries behind and ahead
  stay. If the nearest of them is `place` too, it counts as not there while it is. An empty
  history gets `place` as its only entry.
  """
  @spec replace(t(), place()) :: t()
  def replace(%__MODULE__{future: [_ | rest]} = history, place),
    do: %{history | future: [place | rest]}

  def replace(%__MODULE__{future: []} = history, place),
    do: %{history | future: [place]}

  @doc "Removes every entry equal (`===`) to `place`, keeping the order of the rest."
  @spec remove(t(), place()) :: t()
  def remove(%__MODULE__{} = history, place), do: reject(history, &(&1 === place))

  @doc "Removes every entry for which `fun` returns truthy, evaluating `fun` once per entry."
  @spec reject(t(), (place() -> as_boolean(term()))) :: t()
  def reject(%__MODULE__{future: []} = history, fun) when is_function(fun, 1), do: history

  def reject(%__MODULE__{back: back, future: [cur | ahead]} = history, fun)
      when is_function(fun, 1) do
    kept_back = Enum.reject(back, fun)
    kept_ahead = Enum.reject(ahead, fun)

    {new_back, new_future} =
      if fun.(cur), do: leave(kept_back, kept_ahead), else: {kept_back, [cur | kept_ahead]}

    # Merged on either side of the current place, which may be another by now, and not with
    # it: an equal entry beside it is an earlier visit, there again once it is replaced.
    {current, new_ahead} = Enum.split(new_future, 1)
    %{history | back: Enum.dedup(new_back), future: current ++ Enum.dedup(new_ahead)}
  end

  @doc "Returns `true` if there is at least one entry behind the current place."
  @spec back?(t()) :: boolean()
  def back?(%__MODULE__{} = history), do: entries(history, :back) != []

  @doc "Returns `true` if there is at least one entry ahead of the current place."
  @spec forward?(t()) :: boolean()
  def forward?(%__MODULE__{} = history), do: entries(history, :forward) != []

  @doc "Returns `true` if all entries were removed and there is no current place."
  @spec empty?(t()) :: boolean()
  def empty?(%__MODULE__{future: []}), do: true
  def empty?(%__MODULE__{}), do: false

  @doc "Returns the current place, or `nil` when empty."
  @spec current(t()) :: place() | nil
  def current(%__MODULE__{future: [place | _]}), do: place
  def current(%__MODULE__{future: []}), do: nil

  @doc "Returns the entries in `:back` or `:forward`, nearest to the current place first."
  @spec entries(t(), direction()) :: [place()]
  def entries(%__MODULE__{} = history, :back), do: settle(history).back
  def entries(%__MODULE__{} = history, :forward), do: Enum.drop(settle(history).future, 1)

  @doc "Returns the total number of entries, including the current place."
  @spec size(t()) :: non_neg_integer()
  def size(%__MODULE__{} = history) do
    %{back: back, future: future} = settle(history)
    length(back) + length(future)
  end

  # Where to go when the current place is gone.
  defp leave([prev | rest], ahead), do: {rest, [prev | ahead]}
  defp leave([], ahead), do: {[], ahead}

  # Without the entries beside the current place that equal it.
  defp settle(%{back: [place | back], future: [place | _]} = history),
    do: settle(%{history | back: back})

  defp settle(%{future: [place, place | ahead]} = history),
    do: settle(%{history | future: [place | ahead]})

  defp settle(history), do: history
end
