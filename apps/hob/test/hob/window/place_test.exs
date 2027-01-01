defmodule Hob.Window.PlaceTest do
  # The settings process and the stand-in for the native side have names.
  use ExUnit.Case, async: false

  alias Hob.Settings
  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.WindowPlacement
  alias Hob.Windows

  @moduletag :capture_log

  @screen %{id: "screen", x: 0, y: 0, width: 1600, height: 900, primary: true}
  @at %WindowPlacement{x: 300, y: 200, width: 640, height: 480, display: @screen}

  setup do
    name = "place test #{System.unique_integer([:positive])}"
    on_exit(fn -> Settings.delete("hob.window_placement." <> name) end)
    start_supervised!({Fake, subscriber: self()})
    :ok = Fake.set_displays([@screen])
    %{windows: start_supervised!({Windows, native: Fake}), name: name}
  end

  defp open(windows, options) do
    {:ok, id, pid} = Windows.open(windows, :main, Scripted, %{}, options)
    {id, pid, Fake.windows()[id].options}
  end

  test "a window opens where it was when it closed, though that wasn't saved yet", context do
    %{windows: windows, name: name} = context
    {id, _pid, options} = open(windows, remember: name, size: {100, 100})
    assert %{place: nil, size: {100, 100}} = options
    refute is_map_key(options, :remember)

    Fake.push(id, {:window, :place, %{@at | x: 1}})
    Fake.push(id, {:window, :place, @at})
    :ok = Windows.close(windows, :main)

    {_id, _pid, options} = open(windows, remember: name)
    assert options.place == @at
  end

  test "the last place is saved a second after the first change, also if none follows", context do
    %{windows: windows, name: name} = context
    {id, pid, _options} = open(windows, remember: name)
    Fake.push(id, {:window, :place, @at})
    assert [%{status: :ok}] = Windows.list(windows)
    assert WindowPlacement.load(name) == :not_found

    send(pid, :hob_save_place)
    assert [%{status: :ok}] = Windows.list(windows)
    assert WindowPlacement.load(name) == {:ok, @at}

    Fake.push(id, {:window, :place, %{@at | x: 5}})
    assert [%{status: :ok}] = Windows.list(windows)
    assert_eventually(fn -> match?({:ok, %{x: 5}}, WindowPlacement.load(name)) end)
  end

  test "a place on a display that is gone is moved onto one there is", context do
    %{windows: windows, name: name} = context
    gone = %{id: "gone", x: 5000, y: 0, width: 800, height: 600}
    :ok = WindowPlacement.save(name, %{@at | x: 5100, y: 50, display: gone})
    {_id, _pid, options} = open(windows, remember: name)
    assert %{x: 960, y: 50, width: 640, height: 480, display: @screen} = options.place
  end

  test "without a word about the displays the window still opens where it was", context do
    %{windows: windows, name: name} = context
    :ok = WindowPlacement.save(name, @at)
    :ok = Fake.set_displays({:error, :broken})
    assert {_id, _pid, %{place: @at}} = open(windows, remember: name)
  end

  test "a window that isn't to be remembered opens at its place, and nothing is saved", context do
    %{windows: windows} = context
    {id, _pid, options} = open(windows, place: @at)
    assert options.place == @at
    Fake.push(id, {:window, :place, %{@at | x: 9}})
    assert [%{status: :ok}] = Windows.list(windows)
    assert Enum.filter(Map.keys(Settings.all()), &(&1 =~ "place test")) == []
  end

  defp assert_eventually(condition, tries \\ 200) do
    cond do
      condition.() -> :ok
      tries == 0 -> flunk("it never happened")
      true -> Process.sleep(20) && assert_eventually(condition, tries - 1)
    end
  end
end
