defmodule Hob.ReadmeTest do
  use ExUnit.Case, async: false

  alias Hob.Event.Tag
  alias Hob.Maintainer.Readme
  alias Hob.TestSupport.FakeNative
  alias Hob.Windows

  @root Path.expand("../../../../..", __DIR__)
  @readme Path.join(@root, "apps/hob/README.md")
  @guide Path.join(@root, "apps/hob/guides/getting-started/first-application.md")

  setup do
    start_supervised!(FakeNative)
    :ok
  end

  # The text a new user copies, all of it but the screen. `mix hob.test.precompiled` makes a project of
  # it, and `Hob.Native.ReadmeE2ETest` clicks it on a real screen.
  test "the README's first window counts its buttons' clicks" do
    [_deps, window, application] = Readme.first_window(File.read!(@readme))
    windows = start_app!([window, application], @readme, "Counter")

    assert text(windows) == ["Count: 0"]
    click(windows, "more")
    click(windows, "more")
    assert text(windows) == ["Count: 2"]
    for _click <- 1..3, do: click(windows, "less")
    assert text(windows) == ["Count: -1"]
  end

  test "the first guide's window keeps a list of tasks" do
    blocks = Readme.elixir_blocks(File.read!(@guide), "A window")
    windows = start_app!(blocks, @guide, "Todo")

    assert text(windows) == ["Nothing to do"]
    assert element(windows, "add").attrs.disabled

    for task <- ["Buy milk", "Water the plants"] do
      change(windows, "draft", task)
      click(windows, "add")
      assert element(windows, "draft").attrs.value == ""
    end

    change(windows, "done-1", true)
    assert element(windows, "done-1").attrs.checked
    refute element(windows, "done-2").attrs.checked
    assert element(windows, "done-2").attrs.label == "Water the plants"
    assert text(windows) == ["1 of 2 done"]

    click(windows, "delete-1")
    assert text(windows) == ["0 of 1 done"]
  end

  test "the window that shows where hob is going saves its note" do
    [window] = Readme.elixir_blocks(File.read!(Path.join(@root, "README.md")), "A window")
    compile!(["defmodule Notes do\n  def save!(note), do: note\nend", window], "README.md")

    windows = start_supervised!({Windows, native: FakeNative})
    args = %{note: %{title: "Shopping", body: ""}}
    {:ok, _id, _pid} = Windows.open(windows, :main, Notes.EditorWindow, args)

    assert element(windows, "save").attrs.disabled
    change(windows, "body", "Milk")
    refute element(windows, "save").attrs.disabled
    click(windows, "save")
    assert element(windows, "save").attrs.disabled
    assert element(windows, "body").attrs.value == "Milk"
  end

  # The application as it is written, `Application.start/2` included, with the screen of the tests.
  defp start_app!(blocks, file, name) do
    assert Enum.count(blocks, &(&1 =~ "native: Hob.Native.GPUI")) == 1

    blocks
    |> Enum.map(&String.replace(&1, "Hob.Native.GPUI", "Hob.TestSupport.FakeNative"))
    |> compile!(file)

    start = {Module.concat(name, "Application"), :start, [:normal, []]}
    start_supervised!(%{id: name, start: start, type: :supervisor})
    Module.concat(name, "Windows")
  end

  defp compile!(blocks, file) do
    {_modules, diagnostics} =
      Code.with_diagnostics(fn -> Enum.map(blocks, &Code.compile_string(&1, file)) end)

    assert diagnostics == []
  end

  defp click(windows, id),
    do: FakeNative.click(window(windows).id, tag(element(windows, id), :"phx-click"))

  defp change(windows, id, value) do
    tag = tag(element(windows, id), :"phx-change")
    FakeNative.push(window(windows).id, {:change, tag, value})
  end

  defp tag(element, event), do: element.attrs |> Map.fetch!(event) |> Tag.decode()

  defp element(windows, id),
    do: Enum.find(elements(window(windows).tree), &(&1.attrs[:id] == id)) || flunk("no #{id}")

  # The words in the window that aren't on a control.
  defp text(windows) do
    for %{type: :text, children: words} <- elements(window(windows).tree), do: Enum.join(words)
  end

  defp window(windows) do
    [window] = Windows.list(windows)
    window
  end

  defp elements(%{children: children} = element),
    do: [element | Enum.flat_map(children, &elements/1)]

  defp elements(_text), do: []
end
