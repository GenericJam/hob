# A window with a dialog, for the tests that start it in its own OS process
# (`Hob.TestSupport.Desktop.HeadlessProcess`).

defmodule Hob.TestSupport.DialogApp.View do
  use Hob.View

  alias Hob.UI

  @impl Hob.View
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full gap-3 p-4 bg-white text-slate-900">
      <UI.button id="open" label="Rename" phx-click="open" />
      <UI.Overlay.dialog id="rename" open={assigns.open} title={assigns.title} width={320} phx-change="changed">
        <:content>
          <div class="flex flex-col gap-2">
            <UI.input id="rename-name" label="Name" value="Draft" phx-change="named" />
            <UI.button id="retitle" label="Another title" phx-click="retitle" />
          </div>
        </:content>
      </UI.Overlay.dialog>
    </div>
    """
  end

  @impl Hob.View
  def handle_event("open", _event, assigns), do: {:noreply, %{assigns | open: true}}
  def handle_event("named", _event, assigns), do: {:noreply, assigns}
  def handle_event("retitle", _event, assigns), do: {:noreply, %{assigns | title: "Rename again"}}
  def handle_event("changed", %{value: open}, assigns), do: {:noreply, %{assigns | open: open}}
end

defmodule Hob.TestSupport.DialogApp do
  use Hob.Application

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window System.fetch_env!("HOB_HEADLESS_E2E_TITLE") do
         size(480, 420)
         root(Hob.TestSupport.DialogApp.View, open: false, title: "Rename the note")
       end
     ]}
  end
end

{:ok, _supervisor} = Supervisor.start_link([Hob.TestSupport.DialogApp], strategy: :one_for_one)
Process.sleep(:infinity)
