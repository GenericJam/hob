# Overlays and menus

Dialogs, popovers, dropdown menus and tooltips are in `Hob.UI.Overlay`. Each but the tooltip is open while
your assign says so: `open={@asking}` shows it, and `on_change` tells when the user opens or closes it. What
is in it stands in named slots, `<:trigger>` and `<:content>`.

## A window with a menu and a dialog

```elixir
defmodule MyApp.PicturesWindow do
  use Hob.Window, title: "Pictures", size: {420, 360}

  import Hob.UI
  import Hob.UI.Overlay

  @impl true
  def mount(_args, socket) do
    {:ok, assign(socket, pictures: ["beach.jpg", "cat.jpg"], menu: nil, asking: nil)}
  end

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-2 p-4">
      <div :for={name <- @pictures} class="flex items-center gap-2">
        <text class="flex-1 min-w-0 truncate">{name}</text>
        <.dropdown_menu
          id={"menu-#{name}"}
          label={"More for #{name}"}
          open={@menu == name}
          on_change={{:menu, name}}
          on_select={{:picture, name}}
        >
          <:trigger><.button id={"more-#{name}"} label="More" /></:trigger>
          <:item value="copy">Duplicate</:item>
          <:item value="delete">Delete…</:item>
        </.dropdown_menu>
      </div>
      <.dialog id="sure" title="Delete the picture?" open={@asking != nil} on_change={:asking} on_confirm={:delete}>
        <:content>
          <div class="flex flex-col gap-4">
            <text>{@asking} can't be brought back.</text>
            <div class="flex justify-end gap-2">
              <.button id="no" on_click={:keep}>Cancel</.button>
              <.button id="yes" variant="danger" on_click={:delete}>Delete</.button>
            </div>
          </div>
        </:content>
      </.dialog>
    </div>
    """
  end

  @impl true
  def handle_info({:change, {:menu, name}, open}, socket), do: {:noreply, assign(socket, menu: if(open, do: name))}
  def handle_info({:select, {:picture, name}, "delete"}, socket), do: {:noreply, assign(socket, asking: name)}

  def handle_info({:select, {:picture, name}, "copy"}, socket),
    do: {:noreply, update(socket, :pictures, &(&1 ++ ["Copy of " <> name]))}

  # Escape, the dialog's close button, or a click beside it.
  def handle_info({:change, :asking, false}, socket), do: {:noreply, assign(socket, asking: nil)}
  def handle_info({:click, :keep, _info}, socket), do: {:noreply, assign(socket, asking: nil)}

  # The button, or Enter while no control in the dialog has the focus.
  def handle_info({event, :delete, _info}, socket) when event in [:click, :confirm] do
    name = socket.assigns.asking
    {:noreply, socket |> update(:pictures, &List.delete(&1, name)) |> assign(asking: nil)}
  end
end
```

The shorter examples below name the modules: `alias Hob.UI` and `alias Hob.UI.Overlay`.

## Tooltips

Tooltips accept one arbitrary trigger and one textual content slot:

```elixir
<Overlay.tooltip id="save-help" delay={250} hoverable={true}>
  <:trigger><UI.button id="save" label="Save" /></:trigger>
  <:content>Save the current document</:content>
</Overlay.tooltip>
```

`delay` is measured in milliseconds from `0` through `60_000`. Tooltip content
is intentionally textual because the upstream native tooltip owns a separate
view lifecycle.

## Popovers

A popover takes any elements in both slots:

```elixir
<Overlay.popover
  id="account-popover"
  label="Account"
  open={@account_open}
  anchor="top_left"
  on_change={:account_open}
>
  <:trigger><UI.button id="account-trigger" label="Account" /></:trigger>
  <:content>
    <div class="w-[220px] p-3">
      <text>Account settings</text>
    </div>
  </:content>
</Overlay.popover>
```

The required `label` names the popover trigger and its controlled expanded
state. Popover state is controlled by `open`. Pointer interaction and
Enter/Space can request a state change. Escape and outside clicks dismiss
closable popovers and restore focus. Set `closable={false}` to disable outside-click dismissal.

Anchors are `top_left`, `top_center`, `top_right`, `bottom_left`,
`bottom_center`, `bottom_right`, `left_center`, and `right_center`.

## Dialogs

Dialogs are modal and can be opened by a trigger or entirely through assigns:

