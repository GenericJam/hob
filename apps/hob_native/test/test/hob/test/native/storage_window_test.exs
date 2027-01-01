defmodule Hob.Test.Native.StorageWindowTest do
  # The window that `Hob.Storage` opens for a problem with the data, as it is drawn: what a screen
  # reader finds, and the way through it by keyboard. The test stands in for `Hob.Storage`.
  use Hob.Test, native: [size: {600, 420}]

  alias Hob.Storage.Problem
  alias Hob.Storage.Window

  defp problem(opts \\ []) do
    facts = %{
      database: "/home/ada/.local/share/notes/app.db",
      file: "/home/ada/.local/share/notes/app.db",
      backups: "/home/ada/.local/share/notes/backups",
      copy: Keyword.get(opts, :copy),
      room: 1
    }

    Problem.new(Keyword.get(opts, :kind, :damaged), "file is not a database", facts)
  end

  defp open(ui, problem),
    do: open_window!(ui, Window, %{storage: self(), problem: problem})

  defp told(window, ui, news) do
    send_view(window, {:hob_storage, Map.merge(%{doing: false, step: nil, failed: false}, news)})
    settle(ui)
  end

  test "a screen reader finds the title, the text and each choice by its name", %{ui: ui} do
    open(ui, problem())
    tree = aria_snapshot(ui)
    assert tree =~ "Your data can't be read"
    assert tree =~ "/home/ada/.local/share/notes/backups"
    assert tree =~ ~s(- button "Start with no data")
    assert tree =~ ~s(- button "Try again")
    assert tree =~ ~s(- button "Copy the details")
  end

  test "the keyboard is enough: Tab to a choice, and Space or Enter", %{ui: ui} do
    problem = problem()
    open(ui, problem)
    press(ui, "tab")
    press(ui, "space")
    assert_receive {:"$gen_cast", {:choose, ^problem, :start_empty}}
    press(ui, "tab")
    press(ui, "enter")
    assert_receive {:"$gen_cast", {:choose, ^problem, :retry}}
  end

  test "while a choice runs there is none to click, and the words say so", %{ui: ui} do
    problem = problem()
    window = open(ui, problem)
    told(window, ui, %{problem: problem, doing: true})
    tree = aria_snapshot(ui)
    assert tree =~ "Working on it. This can take a while."
    refute tree =~ ~s(button "Try again")
    told(window, ui, %{problem: problem, failed: true})
    tree = aria_snapshot(ui)
    assert tree =~ "That didn't work. Try again."
    assert tree =~ ~s(button "Try again")
  end

  test "the details can be copied, also if they aren't text", %{ui: ui} do
    open(ui, %{problem() | detail: "not" <> <<255>> <> "text"})
    click(ui, "copy")
    settle(ui)
    assert aria_snapshot(ui) =~ ~s(button "Copied")
  end

  test "an update says how far it is, if there is more than one step", %{ui: ui} do
    update = problem(kind: :updating)
    window = open(ui, update)
    tree = aria_snapshot(ui)
    assert tree =~ "Your data is being updated"
    refute tree =~ "button"
    told(window, ui, %{problem: update, doing: true, step: {1, 1}})
    refute aria_snapshot(ui) =~ "Step"
    told(window, ui, %{problem: update, doing: true, step: {2, 5}})
    assert aria_snapshot(ui) =~ "Step 2 of 5"
  end

  test "the button to copy has the app's words", %{ui: ui} do
    problem = problem()
    words = Map.merge(problem.words, %{copy: "Kopieren", copied: "Kopiert"})
    open(ui, %{problem | words: words})
    assert aria_snapshot(ui) =~ ~s(button "Kopieren")
    click(ui, "copy")
    settle(ui)
    assert aria_snapshot(ui) =~ ~s(button "Kopiert")
  end

  test "without the controls in the library it opens too, with no button to copy", %{ui: ui} do
    before = Application.get_env(:hob_native, Hob.Native, [])
    on_exit(fn -> Application.put_env(:hob_native, Hob.Native, before) end)
    Application.put_env(:hob_native, Hob.Native, Keyword.put(before, :host, :vanilla))
    open(ui, problem())
    tree = aria_snapshot(ui)
    assert tree =~ ~s(- button "Try again")
    refute tree =~ "Copy the details"
  end
end
