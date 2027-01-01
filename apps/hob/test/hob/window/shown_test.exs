defmodule Hob.Window.ShownTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Window.Shown
  alias Hob.Window.Tree
  alias Hob.Window.Written

  # Each has a button `:in` in what can be shut, whose label is Inside, and more that is always there.
  defp overlay(kind, open) do
    assigns = %{open: open}

    case kind do
      :dialog ->
        ~HOB"""
        <Hob.UI.Overlay.dialog id="it" title="Title" open={@open} on_change={:opened}>
          <:trigger><text>Always</text></:trigger>
          <:content><text>Really?</text><Hob.UI.button id="in" label="Inside" on_click={:in} /></:content>
        </Hob.UI.Overlay.dialog>
        """

      :popover ->
        ~HOB"""
        <Hob.UI.Overlay.popover id="it" label="Always" open={@open} on_change={:opened}>
          <:trigger><text>More</text></:trigger>
          <:content><Hob.UI.button id="in" label="Inside" on_click={:in} /></:content>
        </Hob.UI.Overlay.popover>
        """
    end
  end

  defp accordion(expanded) do
    assigns = %{expanded: expanded}

    ~HOB"""
    <Hob.UI.accordion id="it" expanded={@expanded} on_change={:unfolded}>
      <Hob.UI.accordion_item id="one" title="Always">
        <Hob.UI.button id="in" label="Inside" on_click={:in} />
      </Hob.UI.accordion_item>
      <Hob.UI.accordion_item id="two" title="Other"><text>Never</text></Hob.UI.accordion_item>
    </Hob.UI.accordion>
    """
  end

  defp sidebar(collapsed, collapsible) do
    assigns = %{collapsed: collapsed, collapsible: collapsible}

    ~HOB"""
    <div>
      <text>Always</text>
      <Hob.UI.sidebar id="it" collapsed={@collapsed} collapsible={@collapsible}>
        <Hob.UI.sidebar_group id="group" label="Group">
          <Hob.UI.sidebar_menu id="menu"><Hob.UI.sidebar_item id="in" label="Inside" on_click={:in} /></Hob.UI.sidebar_menu>
        </Hob.UI.sidebar_group>
      </Hob.UI.sidebar>
    </div>
    """
  end

  defp styled(class) do
    assigns = %{class: class}

    ~HOB"""
    <div>
      <text>Always</text>
      <div id="it" class={@class}><Hob.UI.button id="in" label="Inside" on_click={:in} /></div>
    </div>
    """
  end

  defp written(tree), do: tree |> Tree.encode() |> Written.tree()

  defp inside(tree) do
    %{} = entry = Enum.find(Shown.entries(tree), &(&1.element.attrs[:on_click] == :in))
    entry
  end

  test "what is open is drawn and can be clicked" do
    for tree <- [
          overlay(:dialog, true),
          overlay(:popover, true),
          accordion(["one"]),
          sidebar(false, "offcanvas"),
          # It ignores that it is collapsed, and this one still has its icons.
          sidebar(true, "none"),
          sidebar(true, "icon"),
          styled("p-2")
        ],
        tree = written(tree) do
      assert Shown.text(tree) =~ "Always"
      assert Shown.text(tree) =~ "Inside"
      assert %{shut: nil, disabled?: false} = inside(tree)
    end
  end

  test "what is shut isn't, but for what opens it" do
    for tree <- [
          overlay(:dialog, false),
          overlay(:popover, false),
          accordion([]),
          accordion(["two"]),
          sidebar(true, "offcanvas"),
          styled("hidden"),
          styled("invisible")
        ],
        tree = written(tree) do
      assert Shown.text(tree) =~ "Always"
      refute Shown.text(tree) =~ "Inside"
      assert %{shut: %{type: _what}} = inside(tree)
    end

    refute Shown.text(written(overlay(:dialog, false))) =~ "Title"
    refute Shown.text(written(overlay(:dialog, false))) =~ "Really?"
  end

  test "what is in something shut is shut, whatever it says of itself" do
    assigns = %{open: overlay(:popover, true)}
    in_hidden = written(~HOB|<div class="hidden">{@open}</div>|)
    assert %{shut: %{type: :div}} = inside(in_hidden)
    assert Shown.text(in_hidden) == ""

    in_invisible =
      ~HOB|<div class="invisible"><text>No</text><text class="visible">Nor this</text></div>|

    assert Shown.text(written(in_invisible)) == ""
  end

  test "what its group makes visible isn't shut, nor is it on the screen yet" do
    for class <- ["invisible group-hover:visible", "invisible group-active/row:visible"] do
      tree = written(styled(class))
      assert %{shut: nil} = inside(tree)
      refute Shown.text(tree) =~ "Inside"
    end

    for class <- ["invisible hover:visible", "invisible group-hover:bg-red-500"],
        do: assert(%{shut: %{type: :div}} = inside(written(styled(class))))
  end

  test "a control takes no state style, so its group doesn't show it" do
    assigns = %{class: "invisible group-hover:visible"}
    shut = fn tree -> tree |> written() |> Shown.entries() |> List.last() |> Map.fetch!(:shut) end

    assert %{type: :ui_button} =
             shut.(~HOB|<Hob.UI.button id="in" label="In" class={@class} on_click={:in} />|)

    assert shut.(~HOB|<button id="in" class={@class} on_click={:in}></button>|) == nil
  end

  test "disabled is only about the element itself" do
    assigns = %{}

    tree =
      written(~HOB"""
      <Hob.UI.accordion id="it" expanded={["one"]} disabled={true} on_change={:unfolded}>
        <Hob.UI.accordion_item id="one" title="One">
          <Hob.UI.button id="in" label="Inside" on_click={:in} />
          <Hob.UI.button id="busy" label="Busy" loading={true} on_click={:busy} />
        </Hob.UI.accordion_item>
      </Hob.UI.accordion>
      """)

    assert %{disabled?: false, shut: nil} = inside(tree)

    assert for(%{disabled?: true, element: element} <- Shown.entries(tree), do: element.attrs.id) ==
             ["it", "busy"]
  end
end