```elixir
<Overlay.dialog
  id="settings-dialog"
  open={@dialog_open}
  title="Settings"
  width={520}
  on_change={:dialog_open}
>
  <:trigger><UI.button id="settings-trigger" label="Settings" /></:trigger>
  <:content>
    <UI.input id="display-name" label="Display name" value={@name} on_change={:name} />
  </:content>
</Overlay.dialog>
```

The required non-empty `title` supplies the dialog heading and names an optional
trigger. The content slot accepts arbitrary Hob content. Native dialogs expose
a dialog role, trap focus, restore prior focus, and support configurable Escape,
overlay dismissal, close buttons, and width. The trigger slot is optional for programmatic dialogs.

A dialog opens near the top of the window. `position="center"` keeps it in the middle
instead, also while the window or its content changes size, and always inside the window:
it is narrower than its `width` in a narrower window, and content that doesn't fit the
height scrolls.

A dialog's classes set its padding, corners and shadow:
`class="pt-[22px] px-[24px] pb-[20px] rounded-[10px] shadow-none"`. Without them it has 16
points of padding, the theme's corners and a soft shadow.

The app owns a dialog's open state. Enter in its content belongs to the content: an
input's `on_submit` (or a focused button) handles it once and the dialog stays open
until the window renders `open={false}`. Escape, the close button and the overlay still
dismiss it, and `on_change` arrives with `false`. When the app closes a dialog and, in
the same render, increments another element's `focus_request` (a palette command that
focuses an editor), that element keeps the focus; the dialog returns focus to where it
opened from only otherwise.

A question whose main button should answer to Enter sets `on_confirm`:

```elixir
<Overlay.dialog id="trash-dialog" open={@asking} title="Move to the Trash"
  on_change={:asking} on_confirm={:trash}>
  <:content>
    <text>Put 3 items in the Trash?</text>
    <UI.button id="cancel" label="Cancel" on_click={:cancel} />
    <UI.button id="trash" label="Move to Trash" on_click={:trash} />
  </:content>
</Overlay.dialog>
```

`{:confirm, :trash, info}` arrives while the dialog itself has the focus: when it opens, after a click on its
title or its padding, and after a click on a button that leaves it open. Once the user
moves to a control in it, Enter is that control's: on Cancel it cancels. Held down, it
confirms once. An Enter that neither the focused control nor the dialog takes does nothing.

## Dropdown menus

Dropdown menus use an arbitrary trigger and repeated textual item slots:

```elixir
<Overlay.dropdown_menu
  id="file-menu"
  label="File menu"
  open={@file_menu_open}
  on_change={:file_menu}
  on_select={:file}
>
  <:trigger><UI.button id="file-trigger" label="File" /></:trigger>
  <:item value="new">New file</:item>
  <:item value="open" checked={@recent}>Open recent</:item>
  <:item value="delete" disabled={true}>Delete</:item>
</Overlay.dropdown_menu>
```

The required `label` names the menu trigger and its controlled expanded state.
Item values must be non-empty and unique. A choice arrives as `{:select, tag, value}`, and that the
menu opens or closes as `{:change, tag, open}`. The upstream popup menu
provides menu roles, checked state, disabled-item interaction, arrow-key
navigation, Enter confirmation, Escape dismissal, outside-click dismissal, and
focus restoration.

A window takes both:

```elixir
def handle_info({:change, :file_menu, open}, socket), do: {:noreply, assign(socket, file_menu_open: open)}
def handle_info({:select, :file, "new"}, socket), do: {:noreply, new_file(socket)}
```

## Controlled reconciliation

Elixir assigns remain authoritative, while persistent native registry entries
preserve transient state between snapshots. A local interaction is applied
immediately and recorded until the corresponding controlled snapshot arrives.
Stale snapshots are ignored rather than visibly undoing the interaction.

Removing an overlay from the tree removes its registry entry. Stable IDs must
not be reused for a different component kind in the same tree.

## In a `Hob.View`

The elements are the same. An event has another name, and the text in it comes to
`handle_event(name, event, assigns)`:

| In a window | In a view | `event.value` |
| --- | --- | --- |
| `on_change={:menu}` | `phx-change="menu"` | Whether it is open |
| `on_select={:file}` | `phx-select="file"` | The item's `value` |
| `on_confirm={:trash}` | `phx-confirm="trash"` | None |
