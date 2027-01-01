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
               "in a window or a tree, not in "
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
        assert message(fn -> look.(window, []) end) =~ "which element?"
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
               ~s|(typing in the ui_input "new-task" sends on_change, and no on_click. Write change(window, :draft, …)); the|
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
        said = message(fn -> apply(Hob.Test.OtherWords, name, List.duplicate(nil, arity)) end)
        assert said =~ "#{name}/#{arity} isn't a helper for a Hob.Window. Write: "
      end
    end
  end

  defmodule Controls do
    @moduledoc false
    use Hob.Window

    alias Hob.UI

    @impl Hob.Window
    def mount(args, _session, socket),
      do: {:ok, Socket.assign(socket, Map.merge(%{both: true, rows: 0, heard: nil}, args))}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="all">
        <text id="status" class="text-red-500">Saved</text>
        <button :if={@both} on_click={:save}>Save</button>
        <button on_click={:save_as}>Save as</button>
        <div id="row" on_click={:row}>
          <UI.checkbox id="done" label="Buy milk" checked={false} on_change={:done} />
          <text>Today</text>
        </div>
        <UI.input id="name" label="Name" value="Ada" placeholder="Who" on_change={:name} />
        <UI.tabs id="tabs" value="a" options={[{"First", "a"}, {"Second", "b"}]} on_change={:tab} />
        <UI.select id="colour" label="Colour" value="red" options={[{"Red", "red"}, {"Blue", "blue"}]} on_change={:col} />
        <UI.virtual_list id="list" label="Notes" item_height={20} selected={2} on_change={:pick}>
          <UI.virtual_list_item :for={n <- 1..3} id={n}><text>Note {n}</text></UI.virtual_list_item>
        </UI.virtual_list>
        <div class="group"><button id="gone" class="invisible group-hover:visible" on_click={:gone}>Remove</button></div>
        <button id="sort" on_click={[sort: :name]}>Sort</button>
        <button :for={n <- 1..@rows//1} id={"delete-#{n}"} on_click={{:delete, n}}>Delete</button>
        <UI.accordion id="parts" expanded={[]} on_change={:parts}>
          <UI.accordion_item id="part" title="Part"><button id="erase" on_click={:erase}>Erase</button></UI.accordion_item>
        </UI.accordion>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(event, socket), do: {:noreply, Socket.assign(socket, :heard, event)}
  end

  defmodule Alike do
    @moduledoc false
    use Hob.Window

    alias Hob.UI

    @impl Hob.Window
    def mount(args, _session, socket),
      do: {:ok, Socket.assign(socket, Map.merge(%{clicked: nil, button: true}, args))}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div>
        <UI.input id="search" label="Search" value="" on_change={:search} />
        <button :if={@button} id="go" on_click={:go}>Search</button>
        <UI.input id="task" label="Task" value="" on_change={:task} />
        <button id="add" on_click={:add}>Add Task</button>
        <div id="row" on_click={:row}><UI.checkbox id="milk" label="Milk" checked={false} on_change={:milk} /></div>
        <button id="milk-all" on_click={:milk_all}>Milk for all</button>
        <div on_click={:row}><UI.checkbox id="tea" label="Tea" checked={false} on_change={:tea} /></div>
        <button id="tea-button" on_click={:tea}>Tea</button>
        <button id="open" title="Open the file" on_click={:open}>Open</button>
        <button id="open-as" on_click={:open_as}>Open as</button>
        <button id="close" on_click={:close}>Close</button>
        <button id="shut" title="Close the file" on_click={:shut}>Close</button>
        <UI.accordion id="parts" expanded={["part"]} on_change={:parts}>
          <UI.accordion_item id="part" title="Part"><text>More</text></UI.accordion_item>
          <UI.accordion_item id="second" title="Part two"><text>Two</text></UI.accordion_item>
        </UI.accordion>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, tag, %{modifiers: modifiers}}, socket),
      do: {:noreply, Socket.assign(socket, :clicked, {tag, modifiers})}

    def handle_info(_event, socket), do: {:noreply, socket}
  end

  defmodule Drawn do
    @moduledoc false
    use Hob.Window

    alias Hob.UI

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div>
        <UI.code_viewer id="code" label="Code" item_height={20}>
          <UI.code_line id="line" text="def foo" />
        </UI.code_viewer>
        <UI.rich_text id="rich" label="Help" text="See the guide" runs={@runs} />
        <UI.Overlay.tooltip id="tip">
          <:trigger><text>Why</text></:trigger>
          <:content>Because</:content>
        </UI.Overlay.tooltip>
        <UI.split id="split" sizes={[100, 200]} on_change={:sizes}><text>A</text><text>B</text></UI.split>
        <div id="box" accessibility_role="checkbox" accessibility_label="Box" accessibility_checked={true} on_click={:box} />
      </div>
      """
    end
  end

  defp runs do
    [from, to] = for column <- [4, 13], do: Hob.Text.Position.new(0, column)
    [Hob.Text.RichRun.new(Hob.Text.Range.new(from, to), font_weight: :bold)]
  end

  test "text: is also a line of code and a rich text, and no tooltip" do
    window = open_window!(Drawn, %{runs: runs()})
    assert has_element?(window, text: "def foo")
    assert find!(window, type: :ui_code_line, text: "def foo").attrs.id == "line"
    assert text(window, id: "line") == "def foo"
    assert find!(window, text: "the guide").attrs.id == "rich"
    assert text(window) =~ "Help See the guide Why"
    refute has_element?(window, text: "Because")
  end

  test "an attribute is compared as the template has it, though the tree has it otherwise" do
    window = open_window!(Drawn, %{runs: runs()})
    assert has_element?(window, sizes: [100, 200])
    refute has_element?(window, sizes: [200, 100])

    for checked <- [true, "true"],
        do: assert(has_element?(window, accessibility_checked: checked))

    for checked <- [false, :mixed],
        do: refute(has_element?(window, accessibility_checked: checked))

    assert message(fn -> find(window, accessibility_checked: "yes") end) =~
             "true, false, or :mixed"

    view = %Hob.Element{type: :div, attrs: [accessibility_checked: true]}
    assert has_element?(view, accessibility_checked: true)
  end

  test "what an element in the tree has never raises" do
    for source <- [
          open_window!(Drawn, %{runs: runs()}),
          open_window!(Controls),
          open_window!(Tasks)
        ],
        %{type: type, attrs: attrs} <- Hob.Tree.walk(tree(source)),
        {name, value} <- attrs,
        name not in [:options, :text] do
      assert has_element?(source, [{:type, type}, {name, value}]) or
               find(source, [{:type, type}, {name, value}])
    end
  end

  describe "click/3 by a text that a control has too" do
    test "is for the element with on_click" do
      window = open_window!(Alike)
      assert window |> click(text: "Search") |> clicked() == {:go, []}
      assert window |> click(text: "Task") |> clicked() == {:add, []}
      assert window |> change([text: "Search"], "x") |> clicked() == {:add, []}
    end

    test "names change/3 if nothing else has it" do
      window = open_window!(Alike, %{button: false})
      assert message(fn -> click(window, text: "Search") end) =~ "change(window, :search, …)"
    end

    test "is for the control if that is in something clickable" do
      window = open_window!(Alike)
      # "Milk for all" only contains it.
      assert message(fn -> click(window, text: "Milk") end) =~ "change(window, :milk, true)"
      said = message(fn -> click(window, text: "Tea") end)
      assert said =~ ~s|have text: "Tea" and take a click; say which:|
      assert said =~ ~s|id: "tea", type: :ui_checkbox|
      assert said =~ ~s|id: "tea-button"|
      assert clicked(window) == nil
    end
  end

  describe "a name that no element can have" do
    test "raises everywhere, and doesn't pass as nothing found" do
      window = open_window!(Controls)

      for {selector, said} <- [
            {[txt: "Saved"], "no element has an attribute txt:"},
            {[id: "status", disabld: nil], "did you mean disabled:?"},
            {[id: :status], ~s|write id: "status", not :status|},
            {[id: nil], "a text or an integer"},
            {[type: "text"], "type: is an atom"},
            {[type: :ui_buton], "did you mean :ui_button?"},
            {[id: "status", class: "text-red-500"], "attrs.style"},
            {[type: :text, disabled: true], "a text has no disabled:"},
            {[disabled: "true"], "disabled: must be a boolean"},
            {[type: :ui_checkbox, checked: 1], "checked: must be a boolean"},
            {[options: [{"First", "a"}]], "isn't found by its options:"},
            {["phx-click": "save"], "it is that of a Hob.Window"},
            {[], "which element?"}
          ],
          look <- [&has_element?/2, &find/2, &find!/2, &all/2, &path/2, &text/2, &click/2] do
        # No tag, an empty list may be one.
        unless selector == [] and look == (&click/2),
          do: assert(message(fn -> look.(window, selector) end) =~ said)
      end

      view = %Hob.Element{type: :button, attrs: ["phx-click": "save"]}
      assert find(view, "phx-click": "save")
      assert message(fn -> find(view, on_click: "save") end) =~ "it is that of a Hob.View"
    end

    test "what an element can have is compared as the template has it" do
      window = open_window!(Controls)
      assert has_element?(window, selected: 2)
      assert has_element?(window, selected: "2")
      refute has_element?(window, selected: 3)
      assert has_element?(window, id: 2, type: :ui_virtual_list_item)
      assert has_element?(window, type: :ui_checkbox, checked: false)
      assert has_element?(window, type: :ui_select, disabled: false)
      refute has_element?(window, type: :ui_select, disabled: true)
      assert has_element?(window, id: "name", value: "Ada", placeholder: "Who")
      assert find!(window, on_change: :tab).type == :ui_tabs

      view = %Hob.Element{type: :text, attrs: [id: 7]}
      assert has_element?(view, id: 7) and has_element?(view, id: "7")
    end
  end

  test "a window is looked through as its tree is, also by Hob.Tree itself" do
    window = open_window!(Controls)
    assert Hob.Tree.find(window, id: "status")
    assert [_all, _status] = Hob.Tree.path(window, id: "status")

    assert message(fn -> Hob.Tree.find(nil, id: "status") end) =~
             "in a window or a tree, not in "
  end

  describe "text: is what is on the screen" do
    test "with the labels of tabs and of the chosen option, and without what a field holds" do
      window = open_window!(Controls)
      assert has_element?(window, id: "tabs", text: "Second")
      assert has_element?(window, text: "Red")
      refute has_element?(window, text: "Blue")
      refute has_element?(window, text: "Ada")
      refute has_element?(window, text: "Who")
      assert text(window, id: "tabs") == "First Second"
      assert text(window) =~ "First Second Colour Red"
    end

    test "and what the pointer makes visible, as by id:" do
      window = open_window!(Controls)
      assert has_element?(window, id: "gone")
      assert has_element?(window, text: "Remove")
      assert window |> click(text: "Remove") |> assigns() |> Map.get(:heard) |> elem(1) == :gone
      refute text(window) =~ "Remove"
    end

    test "and what is folded is named as that" do
      window = open_window!(Controls)
      refute has_element?(window, text: "Erase")
      folded = ~s|in the ui_accordion_item "part", which is folded|
      assert message(fn -> find!(window, text: "Erase") end) =~ folded

      assert message(fn -> click(window, text: "Erase") end) =~
               ~s|in reach: the button "erase" has, and the|

      assert message(fn -> click(window, text: "Erase") end) =~ ~s|"part" is folded|
    end
  end

  describe "one that says exactly the text" do
    test "is meant before one that says more" do
      window = open_window!(Controls)
      assert %{type: :button} = find!(window, text: "Save")

      assert {:click, :save, _info} =
               window |> click(text: "Save") |> assigns() |> Map.get(:heard)

      assert length(all(window, text: "Save")) == 3
      assert %{attrs: %{on_click: :save}} = find(window, type: :button, text: "Save")

      assert window |> path(type: :button, text: "Save") |> List.last() |> Map.get(:children) == [
               "Save"
             ]
    end

    test "also if its label or what is in it says that, beside a tooltip" do
      window = open_window!(Alike)
      assert find!(window, text: "Open").attrs.id == "open"
      assert clicked(click(window, text: "Open")) == {:open, []}
      assert find!(window, text: "Part").attrs.id == "part"
    end

    test "and a regex is only advised where it finds something" do
      window = open_window!(Alike)
      # One of them has a tooltip, and the other says nothing else.
      said = message(fn -> click(window, text: "Close") end)
      assert said =~ "For what says nothing else write text: ~r/^Close$/"
      assert window |> click(text: ~r/^Close$/) |> clicked() == {:close, []}

      refute message(fn -> find!(window, text: "lose") end) =~ "~r/"
      window = open_window!(Controls, %{both: false})
      refute has_element?(window, text: ~r/^Save$/)
    end
  end

  test "a long list ends after five" do
    window = open_window!(Controls, %{rows: 1_995})
    said = message(fn -> click(window, text: "Delete") end)
    assert said =~ "1995 elements in window :main"
    assert said =~ ~s|id: "delete-5", type: :button, text: "Delete"\n    and 1,990 more|
    refute said =~ "delete-6"
    assert message(fn -> find!(window, type: :button) end) =~ "more"
  end

  describe "a click by a text" do
    test "on a control in a clickable row names change/3" do
      window = open_window!(Controls)

      assert message(fn -> click(window, text: "Buy milk") end) ==
               ~s|a click on the ui_checkbox "done" sends on_change, and no on_click. | <>
                 "Write change(window, :done, true)"

      refute match?({:click, _tag, _info}, assigns(window).heard)

      assert {:click, :row, _info} =
               window |> click(text: "Today") |> assigns() |> Map.get(:heard)
    end

    test "on a tab names the tab" do
      window = open_window!(Controls)
      assert message(fn -> click(window, text: "Second") end) =~ ~s|change(window, :tab, "b")|
      assert message(fn -> click(window, id: "done") end) =~ "change(window, :done, true)"
      assert message(fn -> click(window, text: "Note 2") end) =~ "change(window, :pick, …)"
    end

    test "on the trigger of a dialog names change/3" do
      window = open_window!(Tasks)
      assert message(fn -> click(window, text: "Ask") end) =~ "change(window, :asking, true)"
    end
  end

  test "a tag that is keywords is clicked as on_click:" do
    window = open_window!(Controls)

    assert message(fn -> click(window, sort: :name) end) =~
             "For the tag write click(window, [on_click: [sort: :name]])"

    assert {:click, [sort: :name], _info} =
             window |> click(on_click: [sort: :name]) |> assigns() |> Map.get(:heard)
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

defmodule Hob.Test.ImportedTest do
  # As `hob_new` writes the test of a new app: with `import` and not `use`, and with its own `element/2`.
  use ExUnit.Case, async: true

  import Hob.Test
  import Hob.Tree, only: [all: 2, find!: 2]

  test "both modules can be imported, and a helper be called element/2" do
    window = open_window!(Hob.Test.NamesTest.Tasks)
    assert %{label: "Add"} = element(window, "add")
    assert "2 open" in texts(window)
  end

  defp texts(window) do
    for %{children: children} <- all(tree(window), type: :text), do: Enum.join(children)
  end

  defp element(window, id), do: Map.new(find!(tree(window), id: id).attrs)
end

defmodule Hob.Test.OwnWordsTest.Helpers do
  @moduledoc false
  def fill_in(window, name, value), do: Hob.Test.change(window, [id: name], value)
end

defmodule Hob.Test.OwnWordsTest do
  use Hob.Test, async: true, except: [live: 2]

  import Hob.Test.OwnWordsTest.Helpers
  import Hob.Tree, only: [find!: 2]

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
