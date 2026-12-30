defmodule GPUI.Remote.Transport.TCPPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias GPUI.Remote.Transport.TCP

  setup do
    {:ok, listener} = TCP.listen(port: 0)
    %{listener: listener}
  end

  property "frames arrive whole and in the order they were sent", %{listener: listener} do
    check all frames <- list_of(binary(), min_length: 1, max_length: 5) do
      {client, server} = connect(listener)
      for frame <- frames, do: assert(:ok = TCP.send(client, frame, 1_000))
      for frame <- frames, do: assert({:ok, ^frame} = TCP.recv(server, 1_000))
      TCP.close(client)
      TCP.close(server)
    end
  end

  test "an empty frame is received as one", %{listener: listener} do
    {client, server} = connect(listener)
    :ok = TCP.send(client, "", 1_000)
    :ok = TCP.send(client, "next", 1_000)

    assert {:ok, ""} = TCP.recv(server, 1_000)
    assert {:ok, "next"} = TCP.recv(server, 1_000)
  end

  defp connect(listener) do
    {:ok, port} = TCP.port(listener)
    {:ok, client} = TCP.connect(host: "127.0.0.1", port: port)
    {:ok, server} = TCP.accept(listener, 2_000)
    {client, server}
  end
end
