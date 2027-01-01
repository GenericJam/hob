defmodule Hob.Template.OwnIdTest do
  # Controls without an id. hob gives them one from where they are written.
  use Hob.Test, async: true

  alias Hob.Element.Name
  alias Hob.Template.OwnId

  defmodule Main do
    @moduledoc false
    use Hob.Window

    alias Hob.UI

    @impl Hob.Window
    def mount(args, socket),
      do: {:ok, assign(socket, Map.merge(%{open: false, rows: [1], draft: "", heard: nil}, args))}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div>
        <UI.button label="Close" on_click={:close} />
        <UI.button label="Open" on_click={{:set_open, !@open}} />
        <UI.button :if={@open} id="named" label="Named" on_click={:named} />
        <UI.input label="Draft" value={@draft} on_change={:draft} />
        <UI.button :for={row <- @rows} label={"Delete #{row}"} on_click={{:delete, row}} />
        {for row <- @rows, do: ~HOB|<UI.button label="Copy" on_click={{:copy, row}} />|}
        {if @open, do: ~HOB|<UI.button label="Once" on_click={:once} />|}
        <.done tag={:top} />
        <.done tag={:bottom} />
        <UI.button label="Cancel" on_click={:close} />
      </div>
      """
    end

    defp done(assigns), do: ~HOB|<UI.button label="Done" on_click={{:done, @tag}} />|

    @impl Hob.Window
    def handle_info({:click, {:set_open, open}, _}, socket),
      do: {:noreply, assign(socket, :open, open)}

    def handle_info({:change, :draft, draft}, socket),
      do: {:noreply, assign(socket, :draft, draft)}

    def handle_info({:click, tag, _info}, socket), do: {:noreply, assign(socket, :heard, tag)}
    def handle_info(_event, socket), do: {:noreply, socket}
  end

  defp ids(window) do
    for %{type: type, attrs: attrs} <- Hob.Tree.walk(tree(window)),
        type in [:ui_button, :ui_input],
        into: %{},
        do: {attrs.label, attrs.id}
  end

  defp compiled(body, more \\ "") do
    name = "Hob.Template.OwnIdTest.Made#{System.unique_integer([:positive])}"

    [{module, _code}] =
      Code.compile_string("""
      defmodule #{name} do
      use Hob.Window
      alias Hob.UI
      #{more}
      def render(assigns), do: ~HOB'''
      #{body}
      '''
      end
      """)

    module
  end

  # What a second compile of the same module would give: the module's name is the only difference.
  defp id(module, text) do
    window = open_window!(module)

    window
    |> find!(text: text)
    |> Map.get(:attrs)
    |> Map.get(:id)
    |> String.replace(inspect(module), "M")
  end

  test "directly in a window's template it is the place alone" do
    window = open_window!(Main)
    place = "\\h:Hob.Template.OwnIdTest.Main.render/1:"
    assert %{"Close" => close, "Open" => open, "Draft" => draft, "Cancel" => cancel} = ids(window)
    assert Enum.all?([close, open, draft, cancel], &Regex.match?(~r/^\Q#{place}\E\d+$/, &1))
    assert close != cancel
  end

  test "it stays as the state, and with it the tag, changes" do
    window = open_window!(Main)
    before = ids(window)
    click(window, text: "Open")
    assert assigns(window).open
    changed = ids(window)
    assert Map.take(changed, Map.keys(before)) == before
    assert changed["Named"] == "named"
    # A comprehension or a condition in braces: only the one that is there once has no tag in it.
    assert changed["Once"] =~ ~r/render\/1:\d+$/
  end

  test "in a :for, a comprehension or a component the tag is in it, also if there is only one" do
    window = open_window!(Main)
    one = ids(window)

    for label <- ["Delete 1", "Copy"],
        do: assert(one[label] =~ ~r/Main\.render\/1:\d+:[0-9a-f]{16}$/)

    window = open_window!(Main, %{rows: [3, 1, 2]})
    assert ids(window)["Delete 1"] == one["Delete 1"]

    done = for %{attrs: %{id: id}} <- all(window, text: "Done"), do: id
    assert length(Enum.uniq(done)) == 2
    assert Enum.all?(done, &(&1 =~ ~r/Main\.done\/1:1:[0-9a-f]{16}$/))
  end

  test "each says what it is for, and is found by its words or its tag" do
    window = open_window!(Main, %{rows: [1, 2]})
    assert window |> click(text: "Delete 2") |> assigns() |> Map.get(:heard) == {:delete, 2}
    assert window |> change([text: "Draft"], "x") |> assigns() |> Map.get(:draft) == "x"
    said = assert_raise(ArgumentError, fn -> click(window, text: "Delete") end)
    assert said.message =~ ~s|\n    type: :ui_button, text: "Delete 1"|
    refute said.message =~ "\\h:"
  end

  test "a line above, or a control with an id, changes none" do
    button = ~s|<UI.button label="Save" on_click={:save} />|
    before = id(compiled("<div>\n#{button}\n</div>"), "Save")
    named = ~s|<UI.button id="x" label="X" on_click={:x} /><div class="overflow-y-auto" />|

    assert id(compiled("<div>\n\n<text>more</text>\n#{named}\n#{button}\n</div>"), "Save") ==
             before
  end

  test "the same place and the same tag twice is an error that names both" do
    rows = ~s|<div><UI.button :for={_row <- 1..2} label="Delete" on_click={:delete} /></div>|
    error = assert_raise(ArgumentError, fn -> open_window!(compiled(rows)) end)

    assert error.message =~
             ~r/a ui_button with on_click={:delete} in Hob\.Template\.OwnIdTest\.Made\d+\.render\/1, line \d+,/

    assert error.message =~ "on_click={{:delete, item.id}}"

    twice = ~s|<div><.it /><.it /></div>|
    it = ~s/defp it(assigns), do: ~HOB|<UI.button label="It" on_click={:it} \/>|/

    assert_raise ArgumentError, ~r/with on_click={:it}/, fn ->
      open_window!(compiled(twice, String.replace(it, "\\/", "/")))
    end
  end

  test "without an event it is needed as before, and so it is in a Hob.View" do
    assert_raise CompileError, ~r/a <UI.button> needs id/, fn ->
      compiled(~s|<UI.button label="A" />|)
    end

    view = """
    defmodule Hob.Template.OwnIdTest.AView do
    use Hob.View
    def render(assigns), do: ~HOB|<Hob.UI.button label="A" phx-click="a" />|
    end
    """

    assert_raise CompileError, ~r/needs id/, fn -> Code.compile_string(view) end
  end

  test "every control that needs an id and has an event takes one from its place" do
    module =
      compiled("""
      <div>
        <UI.tabs value="a" options={["a"]} on_change={:t} />
        <UI.checkbox label="C" checked={false} on_change={:c} />
        <UI.Overlay.dialog title="T" open={true} on_change={:d}><:content><text>x</text></:content></UI.Overlay.dialog>
        <UI.Overlay.popover label="P" open={false} on_change={:p}><:trigger><text>y</text></:trigger><:content>z</:content></UI.Overlay.popover>
      </div>
      """)

    window = open_window!(module)

    for {type, number} <- [ui_tabs: 1, ui_checkbox: 2, ui_dialog: 3, ui_popover: 4],
        do:
          assert(
            find!(window, type: type).attrs.id == "\\h:#{inspect(module)}.render/1:#{number}"
          )
  end

  test "nobody's own id can be one of these" do
    own = "a" |> Name.own() |> Name.encode()
    assert own == "\\h:a" and Name.own?(own)
    written = Name.encode("\\h:a")
    refute written == own or Name.own?(written)
    assert Name.decode(written) == "\\h:a"
  end

  test "the tag isn't in it, and is the same whenever it is hashed" do
    own = %OwnId{place: "M.row/1:1", event: :on_click}
    ids = for _ <- 1..2, do: OwnId.put(%{id: own, on_click: {:open, %{name: "Ada", at: 1}}}).id
    assert [id, id] = ids
    refute id =~ "Ada"
    assert OwnId.put(%{id: own, on_click: nil}).id == Name.own("M.row/1:1")
  end
end
