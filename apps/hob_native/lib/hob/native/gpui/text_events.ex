defmodule Hob.Native.GPUI.TextEvents do
  @moduledoc """
  Makes the structs of `Hob.Text` of what a `<text_surface>` reports.

  Each comes with the revision of the buffer it is about, which is what tells a window that has
  changed the text meanwhile that a place is out of date.
  """

  alias Hob.Text.CaretGeometry
  alias Hob.Text.Edit
  alias Hob.Text.Position
  alias Hob.Text.Range
  alias Hob.Text.RangeGeometry
  alias Hob.Text.Selection
  alias Hob.Text.Transaction
  alias Hob.Text.Viewport

  @kinds [:transaction, :selection, :viewport, :caret, :geometry, :hit]

  @doc "The kinds of event `info/2` knows."
  @spec kinds() :: [Hob.Event.Tag.kind()]
  def kinds, do: @kinds

  @doc "The `info` of a native event of this kind."
  @spec info(Hob.Event.Tag.kind(), map()) :: map()
  def info(kind, %{value: value, revision: revision}),
    do: kind |> fact(value) |> Map.put(:revision, revision)

  defp fact(:transaction, value), do: %{transaction: transaction(value)}
  defp fact(:selection, value), do: %{selections: Enum.map(value, &selection/1)}
  defp fact(:viewport, value), do: %{viewport: Viewport.from_event(value)}
  defp fact(:caret, value), do: %{caret: CaretGeometry.from_event(value)}
  defp fact(:geometry, value), do: %{ranges: Enum.map(value, &RangeGeometry.from_event/1)}
  defp fact(:hit, value), do: %{position: position(value)}

  defp transaction(value) do
    edits = Enum.map(value.edits, &edit/1)
    selections = Enum.map(value.selections, &selection/1)
    struct!(Transaction, %{value | edits: edits, selections: selections})
  end

  defp edit(%{range: %{start: first, end: last}, text: text}),
    do: Edit.new(Range.new(position(first), position(last)), text)

  defp selection(%{anchor: anchor, head: head} = value),
    do: struct!(Selection, %{value | anchor: position(anchor), head: position(head)})

  defp position(%{line: line, utf16_offset: offset}), do: Position.new(line, offset)
end
