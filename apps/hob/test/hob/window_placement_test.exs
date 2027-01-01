defmodule Hob.WindowPlacementTest do
  # The settings process is the whole VM's.
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias Hob.Settings
  alias Hob.TestSupport.OwnSettings
  alias Hob.TestSupport.StorageGenerators
  alias Hob.WindowPlacement

  @moduletag :capture_log

  @laptop %{id: "laptop", x: 0, y: 25, width: 1440, height: 875, primary: true}
  @external %{id: "external", x: 1440, y: 0, width: 2560, height: 1440}

  @window %WindowPlacement{x: 1540, y: 200, width: 1000, height: 700, display: @external}

  defp place(placement), do: {placement.x, placement.y, placement.width, placement.height}

  describe "restore/2" do
    test "leaves a window alone whose display is as it was" do
      assert WindowPlacement.restore(@window, [@laptop, @external]) == @window
    end

    test "keeps a window's place on a display that is now on the other side" do
      moved = %{@external | x: -2560, y: 100}
      restored = WindowPlacement.restore(@window, [@laptop, moved])
      assert place(restored) == {-2460, 300, 1000, 700}
      assert restored.display == moved
    end

    test "moves the whole window onto the primary display when its own is gone" do
      other = %{id: "other", x: -800, y: 0, width: 800, height: 600}
      restored = WindowPlacement.restore(%{@window | maximized: true}, [other, @laptop])
      assert place(restored) == {440, 200, 1000, 700}
      assert restored.display == @laptop
      assert restored.maximized
    end

    test "moves the whole window onto the display it overlaps, although it overlaps little" do
      window = %{@window | x: 1420}
      other = %{id: "other", x: 5000, y: 0, width: 800, height: 600, primary: true}

      assert place(WindowPlacement.restore(window, [other, %{@laptop | primary: false}])) ==
               {440, 200, 1000, 700}
    end

    test "finds the display again by its place when the window system gave it a new ID" do
      renamed = %{@external | id: "renamed"}
      restored = WindowPlacement.restore(@window, [@laptop, renamed])
      assert restored == %{@window | display: renamed}
    end

    test "uses the first display when none is primary, and none when there is none" do
      first = %{id: "first", x: -9000, y: 0, width: 800, height: 600}
      second = %{first | id: "second", x: -8200}
      assert WindowPlacement.restore(@window, [first, second]).display == first
      assert WindowPlacement.restore(@window, []) == @window
    end

    test "shrinks a window to its display, and never makes one larger" do
      small = %{@external | width: 800, height: 600}
      assert place(WindowPlacement.restore(@window, [small])) == {1540, 0, 800, 600} |> below(200)

      palette = %{@window | width: 90, height: 40}
      assert WindowPlacement.restore(palette, [@external]) == palette
    end

    test "leaves a window partly off its display, but not out of reach" do
      partly = %{@window | x: 700, y: 1300}
      assert WindowPlacement.restore(partly, [@external]) == partly

      # Less than the buttons at the end of a title bar on Windows, 138 points.
      buttons_only = %{@window | x: 540}
      assert WindowPlacement.restore(buttons_only, [@external]).x == 640

      above = %{@window | y: -20}
      assert WindowPlacement.restore(above, [@external]).y == 0

      # Where Windows puts a window that is minimised.
      minimised = %{@window | x: -32_000, y: -32_000}
      assert {640, 0, 1000, 700} == place(WindowPlacement.restore(minimised, [@external]))
    end
  end

  defp below({x, _y, width, height}, y), do: {x, y, width, height}

  describe "save/2 and load/1" do
    setup do
      OwnSettings.stop_hobs()
      start_supervised!(Settings)
      :ok
    end

    test "each window has its own, by atom or string" do
      assert WindowPlacement.load(:main) == :not_found
      assert WindowPlacement.save(:main, @window) == :ok
      assert WindowPlacement.save("other", %{@window | x: 0.5, display: nil}) == :ok
      assert WindowPlacement.load("main") == {:ok, @window}
      assert WindowPlacement.load(:other) == {:ok, %{@window | x: 0.5, display: nil}}
      assert Settings.all() == %{}
    end

    test "there is none while the database can't be used" do
      :ok = WindowPlacement.save(:main, @window)
      on_exit(fn -> Application.delete_env(:hob, :repo) end)
      Application.put_env(:hob, :repo, Hob.TestSupport.TestRepo)
      assert WindowPlacement.load(:other) == :not_found
    end

    test "something else under the key is not a placement" do
      saved = Map.from_struct(@window)

      for other <- [
            nil,
            "text",
            %{},
            %{saved | x: "1"},
            %{saved | width: 0},
            %{saved | maximized: nil},
            %{saved | display: %{id: 1}},
            %{saved | display: Map.delete(@external, :id)}
          ] do
        :ok = Settings.put("hob.window_placement.main", other)
        assert WindowPlacement.load(:main) == :not_found
      end
    end

    test "a name is any term that names a window, and each has its own placement" do
      names = [
        {:note, 7},
        {:note, 7.0},
        {:note, "7"},
        [:note, 7],
        %{note: 7},
        <<255>>,
        {:file, <<"caf", 233>>},
        [:improper | 1]
      ]

      for {name, x} <- Enum.with_index(names),
          do: assert(WindowPlacement.save(name, %{@window | x: x}) == :ok)

      for {name, x} <- Enum.with_index(names),
          do: assert({:ok, %{x: ^x}} = WindowPlacement.load(name))
    end

    test "a placement is forgotten by its name, and only that one" do
      for name <- [{:note, 7}, {:note, 8}], do: :ok = WindowPlacement.save(name, @window)
      assert WindowPlacement.forget({:note, 7}) == :ok
      assert WindowPlacement.load({:note, 7}) == :not_found
      assert WindowPlacement.load({:note, 8}) == {:ok, @window}
      assert WindowPlacement.forget({:note, 7}) == :ok
      assert_raise ArgumentError, fn -> WindowPlacement.forget(nil) end
    end

    test "a name is kept under the same key in every run, and can't be read from it" do
      :ok = WindowPlacement.save({:note, 7}, @window)

      assert %{x: 1540} =
               Settings.get(
                 "hob.window_placement.term:111a14c2bfd4792032b96ade328e6f70e13033aa8744885fab8b6efb9f644ab7"
               )
    end

    test "what names no window, or another thing after a restart, raises and isn't quoted" do
      secret = "secret"

      for name <- [
            "",
            nil,
            :self,
            1,
            {secret, self()},
            %{secret => [make_ref()]},
            [secret | fn -> secret end]
          ],
          call <- [&WindowPlacement.load/1, &WindowPlacement.save(&1, @window)] do
        error = assert_raise ArgumentError, fn -> call.(name) end
        refute error.message =~ secret
      end
    end

    property "a placement saved is loaded as it was" do
      check all(
              displays <- StorageGenerators.displays(),
              name <- StorageGenerators.name(),
              placement <- StorageGenerators.placement(displays)
            ) do
        assert WindowPlacement.save(name, placement) == :ok
        assert WindowPlacement.load(name) == {:ok, placement}
      end
    end
  end

  property "a restored window's title bar can be grabbed on the display it says it is on" do
    check all(
            displays <- StorageGenerators.displays(),
            placement <- StorageGenerators.placement(displays)
          ) do
      restored = WindowPlacement.restore(placement, displays)
      display = restored.display
      assert display in displays

      # Of the title bar, 32 high, what is on the display.
      left = max(restored.x, display.x)
      right = min(restored.x + restored.width, display.x + display.width)
      bottom = min(restored.y + min(restored.height, 32), display.y + display.height)

      assert restored.y >= display.y
      assert bottom - restored.y == min(32, min(placement.height, display.height))
      assert right - left >= min(200, min(placement.width, display.width))
      assert restored.width == min(placement.width, display.width)
      assert restored.height == min(placement.height, display.height)
      assert restored.maximized == placement.maximized
    end
  end

  property "restoring twice is the same as once, and the displays' order doesn't matter" do
    check all(
            displays <- StorageGenerators.displays(),
            placement <- StorageGenerators.placement(displays),
            shuffled <- shuffle(displays)
          ) do
      restored = WindowPlacement.restore(placement, displays)
      assert WindowPlacement.restore(restored, displays) == restored

      if Enum.any?(displays, & &1.primary),
        do: assert(WindowPlacement.restore(placement, shuffled) == restored)
    end
  end
end
