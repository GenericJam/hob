defmodule Hob.Native.MultiWindowTopologyE2ETest do
  use ExUnit.Case, async: false

  alias Hob.TestSupport.Desktop
  import Hob.TestSupport.Desktop, only: [start_runtime!: 2]

  setup context do
    Desktop.setup(context, [])
  end

  @moduletag :e2e

  defmodule View do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex grow w-full h-full p-6 bg-slate-900 text-white">
        <text>{assigns.label}</text>
      </div>
      """
    end

    @impl Hob.View
    def handle_event("open-details", _event, assigns) do
      details = %Hob.WindowSpec{
        key: "details",
        title: assigns.details_title,
        size: {420, 280},
        root: {View, %{label: "Details", status: "ready", details_title: assigns.details_title}}
      }

      {:open_window, details, %{assigns | status: "opened"}}
    end

    def handle_event("close-details", _event, assigns),
      do: {:close_window, "details", %{assigns | status: "closed"}}
  end

  defmodule App do
    use Hob.Application

    @impl Hob.Application
    def mount(%{title: title}) do
      {:ok,
       [
         window "main", title do
           size(480, 320)

           root(View,
             label: "Main",
             status: "ready",
             details_title: "Hob Details #{System.unique_integer([:positive])}"
           )
         end
       ]}
    end
  end

  test "keyed windows open, close, and reopen with monotonic native IDs", %{desktop: desktop} do
    suffix = System.unique_integer([:positive])
    main_title = "Hob Main #{suffix}"
    runtime = start_runtime!(desktop, app: App, args: %{title: main_title})

    main_native = Desktop.window!(desktop, main_title)
    Desktop.await_frame!(desktop, runtime, 1, main_native)

    %{windows: [%{root: %{assigns: %{details_title: details_title}}}]} =
      Hob.Runtime.snapshot!(runtime)

    {:ok, _event, %{windows: [_, %{id: 2, key: "details"}]}} =
      Hob.Runtime.dispatch_event(runtime, %{
        type: :click,
        window_id: 1,
        event: "open-details"
      })

    details_native = Desktop.window!(desktop, details_title)
    Desktop.await_frame!(desktop, runtime, 2, details_native)

    {:ok, _event, %{windows: [%{key: "main"}]}} =
      Hob.Runtime.dispatch_event(runtime, %{
        type: :click,
        window_id: 1,
        event: "close-details"
      })

    assert {:error, :window_not_found} = Hob.Runtime.frame_token(runtime, 2)
    # The system lists a closing window a moment longer; looking the title up before it
    # goes would find the old window again instead of the reopened one.
    await_window_gone!(desktop, details_title, System.monotonic_time(:millisecond) + 5_000)

    {:ok, _event, %{windows: [_, %{id: 3, key: "details"}]}} =
      Hob.Runtime.dispatch_event(runtime, %{
        type: :click,
        window_id: 1,
        event: "open-details"
      })

    reopened_native = Desktop.window!(desktop, details_title)
    Desktop.await_frame!(desktop, runtime, 3, reopened_native)
    assert reopened_native != details_native
    assert Desktop.window!(desktop, main_title) == main_native
  end

  defp await_window_gone!(desktop, title, deadline) do
    case Desktop.window_presence!(desktop, System.pid(), title) do
      %{window: :missing} ->
        :ok

      presence ->
        if System.monotonic_time(:millisecond) > deadline,
          do: flunk("window #{inspect(title)} still listed after closing: #{inspect(presence)}")

        Process.sleep(20)
        await_window_gone!(desktop, title, deadline)
    end
  end
end
