defmodule Hob.Test.Native.IconTest do
  use Hob.Test, native: [size: {320, 240}]

  defmodule Icons do
    @moduledoc false
    use Hob.Window

    import Hob.UI, only: [icon: 1]

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <div id="plain" class="flex"><.icon name="trash" /></div>
        <div id="large" class="flex"><.icon name="trash" class="size-6 dark:size-8" /></div>
        <div id="narrow" class="flex w-2"><.icon name="trash" /><div id="after" class="w-1 h-1" /></div>
        <div id="away" class="flex"><.icon name="trash" class="hidden" /></div>
        <div id="row" class="flex w-4" on_click={:row}><.icon name="pencil" /></div>
        <.icon name="check" label="Done" />
        <.icon name={@name} label="Later" />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, tag, _info}, socket), do: {:noreply, assign(socket, :clicked, tag)}
    def handle_info(_other, socket), do: {:noreply, socket}
  end

  defmodule Buttons do
    @moduledoc false
    use Hob.Window

    import Hob.UI
    import Hob.UI.Overlay

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col items-start w-full h-full gap-2 p-2">
        <.button id="bare" label="Delete" on_click={:bare} />
        <.button id="both" icon="trash" label="Delete" on_click={:both} />
        <.button id="alone" icon="trash" label="Delete" size="icon" on_click={:alone} />
        <.button
          id="named"
          icon="trash"
          label="Delete"
          accessibility_label="Delete invoice 7"
          size="icon"
          on_click={:named}
        />
        <.tabs id="tabs" value="a" options={[%{label: "Files", value: "a", icon: "folder"}, "b"]} on_change={:tab} />
        <.sidebar_item id="side" icon="folder" label="Folder" on_click={:side} />
        <.dropdown_menu id="menu" label="More" open={true} on_change={:menu} on_select={:chosen}>
          <:trigger><text>More</text></:trigger>
          <:item value="copy" icon="copy">Copy</:item>
        </.dropdown_menu>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, tag, _info}, socket), do: {:noreply, assign(socket, :clicked, tag)}
    def handle_info(_other, socket), do: {:noreply, socket}
  end

  test "a button is wider by its icon, and with that alone it is a square", %{ui: ui} do
    window = open_window!(ui, Buttons)
    [bare, both, alone] = for id <- ~w(bare both alone), do: bounds(ui, id)

    # The icon is 16 wide, with 8 between it and the label.
    assert_in_delta both.width - bare.width, 24, 0.5
    assert both.height == bare.height
    assert %{width: 32.0, height: 32.0} = alone

    click(ui, "alone")
    assert assigns(window).clicked == :alone
  end

  test "a button with an icon alone is called what its label says", %{ui: ui} do
    open_window!(ui, Buttons)
    assert %{role: "button", name: "Delete"} = alone = accessible(ui, "alone")
    refute alone[:description]

    assert %{name: "Delete invoice 7", description: "Delete"} = accessible(ui, "named")
  end

  test "it alone shows a tooltip", %{ui: ui} do
    open_window!(ui, Buttons)
    hover(ui, "both")
    advance(ui, 2_000)
    refute accessible(ui, role: :tooltip)
    hover(ui, "alone")
    advance(ui, 2_000)
    assert accessible(ui, role: :tooltip)
  end

  test "the icon in a control isn't told beside its label", %{ui: ui} do
    open_window!(ui, Buttons)
    told = aria_snapshot(ui)
    refute told =~ ~r/- (image|img)/
    for name <- ~w(Files Folder Copy), do: assert(told =~ ~s("#{name}"), told)
  end

  test "an icon is 16 points, or what its class says, and gives no room away", %{ui: ui} do
    window = open_window!(ui, Icons, %{name: "star"})

    assert %{height: 16.0} = bounds(ui, "plain")
    assert %{height: 24.0} = bounds(ui, "large")
    assert bounds(ui, "after").x == bounds(ui, "narrow").x + 16
    assert bounds(ui, "away").height == 0

    system_appearance(window, :dark)
    assert %{height: 32.0} = bounds(ui, "large")
  end

  test "screen readers are told of an icon with a label, and of no other", %{ui: ui} do
    open_window!(ui, Icons, %{name: "star"})
    told = aria_snapshot(ui)
    assert length(Regex.scan(~r/- (image|img) /, told)) == 2
    assert told =~ ~s("Done") and told =~ ~s("Later")
  end

  test "a click on an icon is one on what it is in", %{ui: ui} do
    window = open_window!(ui, Icons, %{name: "star"})
    click(ui, "row")
    assert assigns(window).clicked == :row
  end

  @tag :capture_log
  test "a drawing that no icon has is refused", %{ui: ui} do
    forged = %Hob.Icon{name: "x", drawing: "0 0 24 24\npath\td=M0 0\"/><image href=\"a"}
    assert catch_error(open_window!(ui, Icons, %{name: forged}))
  end
end
