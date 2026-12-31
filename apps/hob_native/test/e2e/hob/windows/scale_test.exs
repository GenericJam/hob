defmodule Hob.Windows.ScaleE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Shows
  alias Hob.Windows

  setup do
    on_exit(fn -> Backend.text_scale("simulate", 0.0) end)
  end

  test "every window is drawn larger, now open or later, and is told", %{windows: windows} do
    :ok = Windows.set_ui_scale(windows, 1)
    {:ok, one, pid} = open(windows, :one, Shows, %{tree: box()})
    assert %{width: 100.0, height: 50.0} = element(one, "box")
    assert content(one) == {400.0, 300.0}

    :ok = Windows.set_ui_scale(windows, 1.5)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.5}}, 5_000
    assert eventually(fn -> match?(%{width: 150.0, height: 75.0}, element(one, "box")) end)

    {:ok, two, _pid} = open(windows, :two, Shows, %{tree: box()})
    assert %{width: 150.0, height: 75.0} = element(two, "box")
    assert content(two) == {600.0, 450.0}
  end

  test "a picture without a size grows too", %{windows: windows} do
    :ok = Windows.set_ui_scale(windows, 2)
    {:ok, red} = Hob.Picture.new(Hob.Raster.new(50, 50, :binary.copy(<<255, 0, 0, 255>>, 2_500)))
    assigns = %{red: red}

    tree = ~HOB"""
    <div class="flex items-start w-full h-full bg-white"><img raster={assigns.red} /></div>
    """

    {:ok, id, _pid} = open(windows, :picture, Shows, %{tree: tree})
    assert pixel(id, {95.0, 95.0}) == {255, 0, 0}
    assert pixel(id, {105.0, 105.0}) == {255, 255, 255}
  end

  test "the windows follow the system's text size until the app sets a number",
       %{windows: windows} do
    {:ok, id, pid} = open(windows, :system, Shows, %{tree: box()})
    {:ok, _setting} = Backend.text_scale("simulate", 1.25)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.25}}, 5_000
    assert eventually(fn -> element(id, "box").width == 125.0 end)

    :ok = Windows.set_ui_scale(windows, 1)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.0}}, 5_000
    {:ok, _setting} = Backend.text_scale("simulate", 2.0)
    refute_receive {:told, ^pid, {:window, :ui_scale, _scale}}, 300

    :ok = Windows.set_ui_scale(windows, :system)
    assert_receive {:told, ^pid, {:window, :ui_scale, 2.0}}, 5_000
  end

  defp box do
    ~HOB"""
    <div class="flex w-full h-full bg-white"><div id="box" class="w-[100px] h-[50px]"></div></div>
    """
  end

  defp content(id) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, info} = Backend.inspect_window(runtime, id)
    {info.content_width, info.content_height}
  end
end
