Hob.TestSupport.Examples.load!(:resource_ref_image)

defmodule Hob.Examples.ResourceRefImageTest do
  use Hob.Test, async: true

  test "installs one reusable raster while snapshots retain only its reference" do
    raster = Examples.ResourceRefImage.raster()
    assert %Hob.Raster{width: 160, height: 160} = raster

    runtime = start_runtime!(Examples.ResourceRefImage.App)
    :ok = Hob.Runtime.put_resource(runtime, "preview", Hob.Raster.to_payload(raster))

    assert %{
             attrs: %{
               label: "Four-color raster preview",
               raster: %{__type__: :resource_ref, id: "preview", type: :raster}
             }
           } = runtime |> tree() |> find!(type: :img)

    assert %{"preview" => %{__type__: :raster, width: 160, height: 160}} =
             snapshot(runtime).resources
  end
end
