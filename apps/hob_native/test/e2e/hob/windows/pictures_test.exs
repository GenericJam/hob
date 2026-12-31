defmodule Hob.Windows.PicturesE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.TestSupport.Desktop.Shows
  alias Hob.Windows

  test "a raster is drawn", %{windows: windows} do
    raster = Hob.Raster.new(1, 1, <<255, 0, 0, 255>>)
    assigns = %{raster: raster}

    tree = ~HOB"""
    <div class="flex w-full h-full bg-white">
      <img raster={assigns.raster} label="Red" class="w-[100px] h-[100px]" />
    </div>
    """

    {:ok, id, _pid} = open(windows, :pictures, Shows, %{tree: tree})
    assert pixel(id, {50.0, 50.0}) == {255, 0, 0}
    assert pixel(id, {150.0, 150.0}) == {255, 255, 255}
  end

  test "an image by reference is refused by name, and no window opens", %{windows: windows} do
    tree = %Hob.Element{type: :img, attrs: [raster: Hob.ResourceRef.new("page", :raster)]}

    assert {:error, {%{message: message}, _stacktrace}} =
             open(windows, :pictures, Shows, %{tree: tree})

    assert message =~ "raster on a img: a Hob.Window can't show a Hob.ResourceRef yet"
    assert Windows.whereis(windows, :pictures) == nil
  end
end
