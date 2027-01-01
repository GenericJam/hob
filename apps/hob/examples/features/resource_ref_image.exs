# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run examples/features/resource_ref_image.exs

Code.require_file("support/resource_ref_image.exs", __DIR__)

{:ok, runtime} = Hob.Runtime.start_link(app: Examples.ResourceRefImage.App)

:ok =
  Hob.Runtime.put_resource(
    runtime,
    "preview",
    Examples.ResourceRefImage.raster() |> Hob.Raster.to_payload()
  )

IO.puts("Resource Reference Image is running. Press Ctrl+C twice to exit.")
Hob.Dev.Reload.wait(runtime, files: [Path.join(__DIR__, "support/resource_ref_image.exs")])
