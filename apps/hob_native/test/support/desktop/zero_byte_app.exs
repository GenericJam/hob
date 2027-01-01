# A window whose texts get a zero byte at a click, for the test that reads them over AT-SPI.
# HOB_ZERO_BYTE_KIND is "view" or "window".

defmodule Hob.TestSupport.ZeroByteApp do
  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Text.Buffer
  alias Hob.UI

  def title, do: System.fetch_env!("HOB_HEADLESS_E2E_TITLE")

  def assigns do
    {:ok, buffer} = Buffer.new(text(true))
    %{zero: false, edits: 0, buffer: buffer}
  end

  def text(true), do: <<"te", 0, "xt">>
  def text(false), do: "fine"

  # `change` is the event of the fields, which a view and a window name differently.
  def body(assigns, change) do
    assigns = Map.merge(assigns, %{text: text(assigns.zero), change: change})

    ~HOB"""
    <div class="flex flex-col w-full h-full gap-3 p-4 bg-white text-slate-900">
      <text>Edits: {@edits}</text>
      <text id="shown">{@text}</text>
      <div id="named" accessibility_role="group" accessibility_label={@text}
        accessibility_description={@text} class="w-10 h-10" />
      <UI.input id="field" label="Field" value={@text}
        phx-change={@change[:view]} on_change={@change[:window]} />
      <UI.input id="empty" label="Empty" value="" placeholder={@text}
        phx-change={@change[:view]} on_change={@change[:window]} />
      <text_surface :if={@zero} id="surface" buffer={@buffer} class="w-full h-20" />
    </div>
    """
  end
end

defmodule Hob.TestSupport.ZeroByteApp.View do
  use Hob.View

  alias Hob.TestSupport.ZeroByteApp

  @impl Hob.View
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full">
      <Hob.UI.button id="toggle" label="Toggle" phx-click="toggle" />
      {ZeroByteApp.body(assigns, view: "edited")}
    </div>
    """
  end

  @impl Hob.View
  def handle_event("toggle", _event, assigns), do: {:noreply, %{assigns | zero: not assigns.zero}}

  def handle_event("edited", _event, assigns),
    do: {:noreply, %{assigns | edits: assigns.edits + 1}}
end

defmodule Hob.TestSupport.ZeroByteApp.Window do
  use Hob.Window

  alias Hob.Socket
  alias Hob.TestSupport.ZeroByteApp

  @impl Hob.Window
  def mount(_args, _session, socket), do: {:ok, Socket.assign(socket, ZeroByteApp.assigns())}

  @impl Hob.Window
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full">
      <Hob.UI.button id="toggle" label="Toggle" on_click={:toggle} />
      {ZeroByteApp.body(assigns, window: :edited)}
    </div>
    """
  end

  @impl Hob.Window
  def handle_info({:click, :toggle, _info}, socket),
    do: {:noreply, Socket.update(socket, :zero, &(not &1))}

  def handle_info({:change, :edited, _value}, socket),
    do: {:noreply, Socket.update(socket, :edits, &(&1 + 1))}
end

defmodule Hob.TestSupport.ZeroByteApp.Application do
  use Hob.Application

  alias Hob.TestSupport.ZeroByteApp

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window ZeroByteApp.title() do
         size(480, 420)
         root(ZeroByteApp.View, Map.to_list(ZeroByteApp.assigns()))
       end
     ]}
  end
end

case System.fetch_env!("HOB_ZERO_BYTE_KIND") do
  "view" ->
    {:ok, _supervisor} =
      Supervisor.start_link([Hob.TestSupport.ZeroByteApp.Application], strategy: :one_for_one)

  "window" ->
    alias Hob.TestSupport.ZeroByteApp

    {:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Zero byte")

    {:ok, _id, _pid} =
      Hob.Windows.open(windows, :zero, ZeroByteApp.Window, %{},
        title: ZeroByteApp.title(),
        size: {480, 420}
      )
end

Process.sleep(:infinity)
