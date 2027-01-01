defmodule Hob.Test.Native.TextInputTest do
  use Hob.Test, native: [size: {400, 240}]

  defmodule BannerView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2 p-4">
        <div :if={assigns.banner} id="banner" class="h-[24px]"><text>Saved</text></div>
        <text_input id="title" class="w-[240px] h-[32px]" value={assigns.title} phx-change="titled" />
      </div>
      """
    end
  end

  # Element numbers shift when a node appears above the input; one keyed by them would be
  # replaced and drop the keyboard.
  test "a text input keeps its focus and edits when the tree above it changes", %{ui: ui} do
    render(ui, BannerView, banner: false, title: "")
    settle(ui)
    focus(ui, "title")
    type(ui, "a")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "titled", value: "a"}}}

    render(ui, BannerView, banner: true, title: "a")
    settle(ui)
    type(ui, "b")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "titled", value: "ab"}}}
  end

  # A `UI.input` goes back to the view's value here ("a view that keeps its value refuses the
  # edit of a UI.input", in controls_test.exs).
  test "a text input keeps what is typed until the view gives it another value", %{ui: ui} do
    render(ui, BannerView, banner: false, title: "")
    settle(ui)
    focus(ui, "title")
    type(ui, "a")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "titled", value: "a"}}}

    for _frame <- 1..2, do: render(ui, BannerView, banner: false, title: "")
    settle(ui)
    type(ui, "b")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "titled", value: "ab"}}}

    render(ui, BannerView, banner: false, title: "other")
    settle(ui)
    press(ui, "end")
    type(ui, "c")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "titled", value: "otherc"}}}
  end

  defmodule AlignedView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2 p-4">
        <text_input id="amount" class={"w-[240px] h-[32px] " <> assigns.align}
          value={assigns.value} phx-change="changed" />
      </div>
      """
    end
  end

  # The caret goes where the pointer is on the text as drawn: on a right-aligned value,
  # left of it.
  test "a click places the caret on right-aligned text as drawn", %{ui: ui} do
    render(ui, AlignedView, align: "text-right", value: "ab")
    settle(ui)
    click(ui, "amount")
    type(ui, "x")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "changed", value: "xab"}}}
  end

  test "a click past left-aligned text puts the caret at its end", %{ui: ui} do
    render(ui, AlignedView, align: "text-left", value: "ab")
    settle(ui)
    click(ui, "amount")
    type(ui, "x")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "changed", value: "abx"}}}
  end

  test "Cmd-Left and Cmd-Right move to the line's start and end, with Shift selecting",
       %{ui: ui} do
    render(ui, AlignedView, align: "text-left", value: "ab")
    settle(ui)
    focus(ui, "amount")

    press(ui, "cmd-left")
    type(ui, "x")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "changed", value: "xab"}}}
    render(ui, AlignedView, align: "text-left", value: "xab")

    press(ui, "cmd-shift-right")
    type(ui, "y")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "changed", value: "xy"}}}
    render(ui, AlignedView, align: "text-left", value: "xy")

    press(ui, "cmd-right")
    press(ui, "shift-home")
    type(ui, "z")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "changed", value: "z"}}}
  end

  defmodule AccessibleFieldsView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      assigns = Map.put_new(assigns, :disabled, false)

      ~HOB"""
      <div class="flex flex-col gap-2 p-4">
        <Hob.UI.input id="name" label="Display name" value={assigns.name} disabled={assigns.disabled} phx-change="name" />
        <Hob.UI.input
          id="notes"
          label="Notes"
          value={assigns.notes}
          multiline={true}
          disabled={assigns.disabled}
          phx-change="notes"
        />
        <Hob.UI.input id="secret" label="Password" value={assigns.secret} disabled={assigns.disabled} masked={true} phx-change="secret" />
      </div>
      """
    end
  end

  test "text inputs expose their value without internal TextRun children while masked inputs omit it",
       %{ui: ui} do
    render(ui, AccessibleFieldsView, name: "Ada", notes: "line 1\nline 2", secret: "hunter2")
    settle(ui)

    focus(ui, "name")
    settle(ui)

    name = accessible(ui, "name")
    assert %{role: "textbox", name: "Display name", value: "Ada", focused: true} = name
    # AccessKit's common_filter strips internal Role::TextRun children from what
    # assistive technology receives (the Rust tests in form.rs assert the runs exist).
    refute Map.has_key?(name, :children)

    notes = accessible(ui, "notes")
    assert %{role: "textbox", name: "Notes", multiline: true, value: "line 1\nline 2"} = notes
    refute Map.has_key?(notes, :children)

    secret = accessible(ui, "secret")
    assert secret.role == "passwordinput"
    assert secret.name == "Password"
    refute Map.has_key?(secret, :value)
    # No TextRun or secret text is exposed. The mask-toggle button is beside the field.
    refute Map.has_key?(secret, :children)
    assert aria_snapshot(ui) =~ "- button"
  end

  defmodule PasteView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2 p-4">
        <text_surface id="document" buffer={assigns.buffer} class="w-full h-[60px]" />
        <Hob.UI.input id="line" label="Line" value="" phx-change="line" />
        <Hob.UI.input id="lines" label="Lines" value="" multiline={true} phx-change="lines" />
        <text_input id="plain" class="w-[240px] h-[32px]" value="" phx-change="plain" />
      </div>
      """
    end
  end

  # D-Bus carries no zero byte: one in the accessible tree ended AT-SPI for the whole app.
  test "a pasted zero byte is U+FFFD in a field, and none reaches a screen reader", %{ui: ui} do
    {:ok, buffer} = Hob.Text.Buffer.new(<<"a", 0, "b">>)
    render(ui, PasteView, buffer: buffer)
    settle(ui)
    assert aria_snapshot(ui) =~ "a b"
    focus(ui, "document")
    press(ui, "secondary-a")
    press(ui, "secondary-c")

    for field <- ["line", "lines", "plain"] do
      focus(ui, field)
      press(ui, "secondary-v")
      assert_receive {:hob, ^ui, {:event, %{type: :change, event: ^field, value: "a\uFFFDb"}}}
      refute_received {:hob, ^ui, {:event, %{type: :change}}}
    end

    # The document is the app's, and stays as it is.
    assert {:ok, %{text: <<"a", 0, "b">>}} = Hob.Text.Buffer.snapshot(buffer)
  end

  test "a password shown with its eye button is still none of a screen reader's", %{ui: ui} do
    render(ui, AccessibleFieldsView, name: "", notes: "", secret: "hunter2")
    # What the field lets the user copy, pasted where the test sees it.
    copy = fn ->
      focus(ui, "secret")
      press(ui, "secondary-a")
      press(ui, "secondary-c")
      focus(ui, "notes")
      press(ui, "secondary-v")
    end

    before = aria_snapshot(ui)
    assert before =~ ~s(- passwordinput "Password" #secret\n)
    copy.()
    refute_receive {:hob, ^ui, {:event, _event}}

    %{x: x, y: y, width: width, height: height} = bounds(ui, "secret")
    click(ui, {x + width - 19, y + height / 2})
    settle(ui)

    # It is shown: now it can be copied.
    copy.()
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "notes", value: "hunter2"}}}
    render(ui, AccessibleFieldsView, name: "", notes: "", secret: "hunter2")

    focus(ui, "secret")
    settle(ui)

    assert %{role: "passwordinput", name: "Password", focused: true} =
             secret = accessible(ui, "secret")

    refute Map.has_key?(secret, :value)
    refute aria_snapshot(ui) =~ "hunter2"
  end

  test "disabled fields expose the state and clear it when enabled again", %{ui: ui} do
    for value <- ["", "Ada"],
        disabled <- [true, false] do
      render(ui, AccessibleFieldsView,
        name: value,
        notes: value,
        secret: value,
        disabled: disabled
      )

      settle(ui)

      for id <- ["name", "notes", "secret"] do
        assert Map.get(accessible(ui, id), :enabled, true) == not disabled,
               "#{id} with value #{inspect(value)} and disabled=#{disabled}"
      end

      assert Map.get(accessible(ui, "name"), :value, "") == value
      assert Map.get(accessible(ui, "notes"), :value, "") == value
      refute Map.has_key?(accessible(ui, "secret"), :value)
    end
  end

  test "typing into a UI.input while accessibility is active preserves character order and caret",
       %{ui: ui} do
    render(ui, AccessibleFieldsView, name: "", notes: "", secret: "")
    # Activate accessibility so TextRun children and TextSelection are built every frame.
    assert aria_snapshot(ui) =~ ~s(- textbox "Display name" #name)

    focus(ui, "name")
    settle(ui)

    for ch <- String.graphemes("Invoice 7") do
      type(ui, ch)
      settle(ui)
    end

    assert %{role: "textbox", value: "Invoice 7", focused: true} = accessible(ui, "name")

    # Typing one more character proves the caret stayed at the end.
    type(ui, "!")
    settle(ui)

    assert %{role: "textbox", value: "Invoice 7!", focused: true} = accessible(ui, "name")
  end
end
