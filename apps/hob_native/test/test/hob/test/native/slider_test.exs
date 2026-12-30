defmodule Hob.Test.Native.SliderTest do
  use Hob.Test, native: [size: {360, 100}]

  defmodule SliderView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <Hob.UI.slider id="volume" label="Volume" class="w-[320px] h-6"
        value={assigns.value} min={0.0} max={100.0} step={5.0}
        disabled={assigns.disabled} phx-change="changed" phx-release="released" />
      """
    end
  end

  test "drag emits change and release and accepts a controlled rerender", %{ui: ui} do
    render(ui, SliderView, value: 25.0, disabled: false)
    settle(ui)
    %{x: x, y: y, width: width, height: height} = bounds(ui, "volume")
    drag(ui, {x + width * 0.25, y + height / 2}, {x + width * 0.75, y + height / 2})

    assert_receive {:hob, ^ui, {:event, %{type: :release, event: "released", value: value}}}
                   when value > 25.0

    # A drag reports a change per move it makes; the last is the value it releases at.
    assert value == List.last(changes(ui))
    render(ui, SliderView, value: value, disabled: false)
    settle(ui)
    refute_receive {:hob, ^ui, {:event, %{event: "changed"}}}
  end

  test "disabled sliders suppress drag events", %{ui: ui} do
    render(ui, SliderView, value: 25.0, disabled: true)
    settle(ui)
    %{x: x, y: y, width: width, height: height} = bounds(ui, "volume")
    drag(ui, {x + width * 0.25, y + height / 2}, {x + width * 0.75, y + height / 2})
    refute_receive {:hob, ^ui, {:event, _}}
  end

  defp changes(ui) do
    receive do
      {:hob, ^ui, {:event, %{type: :change, event: "changed", value: value}}} ->
        [value | changes(ui)]
    after
      0 -> []
    end
  end
end
