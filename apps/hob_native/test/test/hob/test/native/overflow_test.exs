defmodule Hob.Test.Native.OverflowTest do
  # A class as `overflow-y-auto` makes an element scroll, as in a browser.
  use Hob.Test, native: [size: {320, 240}]

  defmodule Lines do
    @moduledoc false
    # What people write: a heading, a list that takes the rest of the height, and a footer.
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      assigns = Map.merge(%{class: nil, row: nil, rows: 30, note: false, long: true}, assigns)

      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <text :if={@note} id="note" class="h-[20px] shrink-0">Note</text>
        <div id="head" class="h-[40px] shrink-0" />
        {list(assigns)}
        <div id="foot" class="h-[40px] shrink-0" />
      </div>
      """
    end

    defp list(%{class: :plain} = assigns),
      do: ~HOB|<div class="flex-1 overflow-y-auto">{rows(assigns)}</div>|

    defp list(%{class: :min} = assigns),
      do: ~HOB|<div class="min-h-0 flex-1 overflow-y-auto">{rows(assigns)}</div>|

    defp list(%{class: :both} = assigns),
      do: ~HOB|<div class="flex-1 overflow-auto">{rows(assigns)}</div>|

    defp list(%{class: :column} = assigns),
      do: ~HOB|<div class="flex flex-col flex-1 gap-1 overflow-y-auto">{rows(assigns)}</div>|

    defp list(%{class: :beside} = assigns) do
      ~HOB"""
      <div class="flex flex-row flex-1 min-h-0">
        <div class="w-[60px]" />
        <div class="flex-1 overflow-y-auto">{rows(assigns)}</div>
      </div>
      """
    end

    defp list(%{class: :fixed} = assigns),
      do: ~HOB|<div class="h-[100px] overflow-y-auto">{rows(assigns)}</div>|

    defp list(%{class: :condition} = assigns),
      do: ~HOB|<div class={["flex-1 min-h-0", @long && "overflow-y-auto"]}>{rows(assigns)}</div>|

    defp rows(assigns) do
      ~HOB"""
      <div :for={n <- 1..@rows} id={"row-#{n}"} class={@row}><text>Row {n}</text></div>
      """
    end
  end

  for class <- [:plain, :min, :both, :column, :beside] do
    test "#{class}: the list takes what is left, and scrolls in it", %{ui: ui} do
      show(ui, Lines, class: unquote(class))

      # Nothing is pushed out of the window, and no row is squeezed.
      assert bounds(ui, "foot").y == 200.0
      assert bounds(ui, "row-1").y == 40.0
      heights = for n <- 1..30, uniq: true, do: bounds(ui, "row-#{n}").height
      assert [height] = heights
      assert height > 10

      step = bounds(ui, "row-2").y - 40
      assert_in_delta step, height + if(unquote(class) == :column, do: 4, else: 0), 0.1

      wheel(ui, "row-2", -50)
      assert_in_delta bounds(ui, "row-1").y, -10, 0.1
      wheel(ui, "foot", -50)
      assert_in_delta bounds(ui, "row-1").y, -10, 0.1

      # To its end and no further.
      wheel(ui, "row-5", -5_000)
      last = bounds(ui, "row-30")
      assert_in_delta last.y + last.height, 200, 0.1
    end
  end

  test "a list with a height of its own, and one that is short", %{ui: ui} do
    show(ui, Lines, class: :fixed)
    assert bounds(ui, "foot").y == 140.0
    wheel(ui, "row-1", -30)
    assert_in_delta bounds(ui, "row-1").y, 10, 0.1

    show(ui, Lines, class: :plain, rows: 2)
    wheel(ui, "row-1", -30)
    assert_in_delta bounds(ui, "row-1").y, 40, 0.1
  end

  test "a row with a height gives way to its text, unless it is shrink-0", %{ui: ui} do
    show(ui, Lines, class: :column, row: "h-[50px]")
    assert bounds(ui, "row-1").height < 50
    show(ui, Lines, class: :column, row: "h-[50px] shrink-0")
    assert bounds(ui, "row-1").height == 50.0
  end

  test "without an id it keeps its position when something before it comes or goes", %{ui: ui} do
    show(ui, Lines, class: :plain)
    wheel(ui, "row-1", -60)
    assert_in_delta bounds(ui, "row-1").y, -20, 0.1

    show(ui, Lines, class: :plain, note: true)
    assert_in_delta bounds(ui, "row-1").y, 0, 0.1
    show(ui, Lines, class: :plain)
    assert_in_delta bounds(ui, "row-1").y, -20, 0.1
  end

  test "it is a scrolling element to a screen reader and the inspector", %{ui: ui} do
    show(ui, Lines, class: :plain)
    role = if match?({:unix, :darwin}, :os.type()), do: "group", else: "scrollview"
    assert %{role: ^role, children: children} = accessible(ui, role: role)
    assert Enum.any?(children, &match?(%{name: "Row 1"}, &1))
  end

  defmodule Nested do
    @moduledoc false
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="w-full h-full overflow-y-auto">
        <div id="inner" class="h-[100px] overflow-y-auto">
          <div :for={n <- 1..10} id={"in-#{n}"} class="h-[30px]" />
        </div>
        <div :for={n <- 1..10} id={"out-#{n}"} class="h-[30px]" />
      </div>
      """
    end
  end

  test "one in the other: each scrolls by itself", %{ui: ui} do
    show(ui, Nested, [])
    wheel(ui, "in-1", -30)
    assert {bounds(ui, "in-1").y, bounds(ui, "out-1").y} == {-30.0, 100.0}
    wheel(ui, "out-1", -40)
    assert {bounds(ui, "in-1").y, bounds(ui, "out-1").y} == {-70.0, 60.0}

    # At its end the outer one goes on.
    wheel(ui, "in-4", -5_000)
    assert {bounds(ui, "in-10").y, bounds(ui, "out-1").y} == {30.0, 60.0}
    wheel(ui, "in-9", -20)
    assert {bounds(ui, "in-10").y, bounds(ui, "out-1").y} == {10.0, 40.0}
  end

  defmodule WithList do
    @moduledoc false
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="w-full h-full overflow-y-auto">
        <div id="before" class="h-[20px]" />
        {list(assigns)}
        <div :for={n <- 1..20} id={"after-#{n}"} class="h-[30px]" />
      </div>
      """
    end

    defp list(%{kind: :list} = assigns) do
      ~HOB"""
      <UI.virtual_list id="list" label="List" item_height={30} class="h-[90px]">
        <UI.virtual_list_item :for={n <- 1..10} id={"item-#{n}"}><.content n={n} /></UI.virtual_list_item>
      </UI.virtual_list>
      """
    end

    defp list(%{kind: :collection} = assigns) do
      ~HOB"""
      <UI.virtual_collection id="list" label="List" class="h-[90px]">
        <UI.virtual_item :for={n <- 1..10} id={"item-#{n}"}><.content n={n} /></UI.virtual_item>
      </UI.virtual_collection>
      """
    end

    defp content(assigns), do: ~HOB|<div id={"in-#{@n}"} class="h-[30px]" />|
  end

  for kind <- [:list, :collection] do
    test "a virtual #{kind} inside keeps the wheel until it is at its end", %{ui: ui} do
      show(ui, WithList, kind: unquote(kind))
      assert {bounds(ui, "before").y, bounds(ui, "in-2").y} == {0.0, 50.0}
      wheel(ui, "in-2", -30)
      assert {bounds(ui, "before").y, bounds(ui, "in-3").y} == {0.0, 50.0}

      wheel(ui, "in-3", -5_000)
      assert bounds(ui, "before").y == 0.0
      wheel(ui, "in-9", -20)
      assert bounds(ui, "before").y == -20.0
    end
  end

  defmodule Boards do
    @moduledoc false
    # Columns from a component, each a list without an id in an element with one, as rows of a `:for` are.
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex w-full h-full">
        <div :for={name <- @names} id={name} class="flex flex-col w-[100px] h-full">
          <.cards name={name} />
        </div>
      </div>
      """
    end

    def cards(assigns) do
      ~HOB"""
      <div class="flex-1 overflow-y-auto">
        <div :for={n <- 1..20} id={"#{@name}-#{n}"} class="h-[30px]" />
      </div>
      """
    end
  end

  test "lists from one place are apart by the id around them", %{ui: ui} do
    show(ui, Boards, names: ["a", "b"])
    wheel(ui, "a-1", -60)
    wheel(ui, "b-1", -90)
    assert {bounds(ui, "a-1").y, bounds(ui, "b-1").y} == {-60.0, -90.0}

    show(ui, Boards, names: ["b"])
    assert bounds(ui, "b-1").y == -90.0
    show(ui, Boards, names: ["c", "b"])
    assert {bounds(ui, "c-1").y, bounds(ui, "b-1").y} == {0.0, -90.0}
  end

  defmodule Field do
    @moduledoc false
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <div class={["flex flex-col flex-1", @long && "overflow-y-auto"]}>
          <Hob.UI.input id="name" label="Name" value="" phx-change="name" />
          <div id="in" class="h-[20px]" />
        </div>
      </div>
      """
    end
  end

  test "a field keeps the focus when what it is in begins to scroll", %{ui: ui} do
    show(ui, Field, long: false)
    focus(ui, "name")

    for long <- [false, true, false] do
      show(ui, Field, long: long)
      press(ui, "a")
      assert_receive {:hob, ^ui, {:event, %{type: :change, event: "name"}}}
    end
  end

  defmodule Sideways do
    @moduledoc false
    # A page with a wide table in it.
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="w-full h-full overflow-y-auto">
        <div class="flex w-[200px] h-[60px] overflow-x-auto">
          <div :for={n <- 1..10} id={"cell-#{n}"} class="w-[50px] h-[40px] shrink-0" />
        </div>
        <div id="below" class="h-[600px]" />
      </div>
      """
    end
  end

  test "a wheel that turns up and down moves the page, not the strip under it", %{ui: ui} do
    show(ui, Sideways, [])
    wheel(ui, "cell-1", -30)
    assert {bounds(ui, "cell-1").x, bounds(ui, "below").y} == {0.0, 30.0}

    # What Shift and the wheel, and a touchpad, send.
    sideways(ui, "cell-2", -20)
    assert {bounds(ui, "cell-1").x, bounds(ui, "below").y} == {-20.0, 30.0}

    # At the strip's end it doesn't become a turn up and down for the page.
    sideways(ui, "cell-2", -5_000)
    sideways(ui, "cell-9", -20)
    assert {bounds(ui, "cell-10").x, bounds(ui, "below").y} == {150.0, 30.0}
  end

  defp sideways(ui, target, dx) do
    scroll(ui, target, delta: {dx, 0})
    settle(ui)
  end

  defp show(ui, view, assigns) do
    render(ui, view, assigns)
    settle(ui)
  end

  defp wheel(ui, target, dy) do
    scroll(ui, target, delta: {0, dy})
    settle(ui)
  end
end
