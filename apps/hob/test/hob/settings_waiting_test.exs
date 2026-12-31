defmodule Hob.SettingsWaitingTest do
  # How long callers of Hob.Settings wait for the database, with a clock of the test's own: it has
  # the timers of Hob.Settings and decides when each round is answered, and how. So nothing here
  # depends on how fast the machine is.
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias Hob.Settings
  alias Hob.TestSupport.OwnSettings

  defmodule Scripted do
    # The repo. The test's process has this name, and answers.
    def query(sql, params, _opts) do
      send(__MODULE__, {:query, self(), sql, params})

      receive do
        {:answer, answer} -> answer
      end
    end
  end

  @known 200
  @unknown 5_000
  @locked {:error, %RuntimeError{message: "database is locked"}}

  setup do
    OwnSettings.stop_hobs()
    Application.put_env(:hob, :repo, Scripted)
    on_exit(fn -> Application.delete_env(:hob, :repo) end)
    Process.register(self(), Scripted)
    :ok
  end

  defp operation do
    name = member_of(["a", "b", "c"])

    frequency([
      {3, {:put, name}},
      {2, {:delete, name}},
      {4, {:get, name}},
      {1, constant(:all)},
      {1, constant(:loaded?)},
      {1, constant(:flush)}
    ])
  end

  # What becomes of a round, and after how many milliseconds.
  defp outcome do
    one_of([
      {member_of([:ok, :error]), member_of([0, 120, 350, 3_000, 7_000])},
      constant(:never)
    ])
  end

  @tag :capture_log
  property "nobody waits longer than the rule says, no answer is wrong and nothing is lost" do
    check all(
            steps <-
              list_of({operation(), member_of([0, 0, 70, 260, 1_100, 6_000])}, max_length: 25),
            outcomes <- list_of(outcome(), max_length: 12),
            max_runs: 500
          ) do
      sim = start(outcomes)

      sim =
        for {{operation, pause}, n} <- Enum.with_index(steps), reduce: sim do
          sim -> sim |> ask(operation, n) |> pass(pause)
        end

      # The database works again. The next try saves all, though nobody asks.
      sim = %{sim | outcomes: []} |> end_stuck_round() |> pass(1_001)
      assert sim.db == sim.expected
      assert sim.callers == %{}

      # And it is asked again: what another copy stores is seen at once.
      sim = put_in(sim.db["a"], :elsewhere)
      sim = %{sim | expected: sim.db} |> ask({:get, "a"}, :last)
      assert sim.callers == %{}
      stop()
    end
  end

  # ── The simulation ────────────────────────────────────────────────────────

  defp start(outcomes) do
    stop()
    test = self()

    send_after = fn _settings, message, milliseconds ->
      send(test, {:timer, message, milliseconds})
      make_ref()
    end

    start_supervised!(
      Supervisor.child_spec({Settings, [send_after: send_after]}, restart: :temporary)
    )

    db = %{"a" => :stored_before}

    %{
      now: 0,
      # What happens when, `{time, order, event}`.
      events: [],
      outcomes: outcomes,
      # The round that is running, `%{monitor, pid, query, since, outcome}`.
      round: nil,
      db: db,
      # What the database should have in the end, and which keys memory knows before it is read.
      expected: db,
      changed: MapSet.new(),
      read?: false,
      read_at: nil,
      # Whether a round has taken 5 seconds, or failed after 200 ms, and none has succeeded since.
      given_up?: false,
      # Whether the last round has failed and no other has begun.
      failed?: false,
      # How long callers have waited since the last round that succeeded, or failed quickly.
      in_vain: 0,
      callers: %{}
    }
  end

  # Killed, since after a failure there may be a round nobody answers.
  defp stop do
    if pid = Process.whereis(Settings) do
      ref = Process.monitor(pid)
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^ref, :process, ^pid, _reason}, 5_000
    end

    forget_messages()
  end

  defp forget_messages do
    receive do
      {:query, _pid, _sql, _params} -> forget_messages()
      {:timer, _message, _milliseconds} -> forget_messages()
    after
      0 -> :ok
    end
  end

  defp ask(sim, operation, n) do
    request = request(operation, n)
    id = :gen_server.send_request(Settings, request)
    asked = sim |> expect(request) |> put_in([:callers, id], {request, sim.now}) |> settle()

    # Memory is only for a database that was given up. After a quick error it is asked again.
    unless sim.given_up?, do: assert(asked.round, "#{inspect(request)} didn't ask the database")
    pass(asked, 0)
  end

  defp request({:put, name}, n), do: {:change, name, {:put, :erlang.term_to_binary(n), n}}
  defp request({:delete, name}, _n), do: {:change, name, :delete}
  defp request(question, _n), do: question

  defp expect(sim, {:change, name, change}) do
    expected =
      case change do
        {:put, _blob, value} -> Map.put(sim.expected, name, value)
        :delete -> Map.delete(sim.expected, name)
      end

    %{sim | expected: expected, changed: MapSet.put(sim.changed, name)}
  end

  defp expect(sim, _question), do: sim

  # Time passes, and all that is due in it happens.
  defp pass(sim, milliseconds), do: pass_until(sim, sim.now + milliseconds)

  defp pass_until(sim, until) do
    case Enum.min(sim.events, fn -> nil end) do
      {at, _order, event} = next when at <= until ->
        %{sim | events: List.delete(sim.events, next)}
        |> clock(at)
        |> happen(event)
        |> settle()
        |> pass_until(until)

      _later ->
        clock(sim, until)
    end
  end

  defp clock(%{now: now} = sim, now), do: sim

  # All that was due by now has happened, so nobody waits who shouldn't.
  defp clock(sim, now) do
    check_waiting(sim)
    waiting? = Enum.any?(sim.callers, fn {_id, {request, _asked}} -> request != :flush end)
    in_vain = if waiting?, do: sim.in_vain + now - sim.now, else: sim.in_vain
    # With the end of the first reading a caller can wait for one more round.
    assert in_vain <= if(sim.read?, do: @known, else: @unknown)
    %{sim | now: now, in_vain: in_vain}
  end

  defp later(sim, milliseconds, event) do
    order = System.unique_integer([:monotonic])
    update_in(sim.events, &[{sim.now + milliseconds, order, event} | &1])
  end

  defp happen(sim, {:timer, message}) do
    send(Settings, message)
    sim
  end

  defp happen(%{round: %{monitor: monitor} = round} = sim, {:answer, monitor}) do
    ref = Process.monitor(round.pid)
    sim = serve(sim, round.query, ref)
    wait_for_end(monitor)
    age = sim.now - round.since
    sim = %{sim | round: nil, failed?: round.outcome != :ok}

    cond do
      round.outcome == :ok ->
        %{sim | read?: true, read_at: sim.read_at || sim.now, given_up?: false, in_vain: 0}

      sim.given_up? or age >= @known ->
        %{sim | given_up?: true}

      true ->
        %{sim | in_vain: 0}
    end
  end

  # Answers a round's queries until it ends.
  defp serve(sim, {sql, params}, ref) do
    pid = sim.round.pid

    {answer, sim} =
      if sim.round.outcome == :ok, do: run(sim, sql, params), else: {@locked, sim}

    send(pid, {:answer, answer})

    receive do
      {:query, ^pid, sql, params} -> serve(sim, {sql, params}, ref)
      {:DOWN, ^ref, :process, ^pid, _reason} -> sim
    after
      10_000 -> flunk("the round neither asks nor ends")
    end
  end

  defp run(sim, "CREATE TABLE" <> _, []), do: {{:ok, %{rows: nil}}, sim}

  defp run(sim, "INSERT INTO" <> _, [name, {:blob, blob}, _now]),
    do: {{:ok, %{rows: nil}}, put_in(sim.db[name], :erlang.binary_to_term(blob))}

  defp run(sim, "DELETE" <> _, [name]),
    do: {{:ok, %{rows: nil}}, %{sim | db: Map.delete(sim.db, name)}}

  defp run(sim, "SELECT" <> _, []) do
    rows = for {name, value} <- sim.db, do: [name, :erlang.term_to_binary(value)]
    {{:ok, %{rows: rows}}, sim}
  end

  # Hob.Settings hears of the end by itself, maybe after the test.
  defp wait_for_end(monitor) do
    if match?(%{round: {^monitor, _, _}}, :sys.get_state(Settings)) do
      Process.sleep(1)
      wait_for_end(monitor)
    end
  end

  # Takes in all Hob.Settings has done by now, and checks it.
  defp settle(sim) do
    state = :sys.get_state(Settings)

    sim
    |> take_round(state.round)
    |> take_timers()
    |> note_age()
    |> take_answers()
  end

  defp take_round(%{round: %{monitor: monitor}} = sim, {monitor, _, _}), do: sim
  defp take_round(%{round: nil} = sim, nil), do: sim

  defp take_round(%{round: nil} = sim, {monitor, _, _}) do
    assert_receive {:query, pid, sql, params}, 10_000
    {outcome, outcomes} = List.pop_at(sim.outcomes, 0, {:ok, 0})
    round = %{monitor: monitor, pid: pid, query: {sql, params}, since: sim.now, outcome: :never}
    sim = %{sim | outcomes: outcomes, round: round, failed?: false}

    case outcome do
      :never ->
        sim

      {what, after_ms} ->
        sim |> put_in([:round, :outcome], what) |> later(after_ms, {:answer, monitor})
    end
  end

  defp take_timers(sim) do
    receive do
      {:timer, message, milliseconds} ->
        sim |> later(milliseconds, {:timer, message}) |> take_timers()
    after
      0 -> sim
    end
  end

  defp note_age(%{round: %{since: since}, now: now} = sim) when now - since >= @unknown,
    do: %{sim | given_up?: true}

  defp note_age(sim), do: sim

  defp take_answers(sim) do
    for {id, {request, _asked}} <- sim.callers, reduce: sim do
      sim ->
        case :gen_server.wait_response(id, 0) do
          {:reply, answer} ->
            check_answer(request, answer, sim)
            %{sim | callers: Map.delete(sim.callers, id)}

          :timeout ->
            sim
        end
    end
  end

  defp check_answer({:change, _name, _change}, answer, _sim), do: assert(answer == :ok)

  defp check_answer(:loaded?, answer, sim) do
    assert answer == sim.read?
    unless answer, do: check_not_loaded(sim)
  end

  defp check_answer(:flush, :ok, sim), do: assert(sim.db == sim.expected)

  defp check_answer(:flush, answer, sim) do
    assert {:error, _reason} = answer
    assert sim.failed?
  end

  defp check_answer(:all, answer, %{read?: true} = sim), do: assert(answer == sim.expected)

  defp check_answer(:all, answer, sim) do
    assert {:not_loaded, _error} = answer
    check_not_loaded(sim)
  end

  # Nothing is said to be missing before it is known.
  defp check_answer({:get, name}, answer, sim) do
    if known?({:get, name}, sim) do
      assert answer == Map.fetch(sim.expected, name)
    else
      assert {:not_loaded, _error} = answer
      check_not_loaded(sim)
    end
  end

  # And not before it had to be.
  defp check_not_loaded(sim), do: assert(sim.given_up? or sim.failed?)

  defp check_waiting(sim) do
    for {_id, {request, asked}} <- sim.callers, request != :flush do
      refute sim.given_up?, "#{inspect(request)} waits though the database was given up"

      if known?(request, sim) do
        assert sim.now - sim.round.since < @known
        # The rest of one round and the next.
        assert sim.now - max(asked, sim.read_at || 0) < 2 * @known
      end
    end
  end

  defp known?({:change, _name, _change}, _sim), do: true
  defp known?({:get, name}, sim), do: sim.read? or name in sim.changed
  defp known?(_question, sim), do: sim.read?

  defp end_stuck_round(%{round: %{outcome: :never, monitor: monitor}} = sim) do
    sim |> put_in([:round, :outcome], :error) |> later(0, {:answer, monitor}) |> pass(0)
  end

  defp end_stuck_round(%{round: %{}} = sim), do: pass(sim, 7_000)
  defp end_stuck_round(sim), do: sim
end
