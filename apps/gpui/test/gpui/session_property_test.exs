Code.require_file("../support/generators.ex", __DIR__)

defmodule GPUI.SessionPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias GPUI.{Session, WindowSpec}
  alias GPUI.TestSupport.Generators

  defmodule View do
    use GPUI.View

    @impl GPUI.View
    def render(assigns), do: %GPUI.Element{type: :text, children: [inspect(assigns)]}

    @impl GPUI.View
    def handle_event("set", %{value: value}, assigns),
      do: {:noreply, Map.put(assigns, :value, value)}

    def handle_event("open", %{value: key}, assigns),
      do: {:open_window, WindowSpec.new("Opened", key: key, root: __MODULE__), assigns}

    def handle_event("close", _event, assigns), do: {:close, assigns}

    @impl GPUI.View
    def handle_window_event(_event, _payload, assigns), do: {:close, assigns}
  end

  defmodule App do
    use GPUI.Application

    @impl GPUI.Application
    def mount(count) do
      {:ok,
       for(n <- 1..count, do: WindowSpec.new("Window #{n}", key: "#{n}", root: {View, n: n}))}
    end
  end

  # Windows opened by the application or by a view, changed, and closed in any order and
  # every way there is.
  property "opening windows and closing them again leaves the others and their assigns as they were" do
    check all count <- integer(1..3),
              values <- list_of({integer(1..count), Generators.text()}, max_length: 3),
              opened <-
                uniq_list_of({window_key(), member_of([:call, :view]), closing()},
                  uniq_fun: &elem(&1, 0),
                  min_length: 1,
                  max_length: 4
                ),
              closed <- shuffle(opened) do
      {:ok, session} = Session.start_link(app: App, args: count)
      for {id, value} <- values, do: event(session, id, :change, "set", value)
      {:ok, before} = Session.snapshot(session)

      for {key, how, _closing} <- opened do
        id = open(session, how, key)
        event(session, id, :change, "set", key)
      end

      for {key, _how, closing} <- closed, do: close(session, closing, id(session, key))

      assert {:ok, before} == Session.snapshot(session)
      GenServer.stop(session)
    end
  end

  defp window_key,
    do: Generators.text() |> map(&("w" <> &1)) |> filter(&(byte_size(&1) <= 128))

  defp closing, do: member_of([:key, :id, :view, :close_request, :closed])

  defp open(session, :call, key) do
    assert {:ok, id, _snapshot} =
             Session.open_window(session, WindowSpec.new("Opened", key: key, root: View))

    id
  end

  defp open(session, :view, key) do
    event(session, 1, :change, "open", key)
    id(session, key)
  end

  defp close(session, :key, id) do
    %{key: key} = Enum.find(Session.windows(session), &(&1.id == id))
    assert {:ok, _snapshot} = Session.close_window(session, key)
  end

  defp close(session, :id, id), do: assert({:ok, _snapshot} = Session.close_window(session, id))
  defp close(session, :view, id), do: event(session, id, :click, "close")
  defp close(session, :close_request, id), do: event(session, id, :window_close_request)
  defp close(session, :closed, id), do: event(session, id, :window_closed)

  defp id(session, key), do: Enum.find(Session.windows(session), &(&1.key == key)).id

  defp event(session, id, type), do: dispatch(session, %{type: type, window_id: id})

  defp event(session, id, type, name),
    do: dispatch(session, %{type: type, window_id: id, event: name})

  defp event(session, id, type, name, value),
    do: dispatch(session, %{type: type, window_id: id, event: name, value: value})

  defp dispatch(session, event) do
    assert {:ok, handled, _snapshot} = Session.dispatch_event(session, event)
    refute Map.has_key?(handled, :error)
  end
end
