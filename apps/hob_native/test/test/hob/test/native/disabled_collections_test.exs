defmodule Hob.Test.Native.DisabledCollectionsTest do
  # A list that was disabled as a whole still took clicks (#96).
  use Hob.Test, native: [size: {400, 300}]

  # Sixty rows, of which a few are in view.
  @count 60

  defmodule Collection do
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div id="around" class="h-[200px]">{collection(assigns)}</div>
      """
    end

    defp collection(%{kind: :list} = assigns) do
      ~HOB"""
      <UI.virtual_list id="it" label="It" selected="1" selected_index={0} disabled={@disabled} item_height={40} overscan={0} class="h-[200px]" phx-change="chosen" phx-activate="opened" phx-range="range">
        <UI.virtual_list_item :for={n <- 1..@count} id={n}><text>{"Row #{n}"}</text></UI.virtual_list_item>
      </UI.virtual_list>
      """
    end

    defp collection(%{kind: :table} = assigns) do
      ~HOB"""
      <UI.data_table id="it" label="It" selected="1" selected_index={0} disabled={@disabled} total_count={@count} offset={0} item_height={40} overscan={0} header_height={40} class="h-[200px]" phx-change="chosen" phx-activate="opened" phx-cell-change="cell" phx-sort="sorted" phx-range="range">
        <UI.table_column id="name" label="Name" width={800} sortable={true} />
        <UI.table_row :for={n <- 1..@count} id={n}><div id={"cell-#{n}"}><text>{"Row #{n}"}</text></div></UI.table_row>
      </UI.data_table>
      """
    end

    defp collection(%{kind: :tree} = assigns) do
      ~HOB"""
      <UI.tree id="it" label="It" selected="1" selected_index={0} disabled={@disabled} total_count={@count} offset={0} item_height={40} overscan={0} class="h-[200px]" phx-change="chosen" phx-activate="opened" phx-toggle="folded" phx-range="range">
        <UI.tree_item :for={n <- 1..@count} id={n} level={1} branch={n == 1}><text>{"Row #{n}"}</text></UI.tree_item>
      </UI.tree>
      """
    end

    defp collection(%{kind: :code} = assigns) do
      ~HOB"""
      <UI.code_viewer id="it" label="It" selected="1" selected_index={0} disabled={@disabled} total_count={@count} offset={0} item_height={40} overscan={0} class="h-[200px]" phx-change="chosen" phx-range="range">
        <UI.code_line :for={n <- 1..@count} id={n} number={n} text={"Row #{n}"} />
      </UI.code_viewer>
      """
    end
  end

  @kinds [
    list: {"listbox", ["chosen", "opened"]},
    table: {"grid", ["cell", "chosen", "opened", "sorted"]},
    tree: {"tree", ["chosen", "folded", "opened"]},
    code: {"listbox", ["chosen"]}
  ]

  for {kind, {role, all}} <- @kinds do
    test "a disabled #{kind} takes no click and no key, and says so", %{ui: ui} do
      draw(ui, unquote(kind), false)
      use_all(ui)
      assert heard() == unquote(all)
      refute accessible(ui, role: unquote(role), name: "It")[:enabled] == false

      draw(ui, unquote(kind), true)
      use_all(ui)
      assert heard() == []

      it = accessible(ui, role: unquote(role), name: "It")
      assert it.enabled == false
      assert length(rows(it)) >= 4
      assert Enum.all?(rows(it), &(&1[:enabled] == false))
    end

    test "a disabled #{kind} is reached with Tab and scrolled with the keys", %{ui: ui} do
      draw(ui, unquote(kind), true)
      assert {0, shown} = range()

      press(ui, :tab)
      press(ui, "end")
      assert {first, @count} = range()
      assert first > @count - shown - 2

      press(ui, "home")
      assert {0, ^shown} = range()

      for _row <- 1..3, do: press(ui, :arrow_down)
      assert {from, _to} = range()
      assert from == 3

      press(ui, "pagedown")
      assert {paged, _to} = range()
      assert paged >= from + 3

      # The wheel.
      scroll(ui, "around", delta: {0, -400})
      assert {wheeled, _to} = range()
      assert wheeled > paged
      assert heard() == []
    end
  end

  test "a disabled table is scrolled sideways with the keys", %{ui: ui} do
    draw(ui, :table, true)
    press(ui, :tab)
    first = bounds(ui, "cell-1").x

    press(ui, :arrow_right)
    press(ui, :arrow_right)
    assert bounds(ui, "cell-1").x == first - 80

    press(ui, :arrow_left)
    assert bounds(ui, "cell-1").x == first - 40
    for _more <- 1..3, do: press(ui, :arrow_left)
    assert bounds(ui, "cell-1").x == first
    assert heard() == []
  end

  defp draw(ui, kind, disabled) do
    render(ui, Collection, kind: kind, disabled: disabled, count: @count)
    settle(ui)
  end

  # Down the left side: two rows, and the head of a table. The first row twice, as it opens.
  defp use_all(ui) do
    for y <- [20, 20, 60, 100], do: click(ui, {30, y})
    for key <- [:arrow_down, :arrow_right, :enter], do: press(ui, key)
    settle(ui)
  end

  defp heard(names \\ []) do
    receive do
      {:hob, _ui, {:event, %{type: :change, event: name}}} -> heard([name | names])
    after
      0 -> names |> Enum.uniq() |> Enum.sort()
    end
  end

  # The rows asked for last.
  defp range(last \\ nil) do
    receive do
      {:hob, _ui, {:event, %{type: :range, value: %{first: first, last: to}}}} ->
        range({first, to})
    after
      100 -> last
    end
  end

  # Without the head of a table.
  defp rows(%{children: children}), do: Enum.reject(children, &head?/1)
  defp head?(row), do: Enum.any?(row[:children] || [], &(&1.role == "columnheader"))
end
