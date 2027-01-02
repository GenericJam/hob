defmodule Hob.Test.Native.KeyboardFocusTest do
  use Hob.Test, native: [size: {480, 200}]

  defmodule FormView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2">
        <Hob.UI.input
          id="name"
          label="Name"
          value={assigns.value}
          phx-change="name_changed"
          phx-focus="name_focused"
          phx-blur="name_blurred"
        />
        <div class="flex gap-2">
          <button id="scan" phx-click="scan" phx-focus="focused" accessibility_label="Scan">Scan</button>
          <button id="save" phx-click="save" phx-focus="focused" accessibility_label="Save">Save</button>
        </div>
      </div>
      """
    end
  end

  test "Tab and Shift+Tab move focus through the input and buttons in order", %{ui: ui} do
    render(ui, FormView, value: "Ada")
    settle(ui)

    press(ui, :tab)

    assert_receive {:hob, ^ui,
                    {:event, %{type: :focus, event: "name_focused", value: %{id: "name"}}}}

    press(ui, :tab)

    assert_receive {:hob, ^ui,
                    {:event, %{type: :blur, event: "name_blurred", value: %{id: "name"}}}}

    assert_receive {:hob, ^ui, {:event, %{type: :focus, event: "focused", value: %{id: "scan"}}}}

    press(ui, :tab)
    assert_receive {:hob, ^ui, {:event, %{type: :focus, event: "focused", value: %{id: "save"}}}}

    press(ui, :enter)
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "save"}}}

    press(ui, "shift-tab")
    assert_receive {:hob, ^ui, {:event, %{type: :focus, event: "focused", value: %{id: "scan"}}}}

    press(ui, :space)
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "scan"}}}
  end

  test "the accessibility tree names each control and marks the focused one", %{ui: ui} do
    render(ui, FormView, value: "Ada")
    settle(ui)
    press(ui, :tab)

    assert %{role: "textbox", name: "Name", value: "Ada", focused: true} =
             accessible(ui, :focused)

    press(ui, :tab)
    assert %{role: "button", name: "Scan", id: "scan", focused: true} = accessible(ui, "scan")
    refute Map.has_key?(accessible(ui, role: :textbox, name: "Name"), :focused)

    assert aria_snapshot(ui) =~ """
           - button "Scan" #scan [focused]
           - button "Save" #save
           """
  end

  test "Shift+Tab with nothing focused reaches the last tab stop", %{ui: ui} do
    render(ui, FormView, value: "Ada")
    settle(ui)

    press(ui, "shift-tab")
    assert_receive {:hob, ^ui, {:event, %{type: :focus, event: "focused", value: %{id: "save"}}}}
    refute_received {:hob, ^ui, {:event, %{type: :focus, event: "name_focused"}}}
  end
end

defmodule Hob.Test.Native.ControlsByIdFocusTest do
  use Hob.Test, native: [size: {480, 200}]

  defmodule Controls do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2">
        <Hob.UI.button id="save" label="Save" phx-click="save" />
        <Hob.UI.checkbox id="done" label="Done" checked={@done} phx-change="done" />
        <Hob.UI.switch id="sound" label="Sound" checked={false} phx-change="sound" />
      </div>
      """
    end
  end

  # As `Hob.Socket.focus/2` and the inspector do. Where the focus is the inspector knows from the same place.
  test "a button, a checkbox and a switch get the focus by their id", %{ui: ui} do
    render(ui, Controls, done: false)
    settle(ui)

    for {id, role} <- [{"save", "button"}, {"done", "checkbox"}, {"sound", "switch"}] do
      focus(ui, id)
      settle(ui)
      assert %{role: ^role, focused: true} = accessible(ui, :focused)
    end

    focus(ui, "done")
    press(ui, :space)
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "done", value: true}}}
  end

  test "a checkbox keeps the focus when it changes, and is one Tab stop", %{ui: ui} do
    render(ui, Controls, done: false)
    settle(ui)
    focus(ui, "done")
    render(ui, Controls, done: true)
    settle(ui)
    assert %{role: "checkbox", focused: true} = accessible(ui, :focused)

    press(ui, :tab)
    assert %{role: "switch"} = accessible(ui, :focused)
    press(ui, "shift-tab")
    assert %{role: "checkbox"} = accessible(ui, :focused)
  end
end

