defmodule Hob.Surface.LogLinesTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Surface.LogLines
  alias Hob.TestSupport.SurfaceGenerators, as: Gen

  test "lines come out whole, also Windows' own, and the last when the program has ended" do
    {[], log} = LogLines.push(LogLines.new(), "Trace", 0)
    assert {["Traceback", "", "next"], log} = LogLines.push(log, "back\r\n\nnext\nla\xFFst", 0)
    assert {["la\uFFFDst"], log} = LogLines.flush(log)
    assert {[], _log} = LogLines.flush(log)
  end

  test "a line longer than 4 KB comes in pieces, before it has ended too" do
    long = String.duplicate("a", 5_000) <> String.duplicate("b", 5_000)
    {pieces, log} = LogLines.push(LogLines.new(), long, 0)
    assert Enum.map(pieces, &byte_size/1) == [4_096, 4_096]
    {[last], _log} = LogLines.push(log, "\n", 0)
    assert Enum.join(pieces) <> last == long
    assert {[_, _, ^last], _log} = LogLines.push(LogLines.new(), long <> "\n", 0)
  end

  test "a program that never stops writing is left out, and the log says how much" do
    chunk = String.duplicate("y\n", 32 * 1024)

    {lines, log} =
      Enum.reduce(1..100, {0, LogLines.new()}, fn _, {count, log} ->
        {lines, log} = LogLines.push(log, chunk, 0)
        {count + length(lines), log}
      end)

    assert lines == 256
    assert {["(6553088 bytes left out here)", "end"], _log} = LogLines.push(log, "end\n", 5_000)
  end

  property "what is written out has no control characters but tabs, and other text stays as it is" do
    check all(text <- string(:utf8), control <- integer(0..159)) do
      escaped = LogLines.escape(text <> <<control::utf8>>)
      assert Enum.all?(String.to_charlist(escaped), &(&1 == ?\t or &1 in 32..126 or &1 > 159))

      if control in 32..126 and not String.match?(text, ~r/[[:cntrl:]\x{80}-\x{9F}]/u),
        do: assert(escaped == text <> <<control>>)
    end
  end

  property "no line is lost or cut in the wrong place, however the bytes arrive" do
    check all(
            lines <- list_of(string(:alphanumeric, max_length: 30), max_length: 20),
            lines =
              Enum.map(lines, &(&1 |> String.replace("\n", "") |> String.trim_trailing("\r"))),
            pieces <- Gen.pieces(Enum.map_join(lines, &(&1 <> "\n")))
          ) do
      {received, _log} =
        Enum.flat_map_reduce(pieces, LogLines.new(), &LogLines.push(&2, &1, 0))

      assert received == lines
    end
  end

  property "no more lines come out than were allowed at once and since" do
    check all(
            writes <- list_of({integer(1..400), integer(0..3_000)}, max_length: 30),
            width <- member_of([1, 1_500])
          ) do
      line = String.duplicate("x", width) <> "\n"

      {counts, {_log, now}} =
        Enum.map_reduce(writes, {LogLines.new(), 0}, fn {count, later}, {log, now} ->
          {lines, log} = LogLines.push(log, String.duplicate(line, count), now + later)
          {length(lines), {log, now + later}}
        end)

      # The line that says what is missing comes on top.
      assert Enum.sum(counts) <= 256 + 64 * now / 1_000 + 1 + length(writes)
    end
  end
end
