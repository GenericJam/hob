Code.require_file("../../../../../gpui/test/support/generators.ex", __DIR__)

defmodule GPUI.Remote.ServerPropertyTest do
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias GPUI.Remote.{Protocol, Server}
  alias GPUI.Remote.Transport.TCP
  alias GPUI.TestSupport.Generators

  @moduletag :capture_log

  defmodule View do
    use GPUI.View

    @impl GPUI.View
    def render(_assigns), do: %GPUI.Element{type: :div}

    @impl GPUI.View
    def handle_event(_name, %{value: value}, assigns),
      do: {:noreply, Map.put(assigns, :value, value)}

    def handle_event(_name, _event, assigns), do: {:noreply, assigns}
  end

  defmodule App do
    use GPUI.Application

    @impl GPUI.Application
    def mount(_args), do: {:ok, [GPUI.WindowSpec.new("Remote", root: View)]}
  end

  setup do
    server = start_supervised!({Server, app: App, port: 0})
    {:ok, port} = Server.port(server)
    %{server: server, port: port, client: client(port)}
  end

  property "whatever one client sends, the session of another goes on", context do
    {:ok, coordinator} = Server.coordinator(context.server)
    {:ok, _hello} = SafeRPC.call(context.client, :hello, Protocol.hello().payload)
    {:ok, _mounted} = SafeRPC.call(context.client, :mount, %{session_id: "kept"})

    check all greeting <- frequency([{4, constant([hello()])}, {1, constant([])}]),
              frames <- list_of(frame(), min_length: 1, max_length: 4) do
      {:ok, peer} = TCP.connect(host: "127.0.0.1", port: context.port)

      for frame <- greeting ++ frames do
        :ok = TCP.send(peer, encode(frame), 1_000)
        # Every request is answered: the server has handled it before the next one.
        if match?({:call, _cap, _op, _payload}, frame),
          do: assert({:ok, _reply} = TCP.recv(peer, 2_000))
      end

      assert {:ok, %{snapshot: _}} =
               SafeRPC.call(context.client, :snapshot, %{session_id: "kept"})

      assert Server.coordinator(context.server) == {:ok, coordinator}
      TCP.close(peer)
    end
  end

  property "a session answers any event and goes on", %{client: client} do
    {:ok, _hello} = SafeRPC.call(client, :hello, Protocol.hello().payload)

    check all event <- Generators.event() do
      {:ok, _mounted} = SafeRPC.call(client, :mount, %{session_id: "events"})

      assert {result, _snapshot_or_reason} =
               SafeRPC.call(client, :event, Map.put(event, :session_id, "events"))

      assert result in [:ok, :error]
      assert {:ok, %{snapshot: _}} = SafeRPC.call(client, :snapshot, %{session_id: "events"})
    end
  end

  test "text pasted on a remote display reaches the session", %{client: client} do
    {:ok, _hello} = SafeRPC.call(client, :hello, Protocol.hello().payload)
    {:ok, _mounted} = SafeRPC.call(client, :mount, %{session_id: "paste"})

    event = %{
      session_id: "paste",
      type: :clipboard,
      window_id: 1,
      event: "p",
      value: %{text: "hi"}
    }

    assert {:ok, %{snapshot: %{windows: [window]}}} = SafeRPC.call(client, :event, event)
    assert window.root.assigns.value == %GPUI.Transfer.Payload{text: "hi"}
  end

  test "a hello with malformed lists is refused", %{client: client} do
    for hello <- [
          %{version: 2, capabilities: nil},
          %{version: 2, capabilities: [:display_v1 | :more]},
          %{version: 2, capabilities: [:display_v1], presentation: [1 | 2]},
          %{
            version: 2,
            capabilities: [:display_v1],
            presentation: [%{id: :frost, version: 1, capabilities: [:solid_fallback | 1]}]
          }
        ] do
      assert {:error, reason} = SafeRPC.call(client, :hello, hello)
      refute match?({:session_unavailable, _}, reason)
    end

    assert {:ok, _hello} = SafeRPC.call(client, :hello, Protocol.hello().payload)
  end

  test "structs with fields missing don't end another client's session", context do
    {:ok, coordinator} = Server.coordinator(context.server)
    peer = client(context.port)
    {:ok, _hello} = SafeRPC.call(peer, :hello, Protocol.hello().payload)
    event = %{session_id: "other", window_id: 1, event: "e"}

    drop = %GPUI.Transfer.Event{
      session_id: 1,
      target_id: "zone",
      position: {0, 0},
      coordinate_space: :template_points,
      payload: %{__struct__: GPUI.Transfer.Payload}
    }

    for event <- [
          Map.merge(event, %{type: :drop, value: %{__struct__: GPUI.Transfer.Event}}),
          Map.merge(event, %{type: :drop, value: drop}),
          Map.merge(event, %{type: :clipboard, value: %{}, __struct__: GPUI.Event})
        ] do
      assert {:error, reason} = SafeRPC.call(peer, :event, event)
      refute match?({:session_unavailable, _}, reason)
    end

    assert Server.coordinator(context.server) == {:ok, coordinator}
  end

  test "a function can name a session", %{client: client} do
    {:ok, _hello} = SafeRPC.call(client, :hello, Protocol.hello().payload)
    # With three arguments, `put_in/3` takes it for an accessor and calls it.
    name = &Map.put/3

    assert {:ok, %{session_id: ^name}} = SafeRPC.call(client, :mount, %{session_id: name})
    assert {:ok, %{snapshot: _}} = SafeRPC.call(client, :snapshot, %{session_id: name})
  end

  defp hello, do: {:call, Protocol.capability(), :hello, Protocol.hello().payload}

  # A request of any shape, often a hello, or bytes that are no request.
  defp frame do
    request =
      gen all op <-
                one_of([
                  constant(:hello),
                  constant(:event),
                  member_of([:mount, :snapshot, :resume_session, :other])
                ]),
              cap <- member_of([Protocol.capability(), nil]),
              payload <- payload(op) do
        {:call, cap, op, payload}
      end

    bytes = one_of([map(Generators.wire_term(), &:erlang.term_to_binary/1), binary()])
    frequency([{3, request}, {1, map(bytes, &{:bytes, &1})}])
  end

  defp encode({:call, cap, op, payload}),
    do: SafeRPC.Protocol.encode_call(make_ref(), cap, op, payload)

  defp encode({:bytes, bytes}), do: bytes

  defp payload(:hello) do
    support = %{id: :frost, version: 1, capabilities: [:solid_fallback]}

    capabilities = Protocol.hello().payload.capabilities

    hello =
      gen all capabilities <- mostly(capabilities),
              presentation <- one_of([mostly([support]), list_of(Generators.damaged(support))]) do
        %{version: 2, capabilities: capabilities, presentation: presentation}
      end

    one_of([hello, bind(hello, &Generators.damaged/1), Generators.wire_term()])
  end

  # Half of them of the types the server validates itself, for all its clients.
  defp payload(:event) do
    validated = [:drag_enter, :drag_move, :drag_leave, :drop, :clipboard, :file_read]

    [Generators.event(), Generators.event(validated)]
    |> one_of()
    |> map(&Map.put(&1, :session_id, "other"))
  end

  defp payload(_op) do
    one_of([constant(%{session_id: "other"}), map(Generators.wire_term(), &%{session_id: &1})])
  end

  defp mostly(value), do: frequency([{3, constant(value)}, {1, Generators.wire_term()}])

  defp client(port) do
    {:ok, client} =
      SafeRPC.Client.start_link(
        transport: TCP,
        host: "127.0.0.1",
        port: port,
        cap: Protocol.capability()
      )

    client
  end
end
