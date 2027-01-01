defmodule Hob.Windows.ReadmeE2ETest do
  use ExUnit.Case, async: false

  alias Hob.Maintainer.Readme
  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.Windows

  @moduletag :e2e

  @readme Path.expand("../../../../../hob/README.md", __DIR__)

  # As it stands in the README. `Hob.ReadmeTest` does more, without a screen.
  test "the README's first window counts a click on the screen" do
    [_deps, window, windows, application] = Readme.first_window(File.read!(@readme))
    Enum.each([window, windows, application], &Code.compile_string(&1, @readme))
    app = Module.concat(["Counter.Application"])
    start_supervised!(%{id: :app, start: {app, :start, [:normal, []]}, type: :supervisor})
    windows = Module.concat(["Counter.Windows"])

    assert [%{id: id, assigns: %{count: 0}}] = Windows.list(windows)
    click(id, "more")
    assert eventually(fn -> match?([%{assigns: %{count: 1}}], Windows.list(windows)) end)
    click(id, "less")
    click(id, "less")
    assert eventually(fn -> match?([%{assigns: %{count: -1}}], Windows.list(windows)) end)
  end

  defp click(id, element) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
    # The first question only makes the frames after it say where things are.
    assert eventually(fn -> place(runtime, id, element) != nil end)
    %{x: x, y: y, width: width, height: height} = place(runtime, id, element)
    at = [x + width / 2, y + height / 2, 0.0, 0.0, 1.0]

    for kind <- ["down", "up"],
        do: {:ok, _ok} = Backend.inject_input(runtime, id, [kind, "left", ""], at, [])
  end

  defp place(runtime, id, element) do
    {:ok, layout} = Backend.inspect_layout(runtime, id)
    Enum.find(layout.elements, &(&1.id == element))
  end

  defp eventually(condition, tries \\ 200) do
    cond do
      condition.() -> true
      tries == 0 -> false
      true -> Process.sleep(25) && eventually(condition, tries - 1)
    end
  end
end
