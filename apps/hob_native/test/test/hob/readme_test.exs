defmodule Hob.ReadmeTest do
  use Hob.Test, async: true

  @readme Path.expand("../../../../hob/README.md", __DIR__)

  # The text a new user copies. `mix hob.test.precompiled --host gpui_component` makes a project of it.
  test "the README's first window counts its button's clicks" do
    assert [_deps, app, children] = Hob.Maintainer.Readme.first_window(File.read!(@readme))
    assert children =~ "[CounterApp]"

    Code.compile_string(app, @readme)
    runtime = start_runtime!(CounterApp)

    assert %{count: 0} = assigns(runtime)
    click(runtime, "increment")
    assert %{count: 1} = assigns(runtime)
  end
end
