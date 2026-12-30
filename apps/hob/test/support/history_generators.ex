defmodule Hob.TestSupport.HistoryGenerators do
  @moduledoc """
  Shared `stream_data` generators for `Hob.History` property tests.

  Places deliberately mix atoms, integers, floats (so `1` vs `1.0` strict equality is
  exercised), `nil`, strings, and tagged tuples.
  """

  import StreamData

  @doc "Generates a place term from a small alphabet so repeats and removals happen often."
  @spec place() :: StreamData.t(term())
  def place do
    one_of([
      member_of([nil, :home, :docs, :downloads, :trash, 0, 1, 1.0, 2]),
      string(:alphanumeric, min_length: 1, max_length: 6),
      tuple({constant(:dir), member_of(["a", "b", "c", "d"])})
    ])
  end

  @doc "Generates a valid history limit covering edge values like 1 and 2."
  @spec limit() :: StreamData.t(pos_integer())
  def limit do
    one_of([constant(1), integer(2..15)])
  end

  @doc "Generates a single history command for model-based testing."
  @spec command() :: StreamData.t(tuple() | atom())
  def command do
    frequency([
      {5, tuple({constant(:go), place()})},
      {3, constant(:back)},
      {3, constant(:forward)},
      {2, tuple({constant(:jump), integer(-10..10)})},
      {2, tuple({constant(:replace), place()})},
      {2, tuple({constant(:remove), place()})},
      {1, tuple({constant(:reject_kind), member_of([:atoms, :numbers, :strings, :tuples])})}
    ])
  end

  @doc "Generates a list of random history commands."
  @spec commands() :: StreamData.t([tuple() | atom()])
  def commands do
    list_of(command(), min_length: 0, max_length: 60)
  end

  @doc "Returns the predicate function corresponding to a generated `:reject_kind` tag."
  @spec predicate(:atoms | :numbers | :strings | :tuples) :: (term() -> boolean())
  def predicate(:atoms), do: &is_atom/1
  def predicate(:numbers), do: &is_number/1
  def predicate(:strings), do: &is_binary/1
  def predicate(:tuples), do: &is_tuple/1
end
