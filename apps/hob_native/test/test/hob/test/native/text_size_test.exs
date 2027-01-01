defmodule Hob.Test.Native.TextSizeTest do
  use Hob.Test, native: [size: {400, 300}]

  defmodule Sized do
    @moduledoc false
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col items-start">
        <div id="text" class="shrink-0"><text style={[font_size: {:px, @size}]}>A</text></div>
      </div>
      """
    end
  end

  test "a text takes the room of the largest there is", %{ui: ui} do
    largest = height(ui, 2000)
    assert largest > 2000
    assert height(ui, 2001) == largest
    assert height(ui, 99_999) == largest
    assert height(ui, 1000) < largest
  end

  defp height(ui, size) do
    render(ui, Sized, size: size / 1)
    settle(ui)
    bounds(ui, "text").height
  end
end
