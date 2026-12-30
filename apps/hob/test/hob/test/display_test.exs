defmodule Hob.Test.DisplayTest do
  use ExUnit.Case, async: true

  test "advertises no renderer enhancements" do
    display = start_supervised!({Hob.Test.Display, []})
    assert {:ok, []} = Hob.Display.Support.presentation_capabilities(Hob.Test.Display, display)
  end

  test "records synchronized snapshots chronologically" do
    display = start_supervised!({Hob.Test.Display, []})
    first = %Hob.Snapshot{windows: [], resources: %{}}
    second = %Hob.Snapshot{windows: [%{id: 1}], resources: %{}}

    assert :ok = Hob.Test.Display.sync(display, first)
    assert :ok = Hob.Test.Display.sync(display, second)
    assert [^first, ^second] = Hob.Test.Display.snapshots(display)
    assert ^second = Hob.Test.Display.latest_snapshot(display)
  end
end
