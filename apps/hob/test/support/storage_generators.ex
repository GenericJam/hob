defmodule Hob.TestSupport.StorageGenerators do
  @moduledoc false

  use ExUnitProperties

  @doc "Names of apps, windows and settings that are also fine as a folder's name."
  @spec name() :: StreamData.t(String.t())
  def name, do: string([?a..?z, ?0..?9, ?_, ?-, ?.], min_length: 3, max_length: 12)

  @doc "Terms `Hob.Settings` stores: anything without a pid, port, reference or function."
  @spec stored_term() :: StreamData.t(term())
  def stored_term do
    atom = one_of([atom(:alphanumeric), atom(:alias), member_of([nil, true, false, :"ä b"])])
    big = map(integer(), &(&1 * 0xFFFF_FFFF_FFFF_FFFF_FFFF))
    leaf = one_of([atom, integer(), big, float(), binary(), bitstring(), string(:printable)])

    tree(leaf, fn inner ->
      one_of([
        list_of(inner, max_length: 4),
        map({inner, inner}, fn {head, tail} -> [head | tail] end),
        map_of(inner, inner, max_length: 4),
        {inner, inner, inner},
        map(inner, &{&1}),
        map({integer(0..86_399), inner}, fn {second, term} ->
          %{
            at: Time.from_seconds_after_midnight(second),
            days: Date.range(~D[2026-01-01], ~D[2026-02-01]),
            term: term
          }
        end)
      ])
    end)
  end

  @doc "One to four displays that don't overlap, as window systems lay them out, in any order."
  @spec displays() :: StreamData.t([Hob.WindowPlacement.display()])
  def displays do
    gen all(
          rows <- list_of(display(), min_length: 1, max_length: 4),
          left <- quarters(-4_000..4_000),
          primary <- integer(0..3),
          displays <- rows |> beside(left) |> constant() |> bind(&shuffle/1)
        ) do
      for display <- displays, do: Map.put(display, :primary, display.id == "display-#{primary}")
    end
  end

  @doc "A window anywhere, on one of `displays`, on one that is gone, or on none known."
  @spec placement([Hob.WindowPlacement.display()]) :: StreamData.t(Hob.WindowPlacement.t())
  def placement(displays) do
    gone = map(display(), &Map.merge(&1, %{id: "gone", x: 9_000}))

    gen all(
          x <- quarters(-10_000..10_000),
          y <- quarters(-10_000..10_000),
          width <- quarters(1..6_000),
          height <- quarters(1..4_000),
          display <- one_of([constant(nil), gone, moved(displays)]),
          maximized <- boolean()
        ) do
      %Hob.WindowPlacement{
        x: x,
        y: y,
        width: width,
        height: height,
        display: display,
        maximized: maximized
      }
    end
  end

  # The native side reports floats. Quarters add up exactly.
  defp quarters(first..last//_), do: map(integer((first * 4)..(last * 4)), &(&1 / 4))

  defp display do
    gen all(
          y <- quarters(-2_000..2_000),
          width <- quarters(50..3_840),
          height <- quarters(50..2_160)
        ) do
      %{y: y, width: width, height: height}
    end
  end

  defp beside(rows, left) do
    {displays, _right} =
      rows
      |> Enum.with_index()
      |> Enum.map_reduce(left, fn {row, index}, x ->
        {Map.merge(row, %{id: "display-#{index}", x: x}), x + row.width}
      end)

    displays
  end

  # One of the displays there are, as it was before someone rearranged or resized them.
  defp moved(displays) do
    gen all(now <- member_of(displays), then <- display(), x <- quarters(-4_000..4_000)) do
      Map.merge(now, Map.put(then, :x, x))
    end
  end
end
