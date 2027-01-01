defmodule Hob.Test.NamesTest do
  # How a test names an element, and what it is told if it names it another way.
  use Hob.Test, async: true
  use ExUnitProperties

  alias Hob.Socket

  defmodule Tasks do
    @moduledoc false
    use Hob.Window

    alias Hob.UI

    @impl Hob.Window
    def mount(args, _session, socket) do
      defaults = %{draft: "", tasks: ["Buy milk", "Call Ada"], asking: false, clicked: nil}
      {:ok, Socket.assign(socket, Map.merge(defaults, args))}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div>
        <UI.input id="new-task" label="Task" value={@draft} on_change={:draft} on_submit={:add} />
        <UI.button id="add" label="Add" on_click={:add} />
        <UI.button id="add-all" label="Add  all" on_click={:add_all} />
        <UI.button id="off" label="Undo" disabled on_click={:undo} />
        <text id="open-count">{length(@tasks)} open</text>
        <div id="tasks">
          <div :for={{task, n} <- Enum.with_index(@tasks, 1)} id={"task-#{n}"} on_click={{:select, n}}>
            <text>{task}</text>
            <button id={"delete-#{n}"} on_click={{:delete, n}}>Delete</button>
          </div>
        </div>
        <UI.Overlay.dialog id="ask" title="Sure?" open={@asking} on_change={:asking}>
          <:trigger>Ask</:trigger>
          <:content><text id="warning">All tasks are lost</text>
          <UI.button id="yes" label="Delete all" on_click={:delete_all} /></:content>
        </UI.Overlay.dialog>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:change, name, value}, socket),
      do: {:noreply, Socket.assign(socket, name, value)}

    def handle_info({:submit, :add, text}, socket),
      do: {:noreply, Socket.update(socket, :tasks, &(&1 ++ [text]))}

    def handle_info({:click, tag, %{modifiers: modifiers}}, socket),
      do: {:noreply, Socket.assign(socket, :clicked, {tag, modifiers})}
  end

  defp clicked(window), do: assigns(window).clicked

  defp message(fun), do: Exception.message(assert_raise(ArgumentError, fun))

  describe "find!/2, find/2, all/2 and path/2" do
    test "take a window, or its tree" do
      window = open_window!(Tasks)

      for source <- [window, tree(window)] do
        assert find!(source, id: "add").attrs.label == "Add"
        assert find(source, id: "add") == find!(source, id: "add")
        assert length(all(source, type: :button)) == 2
        assert [%{type: :div}, %{attrs: %{id: "add"}}] = path(source, id: "add")
        assert find(source, id: "nope") == nil
        assert all(source, id: "nope") == []
        assert path(source, id: "nope") == nil
      end

      assert message(fn -> find(:window, id: "add") end) =~
               "in a window or a tree, not in :window"
    end

    test "text: is a part of what an element says, and the innermost is meant" do
      window = open_window!(Tasks)
      assert %{type: :text} = find!(window, text: "milk")
      assert %{attrs: %{id: "task-1"}} = find!(window, type: :div, text: "milk")
      assert %{attrs: %{id: "tasks"}} = find!(window, id: "tasks", text: "Buy milk")
      assert %{attrs: %{id: "new-task"}} = find!(window, text: "Task")
      assert %{attrs: %{id: "add"}} = find!(window, text: ~r/^Add$/)
      assert %{attrs: %{id: "add-all"}} = find!(window, text: "Add all")
      assert Enum.map(all(window, text: "Delete"), & &1.attrs.id) == ["delete-1", "delete-2"]
      assert [_root, _tasks, %{attrs: %{id: "task-2"}}, _text] = path(window, text: "Call Ada")
    end

    test "find!/2 says which there are, and which come near" do
      window = open_window!(Tasks)

      assert message(fn -> find!(window, text: "Delete") end) == """
             2 elements have text: "Delete"; say which:
                 id: "delete-1", type: :button, text: "Delete"
                 id: "delete-2", type: :button, text: "Delete"\
             """

      assert message(fn -> find!(window, id: "new-tsak") end) =~
               ~s|no element has id: "new-tsak"; the nearest there are:\n    | <>
                 ~s|id: "new-task", type: :ui_input, text: "Task"\n|

      assert message(fn -> find!(window, text: "call ada") end) =~
               ~s|the nearest there are:\n    type: :text, text: "Call Ada"\n|

      assert message(fn -> find!(%Hob.Element{type: :div}, id: "x") end) =~
               "none has an id or a text"
    end

    test "what isn't a name says how one is written" do
      window = open_window!(Tasks)

      for look <- [&find!/2, &find/2, &all/2, &path/2, &text/2, &has_element?/2] do
        assert message(fn -> look.(window, "#add") end) =~ ~s|write id: "add"|
        assert message(fn -> look.(window, "div #new-task.big") end) =~ ~s|write id: "new-task"|
        assert message(fn -> look.(window, ".task") end) =~ ~s|by its id, its text or its type|
        assert message(fn -> look.(window, :add) end) =~ "named by keywords"
        assert message(fn -> look.(window, text: " ") end) =~ "a string with words in it"
      end
    end
  end

  test "text/2 is what one element says, and has_element?/2 whether it is on the screen" do
    window = open_window!(Tasks)
    assert text(window, id: "open-count") == "2 open"
    assert text(window, id: "task-1") == "Buy milk Delete"

    assert has_element?(window, id: "open-count", text: "2 open")
    refute has_element?(window, id: "open-count", text: "3 open")
    assert has_element?(window, type: :ui_button, disabled: true)
  end

  test "what is in a closed dialog says nothing, and isn't on the screen" do
    window = open_window!(Tasks)
    assert find(window, id: "warning")
    refute has_element?(window, id: "warning")
    refute has_element?(window, text: "lost")
    assert find(window, text: "lost") == nil
    assert text(window, id: "warning") == ""

    change(window, [id: "ask"], true)
    assert has_element?(window, id: "warning", text: "lost")
    assert text(window, id: "warning") == "All tasks are lost"
  end

  describe "click/3, change/3 and submit/3" do
    test "take the names of find!/2, of what has the event" do
      window = open_window!(Tasks)
      assert window |> click(id: "add") |> clicked() == {:add, []}
      assert window |> click(text: "Add all") |> clicked() == {:add_all, []}
      # The text itself has no on_click. The row it is in has.
      assert window |> click(text: "Buy milk") |> clicked() == {{:select, 1}, []}
      # The row says "Delete" too, and isn't meant.
      assert window |> click(id: "delete-2", text: "Delete") |> clicked() == {{:delete, 2}, []}

      assert window |> click([id: "add"], modifiers: [:shift]) |> clicked() == {:add, [:shift]}
      assert window |> click(id: "add", modifiers: [:ctrl]) |> clicked() == {:add, [:ctrl]}

      assert window |> change([id: "new-task"], "Rest") |> assigns() |> Map.get(:draft) == "Rest"
      assert window |> change([text: "Task"], "Eat") |> assigns() |> Map.get(:draft) == "Eat"
      assert window |> submit([id: "new-task"], "Eat") |> has_element?(text: "Eat")

      assert window |> dispatch({:change, [id: "new-task"], "So"}) |> assigns() |> Map.get(:draft) ==
               "So"
    end

    test "say which there are if several are meant" do
      window = open_window!(Tasks)

      assert message(fn -> click(window, text: "Delete") end) == """
             2 elements in window :main have text: "Delete" and on_click; say which:
                 id: "delete-1", type: :button, text: "Delete"
                 id: "delete-2", type: :button, text: "Delete"\
             """

      # The one in the closed dialog isn't counted.
      window = open_window!(Tasks, %{tasks: ["One"]})
      assert window |> click(text: "Delete") |> clicked() == {{:delete, 1}, []}
    end

    test "say what comes near if nothing is meant" do
      window = open_window!(Tasks)

      assert message(fn -> click(window, id: "ad") end) =~
               ~s|nothing in window :main has id: "ad" and on_click; the nearest with on_click:\n| <>
                 ~s|    id: "add", type: :ui_button, text: "Add"\n|

      assert message(fn -> click(window, id: "new-task") end) =~
               ~s|has id: "new-task" and on_click (ui_input "new-task" has no on_click); the|
    end

    test "say why it can't be done" do
      window = open_window!(Tasks)

      assert message(fn -> click(window, id: "off") end) =~
               ~s|has id: "off" in window :main is disabled|

      assert message(fn -> click(window, id: "yes") end) =~ ~s|the ui_dialog "ask" is closed|
    end

    test "say what a string that isn't a tag may mean" do
      window = open_window!(Tasks)
      assert message(fn -> click(window, "#add") end) =~ ~s|there is: :add, :add_all|
      assert message(fn -> click(window, "#add") end) =~ ~s|no CSS selectors: write id: "add"|
      assert message(fn -> click(window, ".add") end) =~ "by its id, its text or its type"
      assert message(fn -> click(window, "add") end) =~ ~s|with that id write id: "add"|
      assert message(fn -> click(window, "Add") end) =~ ~s|with that text write text: "Add"|
      assert message(fn -> change(window, "#new-task", "x") end) =~ ~s|write id: "new-task"|
      assert message(fn -> submit(window, "new-task", "x") end) =~ ~s|write id: "new-task"|

      assert message(fn -> click(window, "button", text: "Add") end) =~
               ~s|click(window, text: "Add")|
    end
  end

  describe "a word of another library" do
    test "says hob's" do
      window = open_window!(Tasks)

      for {call, word} <- [
            {fn -> render(window) end, "text(window)"},
            {fn -> render(window, %{}) end, "text(window)"},
            {fn -> type(window, "x") end, "change(window, [id:"},
            {fn -> type(window, "#new-task", "x") end, "change(window, [id:"},
            {fn -> fill_in(window, "Task", with: "x") end, "change(window, [id:"},
            {fn -> open_window(Tasks) end, "open_window!(MyApp.Main)"},
            {fn -> live(:conn, "/") end, "open_window!(MyApp.Main)"},
            {fn -> element(window, "#add") end, "click(window, id:"},
            {fn -> render_click(window) end, "click(window, id:"},
            {fn -> render_submit(window, %{}) end, "submit(window, [id:"},
            {fn -> render_keydown(window, %{}) end, "press_shortcut(window"},
            {fn -> render_async(window) end, "await_async(window)"},
            {fn -> has_element?(window, "#add", "Add") end, "has_element?(window, id:"},
            {fn -> assert_text(window, "Add") end, ~s|text(window) =~|}
          ] do
        assert message(call) =~ word
      end
    end

    test "each has an answer of its own" do
      for {name, arity} <- Hob.Test.OtherWords.names() do
        said = message(fn -> apply(Hob.Test, name, List.duplicate(nil, arity)) end)
        assert said =~ "#{name}/#{arity} isn't a helper for a Hob.Window. Write: "
      end
    end
  end

  property "text: finds an element by any part of what it says, and no element around it" do
    check all(
            words <- list_of(string(:alphanumeric, min_length: 1), min_length: 1, max_length: 4),
            depth <- integer(0..4),
            count <- integer(1..length(words)),
            from <- integer(0..(length(words) - count))
          ) do
      said = %Hob.Element{type: :text, attrs: [id: "it"], children: [Enum.join(words, " \n ")]}

      tree =
        Enum.reduce(0..depth, said, fn n, inner ->
          %Hob.Element{type: :div, attrs: [id: "around-#{n}"], children: ["#", inner]}
        end)

      part = words |> Enum.slice(from, count) |> Enum.join(" ")
      assert all(tree, text: part) == [said]
      assert tree |> path(text: part) |> length() == depth + 2
      assert text(tree, id: "it") == Enum.join(words, " ")
    end
  end
end

defmodule Hob.Test.OwnWordsTest.Helpers do
  @moduledoc false
  def fill_in(window, name, value), do: Hob.Test.change(window, [id: name], value)
end

defmodule Hob.Test.OwnWordsTest do
  use Hob.Test, async: true, except: [live: 2]

  import Hob.Test.OwnWordsTest.Helpers

  defp element(window, id), do: find!(window, id: id)
  defp type(window, id, text), do: change(window, [id: id], text)

  test "a test's own helper, or one it imports, has the name for itself" do
    window = open_window!(Hob.Test.NamesTest.Tasks)
    assert element(window, "add").attrs.label == "Add"
    assert window |> type("new-task", "Milk") |> assigns() |> Map.get(:draft) == "Milk"
    assert window |> fill_in("new-task", "Tea") |> assigns() |> Map.get(:draft) == "Tea"
    refute function_exported?(__MODULE__, :live, 2)
    assert function_exported?(__MODULE__, :live, 3)
  end
end
