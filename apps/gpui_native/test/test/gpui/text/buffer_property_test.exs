Code.require_file("../../../../../gpui/test/support/generators.ex", __DIR__)

defmodule GPUI.Text.BufferPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  @moduletag :native

  alias GPUI.TestSupport.Generators
  alias GPUI.Text.{Buffer, Edit, Position, Range, Selection, Transaction}

  property "undoing every edit gives back each earlier text, and redoing each later one" do
    check all text <- Generators.text(),
              edits <-
                list_of({non_negative_integer(), non_negative_integer(), Generators.text()},
                  max_length: 6
                ) do
      {:ok, buffer} = Buffer.new(text)
      {:ok, first} = Buffer.snapshot(buffer)

      # Newest first.
      states = Enum.reduce(edits, [first], &[edit(buffer, &1, hd(&2)) | &2]) |> Enum.dedup()

      undone = for earlier <- tl(states), do: assert_same(step(buffer, :undo), earlier)
      assert {:error, _nothing_to_undo} = step(buffer, :undo)

      redone = states |> Enum.reverse() |> tl()
      for later <- redone, do: assert_same(step(buffer, :redo), later)
      assert {:error, _nothing_to_redo} = step(buffer, :redo)
      assert length(undone) == length(redone)
    end
  end

  # Replaces the characters between two places in the text, checks the result and returns
  # the buffer's new state (the same one when the edit is refused).
  defp edit(buffer, {from, to, insert}, %{text: text} = before) do
    characters = String.codepoints(text)
    [from, to] = Enum.sort([rem(from, length(characters) + 1), rem(to, length(characters) + 1)])
    {start, rest} = Enum.split(characters, from)
    {removed, rest} = Enum.split(rest, to - from)
    [start, removed, rest] = Enum.map([start, removed, rest], &Enum.join/1)

    transaction = %Transaction{
      id: "edit-#{before.revision}",
      base_revision: before.revision,
      edits: [Edit.new(Range.new(position(start), position(start <> removed)), insert)],
      selections: [Selection.caret("primary", caret(start <> insert, rest), primary: true)]
    }

    if inside_line_end?(start, removed <> rest) or inside_line_end?(start <> removed, rest) do
      assert Buffer.transact(buffer, transaction) == {:error, :invalid_position}
      assert Buffer.snapshot(buffer) == {:ok, before}
      before
    else
      assert {:ok, %{duplicate: false}} = Buffer.transact(buffer, transaction)
      assert {:ok, snapshot} = Buffer.snapshot(buffer)
      assert snapshot.text == start <> insert <> rest
      assert snapshot.selections == transaction.selections
      snapshot
    end
  end

  defp step(buffer, operation) do
    {:ok, %{revision: revision}} = Buffer.snapshot(buffer)
    apply(Buffer, operation, [buffer, revision])
  end

  defp assert_same(result, expected) do
    assert {:ok, snapshot} = result

    assert {snapshot.text, snapshot.selections} == {expected.text, expected.selections}
  end

  defp caret(before, rest),
    do: if(inside_line_end?(before, rest), do: Position.new(0, 0), else: position(before))

  # Between a carriage return and its line feed there is no position.
  defp inside_line_end?(before, rest),
    do: String.ends_with?(before, "\r") and String.starts_with?(rest, "\n")

  # The position after `before`, the text up to it.
  defp position(before) do
    lines = String.split(before, "\n")
    units = lines |> List.last() |> :unicode.characters_to_binary(:utf8, :utf16) |> byte_size()
    Position.new(length(lines) - 1, div(units, 2))
  end
end
