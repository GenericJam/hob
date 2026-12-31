defmodule Hob.HistoryTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.History
  alias Hob.TestSupport.HistoryGenerators, as: Gen

  describe "new/1,2" do
    test "starts at the given place with no back or forward entries" do
      h = History.new("/home")

      assert History.current(h) == "/home"
      refute History.empty?(h)
      refute History.back?(h)
      refute History.forward?(h)
      assert History.entries(h, :back) == []
      assert History.entries(h, :forward) == []
      assert History.size(h) == 1
    end

    test "allows nil as a valid place distinct from an empty history" do
      h = History.new(nil)

      assert History.current(h) == nil
      refute History.empty?(h)
      assert History.size(h) == 1
    end

    test "rejects invalid limits, duplicate options, and unknown options" do
      assert_raise ArgumentError, fn -> History.new(:a, limit: 0) end
      assert_raise ArgumentError, fn -> History.new(:a, limit: -3) end
      assert_raise ArgumentError, fn -> History.new(:a, limit: 1.0) end
      assert_raise ArgumentError, fn -> History.new(:a, limit: nil) end
      assert_raise ArgumentError, fn -> History.new(:a, limit: "5") end
      assert_raise ArgumentError, fn -> History.new(:a, limit: 5, limit: 0) end
      assert_raise ArgumentError, fn -> History.new(:a, unknown: true) end
    end
  end

  describe "go/2, back/1, and forward/1" do
    test "tracks places and navigates back and forward" do
      h = History.new(:a) |> History.go(:b) |> History.go(:c)

      assert History.entries(h, :back) == [:b, :a]
      assert History.back?(h)
      refute History.forward?(h)

      h_back = History.back(h)
      assert History.current(h_back) == :b
      assert History.entries(h_back, :back) == [:a]
      assert History.entries(h_back, :forward) == [:c]
      assert History.forward?(h_back)

      assert History.forward(h_back) == h
    end

    test "visiting the current place again is a no-op and preserves forward entries" do
      h = History.new(:a) |> History.go(:b) |> History.go(:c) |> History.back()

      assert History.go(h, :b) == h
    end

    test "uses strict equality so 1 and 1.0 are distinct places" do
      h = History.new(1) |> History.go(1.0)

      assert History.current(h) === 1.0
      assert History.entries(h, :back) === [1]
    end

    test "going to a new place clears forward entries" do
      h = History.new(:a) |> History.go(:b) |> History.go(:c) |> History.back() |> History.go(:d)

      assert History.current(h) == :d
      assert History.entries(h, :back) == [:b, :a]
      assert History.entries(h, :forward) == []
    end

    test "stepping past either end returns the history unchanged" do
      h = History.new(:a) |> History.go(:b)

      assert History.forward(h) == h
      assert h |> History.back() |> History.back() == History.back(h)
    end

    test "limit of 1 keeps only the current place" do
      h = History.new(:a, limit: 1) |> History.go(:b) |> History.go(:c)

      assert History.current(h) == :c
      assert History.size(h) == 1
      refute History.back?(h)
    end

    test "drops the oldest entry when exceeding limit" do
      h = History.new(:a, limit: 3) |> History.go(:b) |> History.go(:c) |> History.go(:d)

      assert History.current(h) == :d
      assert History.entries(h, :back) == [:c, :b]
      assert History.size(h) == 3
    end
  end

  describe "jump/2" do
    test "jumps multiple steps in either direction and clamps at the ends" do
      h =
        History.new(:a)
        |> History.go(:b)
        |> History.go(:c)
        |> History.go(:d)
        |> History.back()

      assert History.current(History.jump(h, -2)) == :a
      assert History.current(History.jump(h, -99)) == :a
      assert History.current(History.jump(h, 1)) == :d
      assert History.current(History.jump(h, 99)) == :d
      assert History.jump(h, 0) == h
    end

    test "handles jumping on an empty history" do
      empty = History.new(:a) |> History.remove(:a)

      assert History.jump(empty, 0) == empty
      assert History.jump(empty, -5) == empty
      assert History.jump(empty, 5) == empty
    end
  end

  describe "replace/2" do
    test "replaces the current place without disturbing back or forward" do
      h =
        History.new(:a)
        |> History.go(:b)
        |> History.go(:c)
        |> History.back()
        |> History.replace(:b_renamed)

      assert History.current(h) == :b_renamed
      assert History.entries(h, :back) == [:a]
      assert History.entries(h, :forward) == [:c]
    end

    test "populates an empty history" do
      h = History.new(:a) |> History.remove(:a) |> History.replace(:recovered)

      assert History.current(h) == :recovered
      refute History.empty?(h)
    end
  end

  describe "remove/2 and reject/2" do
    test "removes non-current entries without breaking order" do
      h =
        History.new("/a")
        |> History.go("/b")
        |> History.go("/c")
        |> History.go("/d")
        |> History.go("/e")
        |> History.back()
        |> History.back()
        |> History.remove("/b")
        |> History.remove("/d")

      assert History.current(h) == "/c"
      assert History.entries(h, :back) == ["/a"]
      assert History.entries(h, :forward) == ["/e"]
    end

    test "moves to nearest surviving back entry when current is removed" do
      h =
        History.new(:a)
        |> History.go(:b)
        |> History.go(:c)
        |> History.go(:d)
        |> History.back()
        |> History.remove(:c)

      assert History.current(h) == :b
      assert History.entries(h, :back) == [:a]
      assert History.entries(h, :forward) == [:d]
    end

    test "moves to nearest surviving forward entry when current and back are removed" do
      h =
        History.new(:a)
        |> History.go(:b)
        |> History.go(:c)
        |> History.back()
        |> History.back()
        |> History.remove(:a)

      assert History.current(h) == :b
      assert History.entries(h, :back) == []
      assert History.entries(h, :forward) == [:c]
    end

    test "becomes empty when every entry is removed" do
      h = History.new(:a) |> History.go(:b) |> History.reject(fn _ -> true end)

      assert History.empty?(h)
      assert History.current(h) == nil
      assert History.size(h) == 0
    end

    test "evaluates reject predicate exactly once per entry whether current is kept or dropped" do
      for {target, expected_count} <- [{:b, 3}, {:a, 3}, {:missing, 3}] do
        counter = :counters.new(1, [])
        h = History.new(:a) |> History.go(:b) |> History.go(:c) |> History.back()

        _ =
          History.reject(h, fn entry ->
            :counters.add(counter, 1, 1)
            entry == target
          end)

        assert :counters.get(counter, 1) == expected_count
      end

      empty_counter = :counters.new(1, [])
      empty = History.new(:a) |> History.remove(:a)

      _ =
        History.reject(empty, fn _entry ->
          :counters.add(empty_counter, 1, 1)
          true
        end)

      assert :counters.get(empty_counter, 1) == 0
    end

    test "reject treats non-boolean truthy return values as matches" do
      h =
        History.new(:a)
        |> History.go(:b)
        |> History.go(:c)
        |> History.reject(fn entry -> if entry == :b, do: :drop, else: nil end)

      assert History.current(h) == :c
      assert History.entries(h, :back) == [:a]
    end

    test "removing the place between two visits to another leaves no step that goes nowhere" do
      visited = History.new(:a) |> History.go(:b) |> History.go(:a) |> History.go(:c)

      after_remove = History.remove(visited, :b)
      assert History.entries(after_remove, :back) == [:a]

      on_second_a = visited |> History.back() |> History.remove(:b)
      assert History.current(on_second_a) == :a
      refute History.back?(on_second_a)
      assert History.entries(on_second_a, :forward) == [:c]

      on_removed = visited |> History.jump(-2) |> History.remove(:b)
      assert History.current(on_removed) == :a
      refute History.back?(on_removed)
      assert History.entries(on_removed, :forward) == [:c]
    end

    test "removing the place between two equal ones leaves one of them, away from here too" do
      visited = Enum.reduce([:b, :c, :b, :d], History.new(:a), &History.go(&2, &1))

      from_the_start = visited |> History.jump(-4) |> History.remove(:c)
      assert History.entries(from_the_start, :forward) == [:b, :d]

      from_the_end = History.remove(visited, :c)
      assert History.entries(from_the_end, :back) == [:b, :a]
    end

    test "a redirect to the place before leaves no step that goes nowhere" do
      visited = History.new(:a) |> History.go(:b) |> History.go(:c) |> History.back()

      redirected = History.replace(visited, :a)
      assert History.current(redirected) == :a
      refute History.back?(redirected)
      assert History.back(redirected) == redirected
      assert History.entries(redirected, :back) == []
      assert History.entries(redirected, :forward) == [:c]
      assert History.size(redirected) == 2
      assert redirected |> History.forward() |> History.entries(:back) == [:a]
      assert redirected |> History.go(:d) |> History.entries(:back) == [:a]

      ahead = History.replace(visited, :c)
      refute History.forward?(ahead)
      assert History.jump(ahead, 5) == ahead
      assert History.entries(ahead, :back) == [:a]
    end

    test "a search passes an earlier one as it is typed, and that one is still there" do
      typed =
        History.new("ca")
        |> History.go("cab")
        |> History.replace("ca")
        |> History.reject(&(&1 == "deleted meanwhile"))
        |> History.go("ca")
        |> History.back()
        |> History.replace("car")

      assert History.current(typed) == "car"
      assert History.entries(typed, :back) == ["ca"]
    end

    test "removing the current place keeps an earlier visit to the one it lands on" do
      # From a sequence the model property found. Lands on the second visit to :b, which
      # hides the first until it is replaced.
      visited = Enum.reduce([:a, :b, :a], History.new(:b), &History.go(&2, &1))

      landed = History.remove(visited, :a)
      assert History.current(landed) == :b
      refute History.back?(landed)
      assert landed |> History.replace(:c) |> History.entries(:back) == [:b]

      ahead = Enum.reduce([:b, :a, :b], History.new(:a), &History.go(&2, &1))
      landed = ahead |> History.jump(-3) |> History.remove(:a)
      assert History.current(landed) == :b
      refute History.forward?(landed)
      assert landed |> History.replace(:c) |> History.entries(:forward) == [:b]
    end

    test "remove uses strict equality so removing 1 keeps 1.0" do
      h = History.new(1) |> History.go(1.0) |> History.remove(1)

      assert History.current(h) === 1.0
      assert History.entries(h, :back) === []
    end

    test "going to a new place from an empty history starts fresh" do
      h = History.new(:a) |> History.remove(:a) |> History.go(:b)

      assert History.current(h) == :b
      refute History.empty?(h)
      assert History.size(h) == 1
    end
  end

  describe "properties" do
    property "going back and then forward returns to the same place when back is possible" do
      check all(
              start <- Gen.place(),
              limit <- Gen.limit(),
              cmds <- Gen.commands()
            ) do
        h = run_history(History.new(start, limit: limit), cmds)

        if History.back?(h) do
          assert h |> History.back() |> History.forward() |> observe_history() ===
                   observe_history(h)
        else
          assert History.back(h) === h
        end
      end
    end

    property "going forward and then back returns to the same place when forward is possible" do
      check all(
              start <- Gen.place(),
              limit <- Gen.limit(),
              cmds <- Gen.commands()
            ) do
        h = run_history(History.new(start, limit: limit), cmds)

        if History.forward?(h) do
          assert h |> History.forward() |> History.back() |> observe_history() ===
                   observe_history(h)
        else
          assert History.forward(h) === h
        end
      end
    end

    property "visiting a new place clears the way forward and visiting current preserves it" do
      check all(
              start <- Gen.place(),
              limit <- Gen.limit(),
              cmds <- Gen.commands(),
              dest <- Gen.place()
            ) do
        h = run_history(History.new(start, limit: limit), cmds)
        next = History.go(h, dest)

        if not History.empty?(h) and dest === History.current(h) do
          assert next === h
        else
          refute History.forward?(next)
          assert History.entries(next, :forward) === []
        end
      end
    end

    property "the configured limit always holds" do
      check all(
              start <- Gen.place(),
              limit <- Gen.limit(),
              cmds <- Gen.commands()
            ) do
        Enum.reduce(cmds, History.new(start, limit: limit), fn cmd, acc ->
          next = apply_cmd(acc, cmd)
          assert History.size(next) <= limit
          next
        end)
      end
    end

    property "the current place is always the one last chosen" do
      check all(
              start <- Gen.place(),
              limit <- Gen.limit(),
              cmds <- Gen.commands(),
              chosen <- Gen.place(),
              steps <- integer(-10..10)
            ) do
        h = run_history(History.new(start, limit: limit), cmds)

        assert History.current(History.go(h, chosen)) === chosen
        assert History.current(History.replace(h, chosen)) === chosen

        # The place chosen in a drop-down, or the last one there when it is shorter than that.
        entries = History.entries(h, if(steps < 0, do: :back, else: :forward))
        expected = entries |> Enum.take(abs(steps)) |> List.last(History.current(h))
        assert History.current(History.jump(h, steps)) === expected
      end
    end

    property "jumping n equals stepping n times" do
      check all(
              start <- Gen.place(),
              limit <- Gen.limit(),
              cmds <- Gen.commands(),
              steps <- integer(-25..25)
            ) do
        h = run_history(History.new(start, limit: limit), cmds)
        stepped = step_times(h, steps)

        assert History.jump(h, steps) === stepped
      end
    end

    property "matches a simple list-and-index model for random command sequences" do
      check all(
              start <- Gen.place(),
              limit <- Gen.limit(),
              cmds <- Gen.commands()
            ) do
        initial_history = History.new(start, limit: limit)
        initial_model = model_new(start, limit)

        Enum.reduce(cmds, {initial_history, initial_model}, fn cmd, {h, m} ->
          next_h = apply_cmd(h, cmd)
          seen = observe_model(shown(m))
          next_m = model_apply(m, Gen.resolve(cmd, seen.current, seen.back))

          assert observe_history(next_h) === observe_model(shown(next_m))

          # What an equal current place hides shows once that is replaced.
          assert next_h |> History.replace(:elsewhere) |> observe_history() ===
                   next_m |> model_apply({:replace, :elsewhere}) |> shown() |> observe_model()

          {next_h, next_m}
        end)
      end
    end
  end

  defp run_history(history, cmds) do
    Enum.reduce(cmds, history, &apply_cmd(&2, &1))
  end

  defp apply_cmd(h, cmd) do
    case Gen.resolve(cmd, History.current(h), History.entries(h, :back)) do
      {:go, p} -> History.go(h, p)
      :back -> History.back(h)
      :forward -> History.forward(h)
      {:jump, n} -> History.jump(h, n)
      {:replace, p} -> History.replace(h, p)
      {:remove, p} -> History.remove(h, p)
      {:reject_kind, kind} -> History.reject(h, Gen.predicate(kind))
    end
  end

  defp step_times(h, 0), do: h
  defp step_times(h, n) when n < 0, do: Enum.reduce(1..-n, h, fn _, acc -> History.back(acc) end)

  defp step_times(h, n) when n > 0,
    do: Enum.reduce(1..n, h, fn _, acc -> History.forward(acc) end)

  # Independent chronological list + index reference model. Only `replace` and `reject` leave
  # the current place beside its equal; `shown/1` is the list without those, and whatever
  # moves starts from it.
  defp model_new(start, limit), do: %{items: [start], index: 0, limit: limit}

  defp model_apply(%{items: [], index: nil} = m, {:go, p}),
    do: %{m | items: [p], index: 0}

  defp model_apply(%{items: items, index: idx, limit: limit} = m, {:go, p}) do
    if Enum.at(items, idx) === p do
      m
    else
      %{items: items, index: idx} = shown(m)
      trimmed = Enum.take(Enum.take(items, idx + 1) ++ [p], -limit)
      %{m | items: trimmed, index: length(trimmed) - 1}
    end
  end

  defp model_apply(m, :back), do: model_apply(m, {:jump, -1})
  defp model_apply(m, :forward), do: model_apply(m, {:jump, 1})
  defp model_apply(%{index: nil} = m, {:jump, _n}), do: m

  defp model_apply(m, {:jump, n}) do
    %{items: items, index: idx} = shown = shown(m)
    target = min(max(idx + n, 0), length(items) - 1)
    if target == idx, do: m, else: %{shown | index: target}
  end

  defp model_apply(%{items: [], index: nil} = m, {:replace, p}),
    do: %{m | items: [p], index: 0}

  defp model_apply(%{items: items, index: idx} = m, {:replace, p}),
    do: %{m | items: List.replace_at(items, idx, p)}

  defp model_apply(m, {:remove, p}), do: model_reject(m, &(&1 === p))
  defp model_apply(m, {:reject_kind, kind}), do: model_reject(m, Gen.predicate(kind))

  defp shown(%{index: nil} = m), do: m

  defp shown(%{items: items, index: idx} = m) do
    current = Enum.at(items, idx)

    beside =
      for at <- [idx - 1, idx + 1],
          at in 0..(length(items) - 1),
          Enum.at(items, at) === current,
          do: at

    kept = for {item, at} <- Enum.with_index(items), at not in beside, do: item
    %{m | items: kept, index: idx - Enum.count(beside, &(&1 < idx))}
  end

  defp model_reject(%{index: nil} = m, _fun), do: m

  # Flat-list filter model: recompute index from surviving original indices instead of
  # mirroring History.reject/2's back/future split.
  defp model_reject(%{items: items, index: idx} = m, fun) do
    kept =
      items
      |> Enum.with_index()
      |> Enum.reject(fn {item, _i} -> fun.(item) end)

    kept_items = Enum.map(kept, fn {item, _i} -> item end)

    case pick_surviving_index(kept, idx) do
      nil ->
        %{m | items: [], index: nil}

      kept_index ->
        # On either side each run of equal places becomes one.
        {behind, [current | ahead]} = Enum.split(kept_items, kept_index)
        behind = Enum.dedup(behind)
        %{m | items: behind ++ [current | Enum.dedup(ahead)], index: length(behind)}
    end
  end

  defp pick_surviving_index([], _old_idx), do: nil

  defp pick_surviving_index(kept, old_idx) do
    case Enum.find_index(kept, fn {_item, orig_i} -> orig_i == old_idx end) do
      nil ->
        # Pick the last surviving entry before old_idx, or the first one after it.
        kept
        |> Enum.with_index()
        |> Enum.filter(fn {{_item, orig_i}, _new_i} -> orig_i < old_idx end)
        |> case do
          [] -> 0
          earlier -> earlier |> List.last() |> elem(1)
        end

      exact ->
        exact
    end
  end

  defp observe_history(h) do
    %{
      empty?: History.empty?(h),
      current: History.current(h),
      back?: History.back?(h),
      forward?: History.forward?(h),
      back: History.entries(h, :back),
      forward: History.entries(h, :forward),
      size: History.size(h)
    }
  end

  defp observe_model(%{items: [], index: nil}) do
    %{
      empty?: true,
      current: nil,
      back?: false,
      forward?: false,
      back: [],
      forward: [],
      size: 0
    }
  end

  defp observe_model(%{items: items, index: idx}) do
    back = items |> Enum.take(idx) |> Enum.reverse()
    forward = Enum.drop(items, idx + 1)

    %{
      empty?: false,
      current: Enum.at(items, idx),
      back?: idx > 0,
      forward?: idx < length(items) - 1,
      back: back,
      forward: forward,
      size: length(items)
    }
  end
end
