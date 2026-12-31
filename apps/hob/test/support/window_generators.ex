defmodule Hob.TestSupport.WindowGenerators do
  @moduledoc "StreamData generators for shapes several tests use."

  import StreamData

  @doc "A valid window name."
  @spec window_name() :: StreamData.t(Hob.Socket.window_name())
  def window_name do
    atom = filter(atom(:alphanumeric), &(&1 not in [nil, :self]))
    string = string(:alphanumeric, min_length: 1, max_length: 16)
    part = one_of([atom, string, integer()])
    one_of([atom, string, {atom, part}, map_of(atom, part, max_length: 3), list_of(part)])
  end

  @doc "A string that can't turn up in a log by chance."
  @spec secret() :: StreamData.t(String.t())
  def secret do
    map(string(:alphanumeric, min_length: 12, max_length: 24), &("SECRET-" <> &1))
  end

  @doc "Any term with `secret` somewhere in it, improper lists and exceptions included."
  @spec holding(term()) :: StreamData.t(term())
  def holding(secret) do
    tree(constant(secret), fn inner ->
      one_of([
        tuple({atom(:alphanumeric), inner}),
        tuple({inner, atom(:alphanumeric)}),
        map(inner, &[&1]),
        map(inner, &[:head | &1]),
        map(inner, &%{key: &1}),
        map(inner, &{%KeyError{key: :missing, term: &1}, [{Mod, :fun, [&1], [line: 1]}]}),
        map(inner, &{:function_clause, [{Mod, :fun, [&1, 2], []}, {Mod, :run, 1, []}]}),
        map(inner, &{:badarg, [{Mod, :fun, 1, [error_info: &1]}]}),
        map(inner, &{:noproc, {GenServer, :call, [self(), &1, 5_000]}}),
        map(inner, &{:noproc, {GenServer, :call, [:pid | &1]}}),
        map(inner, &{{:nocatch, &1}, [{Mod, :fun, 1, []}]}),
        map(inner, &{%RuntimeError{message: &1}, {GenServer, :call, [&1]}}),
        map(inner, &{{%RuntimeError{message: &1}, []}, {GenServer, :call, [&1]}}),
        map(inner, &{:odd, [{Mod, :fun, 1, [file: &1, line: &1]}]}),
        map(inner, &{:odd, [{Mod, :fun, 1, &1}]}),
        map(inner, &{:odd, [{Mod, :fun, 1, []} | &1]})
      ])
    end)
  end

  @doc "Times that never go back."
  @spec timestamps() :: StreamData.t([integer()])
  def timestamps do
    map(list_of(integer(0..200), max_length: 40), &Enum.scan(&1, 0, fn a, b -> a + b end))
  end

  @doc """
  Steps of a session with the windows `names`: what the user, the app and the system do,
  each to one window, while the windows run by themselves.
  """
  @spec window_steps([atom()]) :: StreamData.t([tuple()])
  def window_steps(names) do
    name = member_of(names)
    char = string(?a..?z, length: 1)

    [
      {8, tuple({constant(:type), name, char})},
      {4, tuple({constant(:type_during_drain), name, char})},
      {4, tuple({constant(:click), name, member_of([:nothing, :raise, :break, :async])})},
      {4, tuple({constant(:click), name, constant(:slow)})},
      {5, tuple({constant(:let_go), name})},
      {3, tuple({constant(:tick), name})},
      {2, tuple({constant(:click), name, tuple({constant(:dirty), boolean()})})},
      {1, tuple({constant(:close_button), name})},
      {1, tuple({constant(:click), name, tuple({constant(:close), one_of([:self, name])})})},
      {1, tuple({constant(:click), name, tuple({constant(:open), name})})},
      {1, tuple({constant(:close), name, boolean()})},
      {2, tuple({constant(:open), name})},
      {1, tuple({constant(:kill), name})},
      {1, tuple({constant(:focus), name})},
      {2, tuple({constant(:user_focus), name})},
      {1, tuple({constant(:user_leaves), name})},
      {1, tuple({constant(:refuse_update), name})}
    ]
    |> frequency()
    |> list_of(min_length: 1, max_length: 40)
  end
end
