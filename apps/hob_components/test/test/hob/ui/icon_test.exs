defmodule Hob.UI.IconTest do
  use ExUnit.Case, async: true

  import Hob.Tree, only: [find!: 2]

  defmodule Controls do
    @moduledoc false
    import Hob.Template, only: [sigil_HOB: 2]
    import Hob.UI
    import Hob.UI.Overlay

    require Hob.Icon

    def render(assigns) do
      ~HOB"""
      <div>
        <.button id="both" icon="trash" label="Delete" />
        <.button id="text" icon="trash-2">Delete</.button>
        <.button id="alone" icon={@name} label="Edit" size="icon" />
        <.button id="none" icon={nil} label="Plain" />
        <.button
          id="own"
          icon={Hob.Icon.from_file("../hob_native/test/support/fixtures/wide.svg")}
          label="Own"
        />
        <.sidebar_item id="side" icon="folder" label="Files" />
        <.tabs id="tabs" value="a" options={[%{label: "A", value: "a", icon: "star"}, "b"]} phx-change="t" />
        <.tabs id="plain" value="a" options={["a"]} phx-change="t" />
        <.dropdown_menu id="menu" label="More" open={false} phx-change="m" phx-select="s">
          <:trigger><text>More</text></:trigger>
          <:item :if={true} value="x" icon="copy">Copy</:item>
          <:item value="y">Other</:item>
        </.dropdown_menu>
      </div>
      """
    end
  end

  defp payload, do: Hob.Element.to_payload(Controls.render(%{name: "pencil"}))
  defp drawn(name), do: Hob.Icon.get!(name).drawing

  test "each control has the name of its icon for a test, and the drawing for the native side" do
    tree = payload()

    for {id, name} <- [
          {"both", "trash"},
          {"text", "trash-2"},
          {"alone", "pencil"},
          {"side", "folder"}
        ] do
      assert %{icon: ^name, drawing: drawing} = find!(tree, id: id).attrs
      assert drawing == drawn(name)
    end

    assert find!(tree, id: "text").attrs.label == "Delete"
    assert find!(tree, id: "own").attrs.drawing =~ "0 0 40 20"
    assert %{drawing: copy} = find!(tree, icon: "copy").attrs
    assert copy == drawn("copy")
  end

  test "a control without an icon has nothing of one" do
    tree = payload()
    refute Map.has_key?(find!(tree, id: "none").attrs, :icon)
    refute Map.has_key?(find!(tree, value: "y").attrs, :icon)
    assert find!(tree, id: "plain").attrs.drawings == []
  end

  test "the icons of tabs stand in the order of their options" do
    assert %{options: [%{icon: "star"}, other], drawings: [star, ""]} =
             find!(payload(), id: "tabs").attrs

    refute Map.has_key?(other, :icon)
    assert star == drawn("star")
  end

  test "a wrong name is a compile error, in a slot too" do
    for template <- [
          ~s(<Hob.UI.button id="a" icon="trahs" label="A" />),
          ~s(<Hob.UI.sidebar_item id="a" icon="trahs" label="A" />),
          ~s(<Hob.UI.Overlay.dropdown_menu id="a" label="A" open={false} phx-change="c">) <>
            ~s(<:trigger>A</:trigger><:item value="x" icon="trahs">X</:item></Hob.UI.Overlay.dropdown_menu>)
        ],
        do: assert(refused(template) == ~s(there is no icon "trahs"; did you mean "trash"?))
  end

  test "a button that shows only an icon needs a label" do
    assert refused(~s(<Hob.UI.button id="a" icon="trash" size="icon" />)) =~ "needs label"

    for template <- [
          ~s(<Hob.UI.button id="a"><Hob.UI.icon name="trash" /></Hob.UI.button>),
          ~s(<Hob.UI.button id="a"><Hob.Icon.icon name="x" /><Hob.Icon.icon name="x" /></Hob.UI.button>)
        ],
        do: assert(refused(template) =~ "with an icon alone needs a label")

    assert_raise ArgumentError, ~r/has no icon/, fn ->
      Hob.UI.button(%{id: "a", label: "A", size: "icon"})
    end

    assert_raise ArgumentError, ~r/nothing beside it/, fn ->
      beside = %Hob.Element{type: :div}
      Hob.UI.button(%{id: "a", label: "A", size: "icon", icon: "x", children: [beside]})
    end
  end

  test "from_file takes a path that stands there, and the file has to be right" do
    for {path, says} <- [
          {~s("none.svg"), "none.svg: no such file"},
          {~s("mix.exs"), "mix.exs:1: the file isn't XML"}
        ] do
      error = assert_raise(CompileError, fn -> eval("Hob.Icon.from_file(#{path})") end)
      assert error.description =~ says
    end

    assert_raise ArgumentError, ~r/stands there as text/, fn -> eval("Hob.Icon.from_file(a)") end
  end

  defp eval(code), do: Code.eval_string("require Hob.Icon\n" <> code)

  defp refused(template) do
    assigns = %{}
    _ = assigns

    assert_raise(CompileError, fn -> Hob.Template.compile(template, %{__ENV__ | module: nil}) end).description
  end
end
