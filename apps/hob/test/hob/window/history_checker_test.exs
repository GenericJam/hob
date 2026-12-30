defmodule Hob.TestSupport.WindowHistoryTest do
  use ExUnit.Case, async: true

  alias Hob.TestSupport.WindowHistory

  @a {:change, :text, {1, "a"}}
  @b {:change, :text, {2, "b"}}
  @button {:window, :close_request}

  test "accepts what a window should do" do
    log = [
      opened(),
      {:push, @a},
      {:push, @b},
      {:drain, [@a, @b]},
      {:handled, 1},
      {:handled, 2},
      update("ab", 2),
      {:handled, :tick},
      {:refused, %{tree: %{text: "ab", ticks: 1}}, 2},
      :focus,
      update("ab", 2, 1),
      {:push, @button},
      {:drain, [@button]},
      {:handled, :close},
      {:close, [], :window}
    ]

    assert WindowHistory.check(log) == :ok
  end

  # The property is worth no more than this: every rule has a log that breaks only it.
  test "rejects a log that breaks a rule" do
    drained = [opened(), {:push, @a}, {:push, @b}, {:drain, [@a, @b]}]
    asked = [opened(), {:push, @button}, {:push, @a}, {:drain, [@button, @a]}]

    broken = [
      {drained ++ [{:handled, 1}, update("a", 2)], "before every drained event"},
      {drained ++ [{:handled, 2}], "out of order"},
      {drained ++ [{:handled, 1}, {:handled, 1}], "out of order"},
      {drained ++ [{:handled, :tick}], "out of turn"},
      {drained ++ [{:handled, 1}, {:drain, []}], "before the last batch"},
      {drained ++ [{:handled, 1}], "never handled"},
      {drained ++ [{:handled, 1}, {:handled, 2}], "never answered"},
      {drained ++ [{:handled, 1}, {:handled, 2}, {:drain, []}], "not answered"},
      {drained ++ [{:handled, 1}, {:handled, 2}, update("ab", 1)], "claims 1 events"},
      {drained ++ [{:handled, 1}, {:handled, 2}, update("a", 2)], "a tree shows"},
      {drained ++ [{:handled, 1}, {:close, [], :window}], "no reason not to handle"},
      {asked ++ [{:handled, 1}], "out of order"},
      {asked ++ [{:handled, :stay}, {:close, [], :window}], "no reason not to handle"},
      {[opened(), {:push, @a}], "never drained"},
      {[opened(), {:push, @a}, {:drain, []}], "did not take what was queued"},
      {[opened(), {:push, @a}, {:close, [], :window}], "did not drop what was queued"},
      {[opened(), update("", 0)], "unchanged tree"},
      {[opened(), {:handled, :tick}, refused("", 0, 1)], "never sent again"},
      {[opened(), {:handled, :tick}, refused("a", 0, 1)], "a tree shows"},
      {drained ++ [{:handled, 1}, refused("a", 2)], "before every drained event"},
      {drained ++ [{:handled, 1}, {:handled, 2}, refused("ab", 1)], "claims 1 events"},
      {[opened(), {:handled, :tick}], "isn't shown"},
      {[opened(), {:close, [], :window}, update("", 0)], "after the window closed"},
      {[opened(), opened()], "opened while open"},
      {[{:open, %{tree: %{text: "a", ticks: 0}}}], "left over"}
    ]

    for {log, rule} <- broken do
      assert {:error, reason, _seen} = WindowHistory.check(log)
      assert reason =~ rule
    end
  end

  defp refused(text, drained, ticks \\ 0),
    do: {:refused, %{tree: %{text: text, ticks: ticks}}, drained}

  defp opened, do: {:open, %{tree: %{text: "", ticks: 0}}}

  defp update(text, drained, ticks \\ 0),
    do: {:update, %{tree: %{text: text, ticks: ticks}}, drained}
end
