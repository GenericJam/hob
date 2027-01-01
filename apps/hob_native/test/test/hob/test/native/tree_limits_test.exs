defmodule Hob.Test.Native.TreeLimitsTest do
  use Hob.Test, native: [size: {400, 300}]

  defmodule NestedView do
    use Hob.View

    @impl Hob.View
    def render(%{depth: depth}) do
      Enum.reduce(1..depth, %Hob.Element{type: :div, attrs: [id: "innermost"]}, fn _level,
                                                                                   child ->
        %Hob.Element{type: :div, children: [child]}
      end)
    end
  end

  defmodule NestedComponentsView do
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(%{depth: depth, component: component}) do
      Enum.reduce(1..depth, %Hob.Element{type: :div, attrs: [id: "innermost"]}, fn level, child ->
        around(component, %{child: child, id: "level-#{level}"})
      end)
    end

    defp around(:frost, assigns), do: ~HOB|<UI.frost id={@id}>{@child}</UI.frost>|
    defp around(:edge_fade, assigns), do: ~HOB|<UI.edge_fade id={@id}>{@child}</UI.edge_fade>|
  end

  defmodule ObserversView do
    use Hob.View

    @impl Hob.View
    def render(%{rows: rows}) do
      children =
        for index <- 1..rows do
          %Hob.Element{
            type: :div,
            attrs: [id: "row-#{index}", class: "w-[4px] h-[1px]", "phx-bounds-change": "row"]
          }
        end

      %Hob.Element{type: :div, attrs: [class: "flex flex-wrap w-[400px]"], children: children}
    end
  end

  # The native limit is 220 levels of payload; the harness wraps a view in up to three.
  test "a tree just under the nesting limit renders", %{ui: ui} do
    render(ui, NestedView, %{depth: 217})

    assert %{width: _} = bounds(ui, "innermost")
  end

  # An overflow ends the VM without naming a test. The harness has less stack than an app.
  test "so do components in components", %{ui: ui} do
    for component <- [:frost, :edge_fade] do
      render(ui, NestedComponentsView, %{depth: 217, component: component})
      assert %{width: _} = bounds(ui, "innermost")
    end
  end

  test "a tree nested too deep is rejected with a clear error instead of crashing", %{ui: ui} do
    for depth <- [221, 5_000] do
      assert_raise Hob.Test.NativeError, ~r/native_tree_too_deep/, fn ->
        render(ui, NestedView, %{depth: depth})
      end
    end

    render(ui, NestedView, %{depth: 3})
    assert %{width: _} = bounds(ui, "innermost")
  end

  test "every bounds observer reports, past 256 element ids", %{ui: ui} do
    render(ui, ObserversView, %{rows: 300})

    for index <- 1..300 do
      id = "row-#{index}"
      assert_receive {:hob, ^ui, {:event, %{type: :bounds, event: "row", value: %{id: ^id}}}}
    end
  end
end
