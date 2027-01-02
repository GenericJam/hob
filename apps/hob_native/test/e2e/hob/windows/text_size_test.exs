defmodule Hob.Windows.TextSizeE2ETest do
  # A text so large that its glyphs can't be made ended the program, and with it all windows (#155).
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Native.{Backend, GPUI}
  alias Hob.TestSupport.Desktop.Shows

  # The character is a filled box, and the line is lower than it at every scale, so that the window is
  # inside of it.
  def page(assigns) do
    ~HOB"""
    <div class="w-full h-full bg-white overflow-hidden">
      <text class={["text-black leading-[200px]", @class]} style={@style}>█</text>
    </div>
    """
  end

  for scale <- [0.25, 1, 3, 8] do
    test "a text of any size is drawn, at #{scale}", %{windows: windows} do
      :ok = Hob.Windows.set_ui_scale(windows, unquote(scale))

      for {class, style} <- [
            {"text-[2000px]", nil},
            {"text-[99999px]", nil},
            {nil, [font_size: {:px, 1.0e9}]}
          ] do
        tree = page(%{class: class, style: style})
        {:ok, id, _process} = open(windows, :large, Shows, %{tree: tree})
        {:ok, runtime} = GPUI.runtime(id)
        {:ok, _id} = Backend.await_frame(runtime, id, 10_000)
        {:ok, %{png: png}} = Backend.capture_window(runtime, id, [20.0, 20.0, 40.0, 40.0])
        {:ok, _width, _height, pixels} = Backend.decode_image(png)

        assert for(<<r, g, b, _ <- pixels>>, uniq: true, do: {r, g, b}) == [{0, 0, 0}]
        :ok = Hob.Windows.close(windows, :large)
      end
    end
  end

  test "a wide character at the limit, and a next text as usual", %{windows: windows} do
    assigns = %{}

    tree = ~HOB"""
    <div class="w-full h-full bg-white">
      <text class="text-[99999px] leading-[20px] text-black">﷽</text>
      <div id="next"><text class="text-sm text-black">Next</text></div>
    </div>
    """

    :ok = Hob.Windows.set_ui_scale(windows, 1)
    {:ok, id, _process} = open(windows, :wide, Shows, %{tree: tree})
    assert %{height: height} = element(id, "next")
    assert height > 10 and height < 40
  end
end
