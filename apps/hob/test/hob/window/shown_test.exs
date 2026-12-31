defmodule Hob.Window.ShownTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Window.Shown
  alias Hob.Window.Tree
  alias Hob.Window.Written

  # Each has a button `:in` in what can be shut, whose label is Inside, and more that is always there.
  defp overlay(kind, open, events) do
    assigns = %{open: open, change: if(events, do: :opened)}

    case kind do
      :dialog ->
        ~HOB"""
        <Hob.UI.Overlay.dialog id="it" title="Title" open={@open} on_change={@change}>
          <:trigger><text>Always</text></:trigger>
          <:content><text>Really?</text><Hob.UI.button id="in" label="Inside" on_click={:in} /></:content>
        </Hob.UI.Overlay.dialog>
        """

      :popover ->
        ~HOB"""
        <Hob.UI.Overlay.popover id="it" label="Always" open={@open} on_change={@change}>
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
          overlay(:dialog, true, true),
          overlay(:popover, true, true),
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
          overlay(:dialog, false, true),
          overlay(:popover, false, true),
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

    refute Shown.text(written(overlay(:dialog, false, true))) =~ "Title"
    refute Shown.text(written(overlay(:dialog, false, true))) =~ "Really?"
  end

  test "an overlay that nobody told the app of may be open: its content isn't shut, nor is it text" do
    for kind <- [:dialog, :popover], tree = written(overlay(kind, false, false)) do
      refute Shown.text(tree) =~ "Inside"
      assert %{shut: nil} = inside(tree)
    end
  end

  test "what is in something shut is shut, and what is visible in something invisible isn't" do
    assigns = %{shut: overlay(:popover, true, true)}
    in_hidden = written(~HOB|<div class="hidden">{@shut}</div>|)
    assert %{shut: %{type: :div}} = inside(in_hidden)
    assert Shown.text(in_hidden) == ""

    tree =
      written(~HOB|<div class="invisible"><text>No</text><text class="visible">Yes</text></div>|)

    assert Shown.text(tree) == "Yes"
  end

  test "what is in something disabled is disabled" do
    assigns = %{}

    tree =
      written(~HOB"""
      <Hob.UI.accordion id="it" expanded={["one"]} disabled={true} on_change={:unfolded}>
        <Hob.UI.accordion_item id="one" title="One">
          <Hob.UI.button id="in" label="Inside" on_click={:in} />
        </Hob.UI.accordion_item>
      </Hob.UI.accordion>
      """)

    assert %{disabled?: true, shut: nil} = inside(tree)
  end
end
