defmodule Hob.View do
  @moduledoc """
  Behaviour for Elixir-rendered Hob views.

  Views render from assigns, handle native input through `handle_event/3`, and
  receive supervised application updates through `handle_info/2` when a caller
  uses `Hob.Runtime.send_view/3`. A window's root view also gets
  `handle_info({:ui_scale, scale}, assigns)` when its display's UI scale changes
  (`Hob.Display.Native`'s `:ui_scale`).
  """

  alias Hob.Element

  @type window_event :: :close_request | :focus | :blur | :appearance | :state

  @type callback_result ::
          {:noreply, map()}
          | {:close, map()}
          | {:open_window, Hob.WindowSpec.t(), map()}
          | {:close_window, Hob.WindowSpec.key() | pos_integer(), map()}

  @callback render(map()) :: Element.t() | [Element.child()]
  @callback handle_event(String.t(), Hob.Event.payload(), map()) :: callback_result()
  @callback handle_window_event(window_event(), Hob.Event.payload(), map()) ::
              {:noreply, map()} | {:close, map()}
  @callback handle_info(term(), map()) :: callback_result()

  @optional_callbacks handle_info: 2, handle_window_event: 3

  defmacro __using__(_opts) do
    quote do
      @behaviour Hob.View

      import Hob.Template, only: [sigil_HOB: 2]
      import Hob.Color, only: [sigil_RGB: 2, sigil_RGBA: 2]

      @impl Hob.View
      def handle_event(_event, _payload, state), do: {:noreply, state}

      @impl Hob.View
      def handle_info(_message, state), do: {:noreply, state}

      defoverridable handle_event: 3, handle_info: 2
    end
  end
end
