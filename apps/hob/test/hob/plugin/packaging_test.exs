defmodule Hob.Plugin.PackagingTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.TestSupport.PluginGenerators

  alias Hob.Plugin.{Manifest, Packaging}

  defp manifest(app, packaging) do
    {:ok, manifest} =
      Manifest.validate(
        %{
          plugin_spec_version: 1,
          name: app,
          kind: :elixir,
          description: "x",
          packaging: packaging
        },
        app,
        []
      )

    manifest
  end

  test "facts are merged, and a library says whose it is" do
    camera =
      manifest(:hob_camera, %{
        macos: %{
          info_plist: %{"NSCameraUsageDescription" => "To take a picture."},
          entitlements: %{"com.apple.security.device.camera" => true, "groups" => ["b"]}
        },
        windows: %{capabilities: ["webcam"], restricted_capabilities: ["graphicsCapture"]},
        linux: %{debian_packages: ["libv4l-0"], libraries: ["priv/x.so"]}
      })

    scanner =
      manifest(:hob_scanner, %{
        macos: %{
          info_plist: %{"NSCameraUsageDescription" => "To scan a code."},
          entitlements: %{"com.apple.security.device.camera" => true, "groups" => ["a", "b"]}
        },
        windows: %{capabilities: ["internetClient", "webcam"]},
        linux: %{libraries: ["priv/x.so"]}
      })

    assert Packaging.merge([camera, scanner]) ==
             {:ok,
              %{
                macos: %{
                  info_plist: %{
                    "NSCameraUsageDescription" => "To scan a code. To take a picture."
                  },
                  entitlements: %{
                    "com.apple.security.device.camera" => true,
                    "groups" => ["a", "b"]
                  },
                  libraries: []
                },
                windows: %{
                  capabilities: ["internetClient", "webcam"],
                  restricted_capabilities: ["graphicsCapture"],
                  libraries: []
                },
                linux: %{
                  debian_packages: ["libv4l-0"],
                  libraries: [
                    %{plugin: :hob_camera, path: "priv/x.so"},
                    %{plugin: :hob_scanner, path: "priv/x.so"}
                  ]
                }
              }}
  end

  test "every disagreement is a conflict that names the plugins" do
    a = manifest(:hob_a, %{macos: %{info_plist: %{"X" => 1}, entitlements: %{"sandbox" => true}}})

    b =
      manifest(:hob_b, %{macos: %{info_plist: %{"X" => 2}, entitlements: %{"sandbox" => false}}})

    assert Packaging.merge([b, a]) ==
             {:error,
              [
                "plugins disagree about the Info.plist key X: :hob_a wants 1, :hob_b wants 2",
                "plugins disagree about the entitlement sandbox: :hob_a wants true, :hob_b wants false"
              ]}
  end

  test "usage descriptions are joined in Info.plist, and nowhere else" do
    [a, b] =
      for {app, text} <- [hob_a: "Alpha.", hob_b: "Beta."] do
        entries = %{"FooUsageDescription" => text}
        manifest(app, %{macos: %{info_plist: entries, entitlements: entries}})
      end

    assert Packaging.merge([a, b]) ==
             {:error,
              [
                "plugins disagree about the entitlement FooUsageDescription: " <>
                  ~s(:hob_a wants "Alpha.", :hob_b wants "Beta.")
              ]}
  end

  property "the merged facts don't depend on the order of the plugins" do
    apps = [:hob_a, :hob_b, :hob_c]

    check all(
            manifests <- fixed_list(Enum.map(apps, &manifest/1)),
            shuffled <- shuffle(manifests)
          ) do
      merge = fn manifests ->
        manifests
        |> Enum.map(fn manifest ->
          {:ok, filled} = Manifest.validate(manifest, manifest.name, modules())
          filled
        end)
        |> Packaging.merge()
      end

      assert merge.(shuffled) == merge.(manifests)
    end
  end
end
