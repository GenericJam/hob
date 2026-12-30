defmodule GettingStarted.MultipleWindows.DetailsView do
  use Hob.View

  @impl Hob.View
  def render(_assigns) do
    ~HOB"""
    <div class="flex grow items-center justify-center p-8">
      <text class="text-lg">This window has its own view state.</text>
    </div>
    """
  end
end

defmodule GettingStarted.MultipleWindows.MainView do
  use Hob.View

  alias Hob.UI

  @impl Hob.View
  def render(assigns) do
    ~HOB"""
    <div class="flex grow flex-col items-center justify-center gap-4 p-8">
      <text class="text-xl font-semibold">Window topology belongs to the application</text>
      <UI.button id="toggle-details" label={if(assigns.open, do: "Close details", else: "Open details")} variant="primary" phx-click="toggle_details" />
    </div>
    """
  end

  @impl Hob.View
  def handle_event("toggle_details", _event, %{open: false} = assigns) do
    details =
      Hob.WindowSpec.new("Details",
        key: "details",
        size: {420, 240},
        root: GettingStarted.MultipleWindows.DetailsView
      )

    {:open_window, details, %{assigns | open: true}}
  end

  def handle_event("toggle_details", _event, %{open: true} = assigns),
    do: {:close_window, "details", %{assigns | open: false}}
end

defmodule GettingStarted.MultipleWindows.App do
  use Hob.Application

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window "main", "Multiple Windows" do
         size(620, 320)
         root(GettingStarted.MultipleWindows.MainView, open: false)
       end
     ]}
  end
end
