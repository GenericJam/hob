defmodule Hob.Inspector.ClientTest do
  # Endpoint files live in the user's shared inspector directory.
  use ExUnit.Case, async: false

  alias Hob.Inspector.{Client, Server}

  setup do
    {:ok, app: "ClientTestApp#{System.unique_integer([:positive])}"}
  end

  test "endpoints lists applications that answer and removes the files of ones that died",
       %{app: app} do
    {:ok, live} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, live_port} = :inet.port(live)
    # A port nothing listens on any more, as an application that died leaves it; its
    # recorded process (this VM) still runs, so the refusal alone decides.
    {:ok, dead} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, dead_port} = :inet.port(dead)
    :gen_tcp.close(dead)

    started_at = DateTime.to_iso8601(DateTime.utc_now())
    fields = %{app: app, os_pid: System.pid(), started_at: started_at}
    live_file = write_endpoint(Map.put(fields, :port, live_port))
    dead_file = write_endpoint(Map.put(fields, :port, dead_port))

    files = Enum.map(Client.endpoints(), & &1["file"])

    assert live_file in files
    refute dead_file in files
    refute File.exists?(dead_file)
  end

  test "drives the running copy and names the newer endpoint an app that exited left",
       %{app: app} do
    running = running_endpoint(app, "2026-01-01T10:00:00Z")
    {left, exited_pid} = exited_endpoint(app, "2026-01-01T10:05:00Z")

    assert {:ok, endpoint} = Client.endpoint(app: app)
    assert endpoint["file"] == running

    assert endpoint["notice"] =~
             "endpoint #{left} (pid #{exited_pid}, started 2026-01-01T10:05:00Z) was left by " <>
               "an app that exited"

    assert endpoint["notice"] =~ "driving pid #{System.pid()} (#{running}) instead"
    refute File.exists?(left)
  end

  test "a pid that exited is reported with the running copy instead of driving it",
       %{app: app} do
    running = running_endpoint(app, "2026-01-01T10:00:00Z")
    {_left, exited_pid} = exited_endpoint(app, "2026-01-01T10:05:00Z")

    assert {:error, message} = Client.endpoint(pid: exited_pid)
    assert message =~ "process #{exited_pid} has exited"

    assert message =~
             "endpoint #{running} belongs to pid #{System.pid()} (#{app}), which is running"
  end

  test "a pid that exited before it wrote an endpoint names the running copies of the app",
       %{app: app} do
    running = running_endpoint(app, "2026-01-01T10:00:00Z")
    exited_pid = exited_os_pid()

    assert {:error, message} = Client.endpoint(pid: exited_pid, app: app)
    assert message =~ "process #{exited_pid} has exited"
    assert message =~ "endpoint #{running} belongs to pid #{System.pid()} (#{app})"
  end

  test "an endpoint file whose app exited is reported with the running copy", %{app: app} do
    running = running_endpoint(app, "2026-01-01T10:00:00Z")
    {left, exited_pid} = exited_endpoint(app, "2026-01-01T10:05:00Z")

    assert {:error, message} = Client.endpoint(file: left)
    assert message =~ "the app that wrote #{left} (pid #{exited_pid}) has exited"
    assert message =~ "endpoint #{running} belongs to pid #{System.pid()} (#{app})"
  end

  test "the most recently started running copy is chosen without a notice", %{app: app} do
    _older = running_endpoint(app, "2026-01-01T09:00:00Z")
    newer = running_endpoint(app, "2026-01-01T10:00:00Z")

    assert {:ok, %{"file" => ^newer} = endpoint} = Client.endpoint(app: app)
    refute Map.has_key?(endpoint, "notice")
  end

  describe "an app that ends before it answers" do
    test "ended in order, so an action has its result and a look has none", %{app: app} do
      for {cmd, expected} <- [{"click", :ok}, {"menu", :ok}, {"find", :error}, {"eval", :error}] do
        endpoint = ending_endpoint(app, fn file, _listener -> File.rm!(file) end)
        assert {^expected, result} = Client.request(endpoint, cmd, %{})

        if expected == :ok,
          do: assert(%{"ended" => true, "effect" => %{"verdict" => "the app ended"}} = result),
          else: assert(result == "the app ended before it answered")
      end
    end

    test "crashed or was killed if its endpoint file is still there", %{app: app} do
      endpoint = ending_endpoint(app, fn _file, _listener -> :ok end)
      assert {:error, message} = Client.request(endpoint, "click", %{})
      assert message =~ "it crashed, or something killed it"
      assert {:error, _message} = endpoint |> Map.delete("file") |> Client.request("click", %{})
    end

    test "ended in order if its file says that it is ending", %{app: app} do
      for {status, expected} <- [{0, :ok}, {1, :error}] do
        endpoint =
          ending_endpoint(app, fn file, _listener ->
            noted = file |> File.read!() |> JSON.decode!() |> Map.put("ending", status)
            File.write!(file, JSON.encode!(noted))
          end)

        assert {^expected, _result} = Client.request(endpoint, "click", %{})
      end
    end

    test "was started again if its file is another app's", %{app: app} do
      endpoint =
        ending_endpoint(app, fn file, _listener ->
          File.write!(file, JSON.encode!(%{port: 1, token: "another", ending: 0}))
        end)

      assert {:error, message} = Client.request(endpoint, "click", %{})
      assert message =~ "was started again"
    end

    test "is taken for running while its port is open", %{app: app} do
      test = self()

      endpoint =
        ending_endpoint(app, fn _file, listener ->
          :ok = :gen_tcp.controlling_process(listener, test)
          :keep
        end)

      assert {:error, message} = Client.request(endpoint, "click", %{})
      assert message =~ "closed the connection, and still runs"
    end
  end

  # An app that gets one request, does `ending`, and closes the connection without an answer. Its port
  # closes with it, unless `ending` gives `:keep`.
  defp ending_endpoint(app, ending) do
    {:ok, listener} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
    {:ok, port} = :inet.port(listener)

    file =
      write_endpoint(%{port: port, app: app, os_pid: exited_os_pid(), started_at: "2026"})

    {:ok, server} =
      Task.start(fn ->
        receive do: (:go -> :ok)
        {:ok, client} = :gen_tcp.accept(listener)
        {:ok, _request} = :gen_tcp.recv(client, 0)
        kept = ending.(file, listener)
        if kept != :keep, do: :gen_tcp.close(listener)
        :gen_tcp.close(client)
      end)

    :ok = :gen_tcp.controlling_process(listener, server)
    send(server, :go)
    %{"port" => port, "token" => "token", "os_pid" => System.pid(), "file" => file, "app" => app}
  end

  # An endpoint file whose port accepts connections, as a running application's does.
  defp running_endpoint(app, started_at) do
    {:ok, socket} = :gen_tcp.listen(0, [:binary, ip: {127, 0, 0, 1}])
    {:ok, port} = :inet.port(socket)
    write_endpoint(%{port: port, app: app, os_pid: System.pid(), started_at: started_at})
  end

  # One left by an application that exited: its process is gone and nothing listens on
  # its port.
  defp exited_endpoint(app, started_at) do
    {:ok, socket} = :gen_tcp.listen(0, [:binary, ip: {127, 0, 0, 1}])
    {:ok, port} = :inet.port(socket)
    :ok = :gen_tcp.close(socket)
    os_pid = exited_os_pid()
    {write_endpoint(%{port: port, app: app, os_pid: os_pid, started_at: started_at}), os_pid}
  end

  # The OS pid of a process that ran and was killed.
  defp exited_os_pid do
    {program, args} =
      case :os.type() do
        {:win32, _} -> {"ping", ["-n", "30", "127.0.0.1"]}
        _unix -> {"sleep", ["30"]}
      end

    port =
      Port.open({:spawn_executable, System.find_executable(program)}, [:exit_status, args: args])

    {:os_pid, os_pid} = Port.info(port, :os_pid)

    case :os.type() do
      {:win32, _} -> System.cmd("taskkill", ["/F", "/PID", to_string(os_pid)])
      _unix -> System.cmd("kill", ["-KILL", to_string(os_pid)])
    end

    assert_receive {^port, {:exit_status, _status}}, 10_000
    to_string(os_pid)
  end

  defp write_endpoint(fields) do
    dir = Server.directory()
    File.mkdir_p!(dir)
    file = Path.join(dir, "client-test-#{System.unique_integer([:positive])}.json")
    File.write!(file, JSON.encode!(Map.merge(%{token: "token", cwd: File.cwd!()}, fields)))
    on_exit(fn -> File.rm(file) end)
    file
  end
end
