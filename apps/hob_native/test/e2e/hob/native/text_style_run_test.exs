defmodule Hob.Native.TextStyleRunE2ETest do
  use ExUnit.Case, async: false

  alias Hob.Inspector
  alias Hob.TestSupport.Desktop
  import Hob.TestSupport.Desktop, only: [start_runtime!: 2]

  setup context do
    Desktop.setup(context, [])
  end

  alias Hob.Text.Buffer
  alias Hob.Text.Position
  alias Hob.Text.Range
  alias Hob.Text.StyleRun

  @moduletag :e2e

  defmodule View do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <text_surface
        id="styled-document"
        class="w-full h-full p-6 bg-slate-900 text-white text-lg"
        buffer={assigns.buffer}
        style_runs={assigns.style_runs}
      />
      """
    end

    @impl Hob.View
    def handle_info({:open, buffer, style_runs}, assigns),
      do: {:noreply, %{assigns | buffer: buffer, style_runs: style_runs}}
  end

  defmodule App do
    use Hob.Application

    @impl Hob.Application
    def mount(%{title: title, buffer: buffer, style_runs: style_runs}) do
      {:ok,
       [
         window title do
           size(640, 320)
           root(View, buffer: buffer, style_runs: style_runs)
         end
       ]}
    end
  end

  test "foreground style runs render through the editable native shaping path", %{
    desktop: desktop
  } do
    {:ok, buffer} = Buffer.new("orange weighted text\nplain text")
    range = Range.new(Position.new(0, 0), Position.new(0, 15))
    run = StyleRun.new(range, color: 0xF97316, font_weight: :bold, font_style: :italic)
    title = "Hob Style Run E2E #{System.unique_integer([:positive])}"

    runtime =
      start_runtime!(desktop,
        app: App,
        args: %{title: title, buffer: buffer, style_runs: [run]}
      )

    native_window = Desktop.window!(desktop, title)
    Desktop.await_frame!(desktop, runtime, 1, native_window)

    assert %{windows: [%{root: %{assigns: %{style_runs: [^run]}}}]} =
             Hob.Runtime.snapshot!(runtime)
  end

  # The place of a run is counted in the text. In the one before, this run has no place.
  test "the runs given with another buffer are of its text", %{desktop: desktop} do
    {:ok, empty} = Buffer.new("")
    {:ok, other} = Buffer.new("green")
    title = "Hob Style Run E2E #{System.unique_integer([:positive])}"
    args = %{title: title, buffer: empty, style_runs: []}
    runtime = start_runtime!(desktop, app: App, args: args)
    Inspector.settle(runtime)
    refute green?(runtime)

    run = StyleRun.new(Range.new(Position.new(0, 0), Position.new(0, 5)), color: 0x00FF00)
    [%{id: window_id}] = Hob.Runtime.snapshot!(runtime).windows
    {:ok, _snapshot} = Hob.Runtime.send_view(runtime, window_id, {:open, other, [run]})
    Inspector.settle(runtime)
    assert green?(runtime)
  end

  defp green?(runtime) do
    %{png: png} = Inspector.screenshot(runtime, nil)
    {:ok, _width, _height, pixels} = Hob.Native.Backend.decode_image(png)
    Enum.any?(for <<r, g, b, _a <- pixels>>, do: g > 200 and r < 90 and b < 90)
  end
end
