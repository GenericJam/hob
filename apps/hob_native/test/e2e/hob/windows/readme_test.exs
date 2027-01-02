defmodule Hob.Windows.ReadmeE2ETest do
  use ExUnit.Case, async: false

  import Hob.TestSupport.Desktop.WindowCase, only: [click_at: 4, element: 2, eventually: 1]

  alias Hob.Maintainer.Readme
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

    # As the system knows it. A VM has one identity, so no other test here sets one. macOS has it from
    # the app's bundle, and there is none here.
    app_id = if match?({:unix, :darwin}, :os.type()), do: nil, else: "com.example.counter"
    assert [%{app_id: ^app_id}] = Hob.Inspector.windows(windows)

    click(id, "more")
    assert eventually(fn -> match?([%{assigns: %{count: 1}}], Windows.list(windows)) end)
    click(id, "less")
    click(id, "less")
    assert eventually(fn -> match?([%{assigns: %{count: -1}}], Windows.list(windows)) end)
  end

  defp click(id, element) do
    %{x: x, y: y, width: width, height: height} = element(id, element)
    click_at(id, x + width / 2, y + height / 2, [])
  end
end
