# The app Hob.Native.HeadlessE2ETest drives. Headless mode is chosen once per OS process,
# when GPUI starts, so the test runs this in its own process (`mix run --no-halt`) with
# HOB_HEADLESS=1, HOB_INSPECT=1, the window title in HOB_HEADLESS_E2E_TITLE and, in
# HOB_HEADLESS_E2E_OPEN, the path its Help, Open and Show buttons hand to the system.

defmodule Hob.TestSupport.HeadlessApp.View do
  use Hob.View

  alias Hob.Display.Native

  @display Hob.TestSupport.HeadlessApp.Display

  @impl Hob.View
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full p-4 gap-3 bg-[#0f172a] text-white">
      <div class="flex gap-3">
        <text_input id="title" class="w-[200px] h-[32px]" value={assigns.title} placeholder="Title" phx-change="titled" />
        <div class="flex w-[170px]">
          <Hob.UI.input id="note" label="Note" value={assigns.note} multiline={true} newlines={false} phx-change="noted" phx-submit="note_saved" phx-blur="note_left" />
        </div>
      </div>
      <text id="note-status">Saved: {assigns.saved}; Left: {assigns.left}</text>
      <div class="flex w-[170px]">
        <Hob.UI.input id="memo" label="Memo" value={assigns.memo} multiline={true} newlines={false} phx-change="memo_changed" phx-submit="memo_saved" phx-blur="memo_left" />
      </div>
      <Hob.UI.checkbox id="copy" label="Send copy" checked={assigns.copy} phx-change="copied" />
      <Hob.UI.button id="count" label="Count" phx-click="count" />
      <div class="flex gap-3">
        <div id="card" drag_id="card" drag_label="Card" accessibility_role="group" accessibility_label="Card" class="w-[60px] h-[40px] bg-[#ff0000]"></div>
        <div id="bin" phx-item-drop="dropped" class="w-[120px] h-[40px] bg-[#334155]"><text>Bin</text></div>
      </div>
      <text id="status">Count: {assigns.count}; Dropped: {assigns.dropped}</text>
      <div class="flex gap-3">
        <Hob.UI.button id="help" label="Help" phx-click="help" />
        <Hob.UI.button id="open" label="Open" phx-click="open" />
        <Hob.UI.button id="show" label="Show" phx-click="show" />
      </div>
    </div>
    """
  end

  @impl Hob.View
  def handle_event("titled", %{value: title}, assigns), do: {:noreply, %{assigns | title: title}}
  def handle_event("copied", %{value: copy}, assigns), do: {:noreply, %{assigns | copy: copy}}
  def handle_event("noted", %{value: note}, assigns), do: {:noreply, %{assigns | note: note}}

  def handle_event("note_saved", %{value: note}, assigns),
    do: {:noreply, %{assigns | saved: note}}

  def handle_event("memo_changed", %{value: memo}, assigns),
    do: {:noreply, %{assigns | memo: memo}}

  # As CaraScan's name field does: Enter saves and lets go of the field.
  def handle_event("memo_saved", %{window_id: window_id}, assigns) do
    :ok = Hob.Runtime.blur(Hob.TestSupport.HeadlessApp.Runtime, window_id)
    {:noreply, assigns}
  end

  def handle_event("memo_left", _event, assigns), do: {:noreply, assigns}

  def handle_event("note_left", _event, assigns),
    do: {:noreply, %{assigns | left: assigns.left + 1}}

  def handle_event("count", _event, assigns),
    do: {:noreply, %{assigns | count: assigns.count + 1}}

  def handle_event("dropped", %{value: [drag_id, _target, _side]}, assigns),
    do: {:noreply, %{assigns | dropped: drag_id}}

  def handle_event("help", _event, assigns) do
    :ok = Native.open_url(@display, "file://" <> URI.encode(target()))
    {:noreply, assigns}
  end

  def handle_event("open", _event, assigns) do
    :ok = Native.open_path(@display, target())
    {:noreply, assigns}
  end

  def handle_event("show", _event, assigns) do
    :ok = Native.reveal_path(@display, target())
    {:noreply, assigns}
  end

  defp target, do: System.fetch_env!("HOB_HEADLESS_E2E_OPEN")
end

defmodule Hob.TestSupport.HeadlessApp do
  use Hob.Application

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window System.fetch_env!("HOB_HEADLESS_E2E_TITLE") do
         size(420, 360)

         root(Hob.TestSupport.HeadlessApp.View,
           title: "",
           note: "",
           memo: "",
           saved: "",
           left: 0,
           copy: false,
           count: 0,
           dropped: "none"
         )
       end
     ]}
  end
end

# The supervisor is linked to the process running this script, which must stay alive.
{:ok, _supervisor} =
  Supervisor.start_link(
    [
      {Hob.TestSupport.HeadlessApp,
       name: Hob.TestSupport.HeadlessApp.Runtime,
       display_opts: [name: Hob.TestSupport.HeadlessApp.Display]}
    ],
    strategy: :one_for_one
  )

Process.sleep(:infinity)
