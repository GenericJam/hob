defmodule Hob.SurfaceTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Surface
  alias Hob.TestSupport.SurfaceGenerators, as: Gen

  test "geometry/3 gives whole device pixels" do
    assert Surface.geometry(100, 50.5, 1.5) ==
             %{width: 100.0, height: 50.5, pixel_width: 150, pixel_height: 76, scale: 1.5}
  end

  test "event!/1 fills in what is left out" do
    assert {:pointer, %{button: nil, modifiers: []}} =
             Surface.event!({:pointer, %{phase: :move, x: 1, y: 2}})

    assert {:key, %{text: nil, repeat: false, modifiers: [:cmd]}} =
             Surface.event!({:key, %{phase: :down, key: "a", modifiers: [:cmd]}})
  end

  test "event!/1 refuses what isn't an event" do
    for wrong <- [
          :resize,
          {:resize, %{width: 1, height: 1}},
          {:theme, :blue},
          {:visible, nil},
          {:pointer, %{phase: :move, x: 1}},
          {:pointer, %{phase: :move, x: 1, y: 1, button: :none}},
          {:pointer, %{phase: :move, x: 1, y: 1, colour: 3}},
          {:wheel, %{x: 1, y: 1, dx: 1, dy: 1, modifiers: [:hyper]}},
          {:key, %{phase: :down, key: "a", text: 3}}
        ] do
      assert_raise ArgumentError, fn -> Surface.event!(wrong) end
    end
  end

  property "an event that was filled in stays as it is" do
    check all(event <- Gen.event()) do
      assert Surface.event!(event) == event
    end
  end
end