defmodule Hob.Test.Native.KeyboardFocusReleaseTest do
  use Hob.Test,
    native: [
      size: {480, 200},
      commands: [
        Hob.Command.new("scan", "space"),
        Hob.Command.new("save", "enter", priority: :window)
      ]
    ]

  defmodule ToolbarView do
    use Hob.View

    @impl Hob.View
    def render(_assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2">
        <div class="flex gap-2">
          <button id="retry" phx-click="retry" accessibility_label="Retry">Retry</button>
          <button id="cancel" phx-click="cancel" accessibility_label="Cancel">Cancel</button>
        </div>
        <div id="empty" class="w-[200px] h-[60px]"></div>
      </div>
      """
    end
  end

  setup %{ui: ui} do
    render(ui, ToolbarView, %{})
    settle(ui)
    press(ui, :tab)
    assert %{id: "retry", role: "button", name: "Retry"} = accessible(ui, :focused)
    :ok
  end

  test "Esc lets go of a focused button, so Space reaches the window's shortcut", %{ui: ui} do
    press(ui, :space)
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "retry"}}}
    refute_received {:hob, ^ui, {:event, %{type: :command, event: "scan"}}}
    # Pressed and released: one click, not one for each.
    refute_received {:hob, ^ui, {:event, %{type: :click, event: "retry"}}}

    press(ui, :escape)
    assert accessible(ui, :focused) == nil

    press(ui, :space)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "scan"}}}
    refute_received {:hob, ^ui, {:event, %{type: :click, event: "retry"}}}
  end

  test "a click where nothing takes the focus lets go of it", %{ui: ui} do
    click(ui, "empty")
    assert accessible(ui, :focused) == nil

    press(ui, :space)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "scan"}}}
    refute_received {:hob, ^ui, {:event, %{type: :click, event: "retry"}}}
  end

  test "a window-priority shortcut wins over the focused button", %{ui: ui} do
    press(ui, :enter)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "save"}}}
    refute_received {:hob, ^ui, {:event, %{type: :click, event: "retry"}}}
    assert %{id: "retry"} = accessible(ui, :focused)
  end
end

defmodule Hob.Test.Native.KeyboardFocusKeptTest do
  use Hob.Test,
    native: [
      size: {480, 200},
      commands: [Hob.Command.new("scan", "space")],
      release_focus: false
    ]

  alias Hob.Test.Native.KeyboardFocusReleaseTest.ToolbarView

  test "with release_focus off, Esc and clicks on empty space keep the focus", %{ui: ui} do
    render(ui, ToolbarView, %{})
    settle(ui)
    press(ui, :tab)
    press(ui, :escape)
    click(ui, "empty")
    assert %{id: "retry", focused: true} = accessible(ui, :focused)

    press(ui, :space)
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "retry"}}}
    refute_received {:hob, ^ui, {:event, %{type: :command, event: "scan"}}}
  end
end

defmodule Hob.Test.Native.AccessibleNameTest do
  use Hob.Test, native: [size: {480, 240}]

  defmodule ContentView do
    use Hob.View

    @impl Hob.View
    def render(_assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2">
        <div id="title" accessibility_role="heading">Invoice <span>March</span></div>
        <button id="scan" phx-click="scan">Scan</button>
        <button id="save" phx-click="save">Save<span class="hidden">Delete</span></button>
        <div id="docs" accessibility_role="link" phx-click="docs">Read the docs</div>
        <button id="named" phx-click="named" accessibility_label="Save as PDF">Save</button>
        <Hob.UI.input id="name-field" label="Name" value="Ada" phx-change="name_changed" />
      </div>
      """
    end
  end

  test "controls without a label are named by the text inside them", %{ui: ui} do
    render(ui, ContentView, %{})

    assert %{role: "button", name: "Scan"} = accessible(ui, "scan")
    assert %{role: "button", name: "Save"} = accessible(ui, "save")
    assert %{role: "link", name: "Read the docs"} = accessible(ui, "docs")
    assert %{role: "heading", name: "Invoice March"} = accessible(ui, "title")
    assert %{name: "Save as PDF"} = accessible(ui, "named")
  end

  test "a UI.input carries its id", %{ui: ui} do
    render(ui, ContentView, %{})
    assert %{role: "textbox", name: "Name", value: "Ada"} = accessible(ui, "name-field")
  end
end

defmodule Hob.Test.Native.ButtonFocusTest do
  use Hob.Test, native: [size: {320, 120}]

  defmodule ToolbarView do
    use Hob.View

    @impl Hob.View
    def render(_assigns) do
      ~HOB"""
      <div class="flex gap-2 p-2">
        <Hob.UI.button id="save" label="Save" phx-click="save" />
        <Hob.UI.button id="cancel" label="Cancel" phx-click="cancel" />
      </div>
      """
    end
  end

  test "a UI.button is a Tab stop with its id, focused by it, and Enter and Space press it",
       %{ui: ui} do
    render(ui, ToolbarView, %{})
    settle(ui)

    press(ui, :tab)
    assert %{id: "save", role: "button", name: "Save", focused: true} = accessible(ui, :focused)

    focus(ui, "cancel")
    assert %{id: "cancel"} = accessible(ui, :focused)

    press(ui, :enter)
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "cancel"}}}
    press(ui, :space)
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "cancel"}}}
    refute_receive {:hob, ^ui, {:event, %{type: :click}}}, 100
  end
end
