defmodule Hob.TestSupport.HistoryGenerators do
  @moduledoc """
  Shared `stream_data` generators for `Hob.History` property tests.

  Places deliberately mix atoms, integers, floats (so `1` vs `1.0` strict equality is
  exercised), `nil`, strings, and tagged tuples.

  Most come from a handful: what is hard about a history is places that come back, equal ones
  side by side after a removal, and with places drawn from many that hardly happens.
  """

  import StreamData

  @doc "Generates a place term, most often one of a few so that repeats and removals happen."
  @spec place() :: StreamData.t(term())
  def place do
    frequency([
      {8, member_of([nil, 1, 1.0, "a", {:dir, "a"}])},
      {1, member_of([:home, :docs, 0, 2, {:dir, "b"}])},
      {1, string(:alphanumeric, min_length: 1, max_length: 6)}
    ])
  end

  @doc "Generates a valid history limit: some are 1, which leaves little to go wrong, most small."
  @spec limit() :: StreamData.t(pos_integer())
  def limit do
    frequency([{1, constant(1)}, {4, integer(2..6)}, {2, integer(7..15)}])
  end

  @doc """
  Generates a single history command for model-based testing. Some are about what the history
  holds by then, as a user's often are; `resolve/3` makes plain ones of those.
  """
  @spec command() :: StreamData.t(tuple() | atom())
  def command do
    frequency([
      {8, tuple({constant(:go), place()})},
      {3, tuple({constant(:nearest), member_of([:go, :replace])})},
      {2, constant(:back)},
      {2, constant(:forward)},
      {1, tuple({constant(:jump), integer(-10..10)})},
      {2, tuple({constant(:replace), place()})},
      {2, constant(:remove_current)},
      {1, tuple({constant(:remove), place()})},
      {1, tuple({constant(:reject_kind), member_of([:atoms, :numbers, :strings, :tuples])})}
    ])
  end

  @doc """
  The plain command `command` stands for, with `current` as the current place and `behind` as
  the entries behind it, nearest first.
  """
  @spec resolve(tuple() | atom(), term(), [term()]) :: tuple() | atom()
  def resolve(:remove_current, current, _behind), do: {:remove, current}
  def resolve({:nearest, kind}, current, behind), do: {kind, List.first(behind, current)}
  def resolve(command, _current, _behind), do: command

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
