defmodule Hob.History.AssignsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.History
  alias Hob.History.Assigns
  alias Hob.TestSupport.HistoryGenerators, as: Gen

  test "stores independent named histories alongside existing assigns" do
    assigns =
      %{title: "Files"}
      |> Assigns.put(:left, "/home")
      |> Assigns.put(:right, "/tmp", limit: 2)
      |> Assigns.go(:left, "/home/docs")
      |> Assigns.go(:right, "/var")

    assert assigns.title == "Files"
    assert Enum.sort(Assigns.names(assigns)) == [:left, :right]
    assert Assigns.current(assigns, :left) == "/home/docs"
    assert Assigns.current(assigns, :right) == "/var"
  end

  test "supports navigating, jumping, replacing, removing, and deleting per pane" do
    assigns =
      %{}
      |> Assigns.put({:pane, 1}, :a)
      |> Assigns.go({:pane, 1}, :b)
      |> Assigns.go({:pane, 1}, :c)
      |> Assigns.back({:pane, 1})
      |> Assigns.replace({:pane, 1}, :b2)

    assert Assigns.back?(assigns, {:pane, 1})
    assert Assigns.forward?(assigns, {:pane, 1})
    assert Assigns.entries(assigns, {:pane, 1}, :back) == [:a]
    assert Assigns.entries(assigns, {:pane, 1}, :forward) == [:c]

    moved =
      assigns
      |> Assigns.jump({:pane, 1}, 1)
      |> Assigns.remove({:pane, 1}, :b2)

    assert Assigns.current(moved, {:pane, 1}) == :c
    assert Assigns.entries(moved, {:pane, 1}, :back) == [:a]

    cleaned = Assigns.delete(moved, {:pane, 1})
    assert Assigns.get(cleaned, {:pane, 1}) == nil
    assert Assigns.fetch(cleaned, {:pane, 1}) == :error
  end

  test "works through a socket-like struct with an assigns field" do
    socket = %{assigns: Assigns.put(%{}, :main, "/start")}
    socket = %{socket | assigns: Assigns.go(socket.assigns, :main, "/next")}

    assert Assigns.current(socket.assigns, :main) == "/next"
    assert Assigns.forward(socket.assigns, :main) == socket.assigns
  end

  test "raises KeyError when reading or updating an unregistered history name" do
    assigns = Assigns.put(%{}, :left, "/home")

    assert_raise KeyError, fn -> Assigns.current(assigns, :missing) end
    assert_raise KeyError, fn -> Assigns.go(assigns, :missing, "/tmp") end
    assert_raise KeyError, fn -> Assigns.back(assigns, :missing) end
    assert_raise KeyError, fn -> Assigns.reject(assigns, :missing, fn _ -> false end) end
  end

  test "fetch/2 and get/2 return missing markers without raising" do
    assert Assigns.fetch(%{}, :main) == :error
    assert Assigns.get(%{}, :main) == nil
    assert {:ok, %History{}} = Assigns.put(%{}, :main, :home) |> Assigns.fetch(:main)
    assert Assigns.delete(%{title: "Keep"}, :main) == %{title: "Keep"}
  end

  test "reject/3 removes matching entries only from the named history" do
    assigns =
      %{}
      |> Assigns.put(:left, "/a")
      |> Assigns.go(:left, "/b")
      |> Assigns.put(:right, "/a")
      |> Assigns.go(:right, "/b")
      |> Assigns.reject(:left, &(&1 == "/a"))

    assert Assigns.entries(assigns, :left, :back) == []
    assert Assigns.entries(assigns, :right, :back) == ["/a"]
  end

  test "put/4 resets an existing history and applies the new limit" do
    assigns =
      %{}
      |> Assigns.put(:main, :a)
      |> Assigns.go(:main, :b)
      |> Assigns.go(:main, :c)
      |> Assigns.put(:main, :x, limit: 1)
      |> Assigns.go(:main, :y)

    assert Assigns.current(assigns, :main) == :y
    assert Assigns.size(assigns, :main) == 1
    refute Assigns.back?(assigns, :main)
  end

  test "empty?/2 and size/2 distinguish an empty history from a nil current place" do
    assigns =
      %{}
      |> Assigns.put(:nil_place, nil)
      |> Assigns.put(:cleared, :a)
      |> Assigns.remove(:cleared, :a)

    assert Assigns.current(assigns, :nil_place) == nil
    refute Assigns.empty?(assigns, :nil_place)
    assert Assigns.size(assigns, :nil_place) == 1

    assert Assigns.current(assigns, :cleared) == nil
    assert Assigns.empty?(assigns, :cleared)
    assert Assigns.size(assigns, :cleared) == 0
  end

  property "mutating one named history never changes another" do
    check all(
            left_name <- one_of([constant(:left), constant({:pane, 1}), constant("left")]),
            right_name <- one_of([constant(:right), constant({:pane, 2}), constant("right")]),
            left_start <- Gen.place(),
            right_start <- Gen.place(),
            left_cmds <- Gen.commands(),
            right_cmds <- Gen.commands()
          ) do
      base =
        %{}
        |> Assigns.put(left_name, left_start)
        |> Assigns.put(right_name, right_start)

      after_left = Enum.reduce(left_cmds, base, &apply_assign_cmd(&2, left_name, &1))
      assert Assigns.get(after_left, right_name) === Assigns.get(base, right_name)

      after_right = Enum.reduce(right_cmds, after_left, &apply_assign_cmd(&2, right_name, &1))
      assert Assigns.get(after_right, left_name) === Assigns.get(after_left, left_name)

      after_delete = Assigns.delete(after_right, left_name)
      assert Assigns.get(after_delete, right_name) === Assigns.get(after_right, right_name)
    end
  end

  defp apply_assign_cmd(assigns, name, {:go, p}), do: Assigns.go(assigns, name, p)
  defp apply_assign_cmd(assigns, name, :back), do: Assigns.back(assigns, name)
  defp apply_assign_cmd(assigns, name, :forward), do: Assigns.forward(assigns, name)
  defp apply_assign_cmd(assigns, name, {:jump, n}), do: Assigns.jump(assigns, name, n)
  defp apply_assign_cmd(assigns, name, {:replace, p}), do: Assigns.replace(assigns, name, p)
  defp apply_assign_cmd(assigns, name, {:remove, p}), do: Assigns.remove(assigns, name, p)

  defp apply_assign_cmd(assigns, name, {:reject_kind, kind}),
    do: Assigns.reject(assigns, name, Gen.predicate(kind))
end
