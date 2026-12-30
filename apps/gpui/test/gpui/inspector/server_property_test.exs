Code.require_file("../../support/generators.ex", __DIR__)

defmodule GPUI.Inspector.ServerPropertyTest do
  # The endpoint installs its log handler for the whole VM.
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias GPUI.Inspector.Server
  alias GPUI.TestSupport.Generators

  @moduletag :capture_log

  defmodule View do
    use GPUI.View

    @impl GPUI.View
    def render(_assigns), do: %GPUI.Element{type: :div}
  end

  defmodule App do
    use GPUI.Application

    @impl GPUI.Application
    def mount(_args), do: {:ok, [GPUI.WindowSpec.new("Server", root: View)]}
  end

  property "whatever an application holds, or raises, can be sent as JSON" do
    check all term <- local_term(), message <- Generators.any_string() do
      assert {:ok, _decoded} = term |> Server.jsonable() |> Server.encode!() |> JSON.decode()

      error = Server.error_message(:error, RuntimeError.exception(message), [])
      assert {:ok, %{"error" => ^error}} = JSON.decode(Server.encode!(%{error: error}))
    end
  end

  test "iodata, bitstrings and keys that aren't text can be sent" do
    assert encoded(["a" | "b"]) == ~S(["a" | "b"])
    assert encoded(<<5::3>>) == "<<5::size(3)>>"
    assert encoded(%{<<255>> => 1}) == %{"<<255>>" => 1}
  end

  test "an error message that isn't UTF-8 can be sent" do
    error = RuntimeError.exception(<<"bad ", 255>>)
    assert Server.error_message(:error, error, []) == "bad \uFFFD"
  end

  describe "over the socket" do
    setup :start_server

    property "every request line gets one JSON answer and the connection goes on", context do
      check all lines <- list_of(line(context.token), min_length: 1, max_length: 4),
                last <- string(?a..?z, min_length: 1) do
        final = JSON.encode!(%{token: context.token, cmd: "no_#{last}"})
        socket = connect(context.port)
        :ok = :gen_tcp.send(socket, Enum.map(lines ++ [final], &[&1, "\n"]))

        for _line <- lines, do: assert(is_boolean(answer(socket)["ok"]))

        assert %{"ok" => false, "error" => error} = answer(socket)
        assert error =~ ~s(unknown command "no_#{last}")
        :gen_tcp.close(socket)
      end
    end

    test "a request longer than the socket's buffer is one request", context do
      request = %{
        token: context.token,
        cmd: "windows",
        args: %{note: String.duplicate("a", 50_000)}
      }

      socket = connect(context.port)
      :ok = :gen_tcp.send(socket, [JSON.encode!(request), "\n"])

      assert %{"ok" => true, "result" => [%{"title" => "Server"}]} = answer(socket)
    end

    test "a request past the limit is refused before its end, and only its connection closed",
         context do
      other = connect(context.port)
      socket = connect(context.port)
      # No line break and no token: 5 MB of a request that never ends.
      :ok = :gen_tcp.send(socket, String.duplicate("a", 5_000_000))

      assert %{"ok" => false, "error" => "the request is longer than 4 MB"} = answer(socket)
      assert :gen_tcp.recv(socket, 0, 5_000) == {:error, :closed}

      :ok = :gen_tcp.send(other, [JSON.encode!(%{token: context.token, cmd: "windows"}), "\n"])
      assert %{"ok" => true} = answer(other)
    end

    test "a request just under the limit is answered", context do
      request = %{token: context.token, cmd: "windows", args: %{note: ""}}
      padding = 4_000_000 - byte_size(JSON.encode!(request)) - 1
      request = put_in(request.args.note, String.duplicate("a", padding))

      socket = connect(context.port)
      :ok = :gen_tcp.send(socket, [JSON.encode!(request), "\n"])
      assert %{"ok" => true} = answer(socket)
    end
  end

  defp encoded(term), do: term |> Server.jsonable() |> Server.encode!() |> JSON.decode!()

  # Terms a view can have in its assigns but a peer can't send.
  defp local_term do
    local = member_of([<<5::3>>, self(), make_ref(), &encoded/1, ~D[2026-01-01], MapSet.new([1])])
    one_of([Generators.wire_term(), local, map_of(Generators.wire_term(), local, max_length: 2)])
  end

  defp line(token) do
    request =
      fixed_map(%{
        "token" => frequency([{4, constant(token)}, {1, json()}]),
        "cmd" => one_of([member_of(["windows", "assigns", "capabilities"]), json()]),
        "args" => json()
      })

    long = map(integer(5_000..30_000), &%{"token" => token, "cmd" => String.duplicate("x", &1)})

    one_of([
      map(one_of([request, long, json()]), &JSON.encode!/1),
      map(binary(), &String.replace(&1, "\n", ""))
    ])
  end

  defp json do
    leaf = one_of([constant(nil), boolean(), integer(), float(), Generators.text()])

    leaf
    |> tree(fn child ->
      one_of([
        list_of(child, max_length: 3),
        map_of(string(:alphanumeric), child, max_length: 3)
      ])
    end)
    |> scale(&min(&1, 30))
  end

  defp start_server(_context) do
    runtime =
      start_supervised!({GPUI.Runtime, app: App, display: GPUI.Test.Display, poll_interval: nil})

    server =
      start_supervised!(%{
        id: Server,
        start: {GenServer, :start_link, [Server, [runtime: runtime, app: App]]}
      })

    endpoint = server |> :sys.get_state() |> Map.fetch!(:file) |> File.read!() |> JSON.decode!()

    %{port: endpoint["port"], token: endpoint["token"]}
  end

  defp connect(port) do
    options = [:binary, packet: :line, active: false, buffer: 1_000_000]
    {:ok, socket} = :gen_tcp.connect(~c"127.0.0.1", port, options)
    socket
  end

  defp answer(socket) do
    assert {:ok, line} = :gen_tcp.recv(socket, 0, 5_000)
    JSON.decode!(line)
  end
end
