defmodule Hob.Windows.PlaceE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.Settings
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.Shows
  alias Hob.WindowPlacement
  alias Hob.Windows

  @tree %Hob.Element{type: :div, attrs: [id: "all", class: "w-full h-full bg-white"]}

  defp shows(windows, name, options) do
    args = %{test: self(), tree: @tree}
    options = [title: "#{name}", size: {400, 300}] ++ options
    {:ok, id, pid} = Windows.open(windows, name, Shows, args, options)
    {id, pid}
  end

  # What a window was told last of one kind, once nothing more comes.
  defp last_told(pid, what, last \\ nil) do
    receive do
      {:told, ^pid, {:window, ^what, value}} -> last_told(pid, what, value)
    after
      500 -> last
    end
  end

  defp remembered do
    name = "e2e #{System.unique_integer([:positive])}"
    on_exit(fn -> Settings.delete("hob.window_placement." <> name) end)
    name
  end

  # Xvfb has no window manager, so the frame is the contents.
  defp on_screen(title) do
    %{frame: frame} = Linux.window_info!(Linux.window_id!(title))
    {frame.x, frame.y, frame.width, frame.height}
  end

  defp place(placement),
    do: List.to_tuple(for key <- [:x, :y, :width, :height], do: round(Map.fetch!(placement, key)))

  @tag x11()
  test "each process of a window is told how the window is, and of every change", %{
    windows: windows
  } do
    {_id, pid} = shows(windows, :told, [])
    assert_receive {:told, ^pid, {:window, :appearance, first}}, 5_000
    assert first in [:light, :dark]
    assert_receive {:told, ^pid, {:window, :state, state}}, 5_000
    assert %{minimized: false, maximized: false, fullscreen: false, scale: 1.0} = state
    assert %WindowPlacement{maximized: false} = at = last_told(pid, :place)
    assert place(at) == on_screen("told")

    {:ok, [display]} = GPUI.displays()
    assert %{id: id, x: +0.0, y: +0.0, primary: true} = display
    assert at.display == display and is_binary(id)

    window = Linux.window_id!("told")
    Linux.move_window!(window, 130, 70)
    Linux.resize!(window, 510, 290)
    assert place(last_told(pid, :place)) == {130, 70, 510, 290}
    assert on_screen("told") == {130, 70, 510, 290}

    # The desktop's own setting may come a moment after the window.
    appearance = last_told(pid, :appearance, first)
    Process.exit(pid, :kill)
    assert_receive {:told, next, {:window, :appearance, ^appearance}} when next != pid, 5_000
    assert_receive {:told, ^next, {:window, :state, ^state}}, 5_000
    assert place(last_told(next, :place)) == {130, 70, 510, 290}
  end

  test "a window hears that the system went dark, once for each change", %{windows: windows} do
    {id, pid} = shows(windows, :dark, [])
    now = last_told(pid, :appearance)
    other = if now == :dark, do: :light, else: :dark
    runtime = await_drawn(id)
    on_exit(fn -> Backend.appearance(runtime, "system") end)

    for mode <- [other, now] do
      {:ok, _appearance} = Backend.appearance(runtime, "#{mode}")
      assert_receive {:told, ^pid, {:window, :appearance, ^mode}}, 5_000
      assert last_told(pid, :appearance) == nil
    end
  end

  @tag x11()
  test "a remembered window comes back where it was, again and again", %{windows: windows} do
    name = remembered()
    {_id, pid} = shows(windows, :first, remember: name)
    window = Linux.window_id!("first")
    Linux.move_window!(window, 210, 90)
    Linux.resize!(window, 450, 320)
    assert place(last_told(pid, :place)) == {210, 90, 450, 320}
    :ok = Windows.close(windows, :first)

    for title <- [:second, :third, :fourth] do
      {_id, pid} = shows(windows, title, remember: name)
      assert place(last_told(pid, :place)) == {210, 90, 450, 320}
      assert on_screen("#{title}") == {210, 90, 450, 320}
      :ok = Windows.close(windows, title)
    end
  end

  @tag x11()
  test "one whose display is gone opens on the screen", %{windows: windows} do
    gone = %{id: "gone", x: 9_000, y: 0, width: 800, height: 600}
    placement = %WindowPlacement{x: 9_100, y: 80, width: 400, height: 300, display: gone}
    {_id, _pid} = shows(windows, :moved, place: placement)
    # As it was asked for: only `:remember` looks at the displays.
    assert {9_100, 80, 400, 300} = on_screen("moved")

    name = remembered()
    :ok = WindowPlacement.save(name, placement)
    {_id, pid} = shows(windows, :back, remember: name)
    {:ok, [display]} = GPUI.displays()
    assert place(last_told(pid, :place)) == {round(display.width) - 400, 80, 400, 300}
  end
end
