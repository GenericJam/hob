defmodule Hob.TestSupport.TestWindows do
  @moduledoc "Windows for tests."

  defmodule Scripted do
    @moduledoc """
    Runs the functions a test gives it.

    `{:click, fun, info}` and `{:run, fun}` call `fun.(socket)`; `{:change, key, value}` assigns.
    The assigns `:mount`, `:render`, `:async`, `:close` and `:terminate` can hold a function
    to run in that callback. The tree is the assigns that aren't functions.
    """
    use Hob.Window

    alias Hob.Socket

    @impl Hob.Window
    def mount(args, session, socket) do
      socket = Socket.assign(socket, args)
      if fun = args[:mount], do: fun.(session, socket), else: {:ok, socket}
    end

    @impl Hob.Window
    def render(%{render: fun} = assigns), do: fun.(assigns)

    def render(assigns) do
      Map.reject(assigns, fn {key, value} -> key == :secret or is_function(value) end)
    end

    @impl Hob.Window
    def menus(%{menus: fun} = assigns), do: fun.(assigns)
    def menus(_assigns), do: []

    @impl Hob.Window
    def shortcuts(%{shortcuts: fun} = assigns), do: fun.(assigns)
    def shortcuts(_assigns), do: []

    @impl Hob.Window
    def handle_info({:click, fun, _info}, socket) when is_function(fun, 1),
      do: handle_info({:run, fun}, socket)

    def handle_info({:click, :info, info}, socket),
      do: {:noreply, Socket.assign(socket, :info, info)}

    def handle_info({:run, fun}, socket) do
      case fun.(socket) do
        %Socket{} = socket -> {:noreply, socket}
        other -> other
      end
    end

    def handle_info({:change, key, value}, socket) when key != :unknown do
      {:noreply, Socket.assign(socket, key, value)}
    end

    def handle_info({:click, :again, info}, socket),
      do: handle_info({:click, :nobody, info}, socket)

    # What a click was before it had info.
    def handle_info({:click, :old_shape}, socket), do: {:noreply, socket}

    @impl Hob.Window
    def handle_async(name, outcome, socket) do
      case socket.assigns do
        %{async: fun} -> {:noreply, fun.(name, outcome, socket)}
        _ -> {:noreply, Socket.assign(socket, name, outcome)}
      end
    end

    @impl Hob.Window
    def handle_close(socket) do
      case socket.assigns do
        %{close: fun} -> fun.(socket)
        _ -> {:close, socket}
      end
    end

    @impl Hob.Window
    def terminate(reason, socket) do
      with %{terminate: fun} <- socket.assigns, do: fun.(reason, socket)
    end
  end

  defmodule Minimal do
    @moduledoc "Only what a window must have."
    use Hob.Window

    @impl Hob.Window
    def render(assigns), do: {:minimal, assigns}
  end

  defmodule Forwarding do
    @moduledoc "Sends every message it gets to the process in its assign `:to`."
    use Hob.Window

    @impl Hob.Window
    def render(_assigns), do: nil

    @impl Hob.Window
    def handle_info(message, socket) do
      send(socket.assigns.to, {self(), message})
      {:noreply, socket}
    end
  end

  defmodule Recorded do
    @moduledoc """
    Takes numbered events and reports each to `Hob.TestSupport.FakeNative.handled/2` as its handler
    starts. `Hob.TestSupport.WindowHistory` checks what it leaves in the log.
    """
    use Hob.Window

    alias Hob.Socket
    alias Hob.TestSupport.FakeNative, as: Fake
    alias Hob.TestSupport.Gate

    @impl Hob.Window
    def mount(args, _session, socket) do
      {:ok,
       Socket.assign(socket, Map.merge(args, %{text: "", ticks: 0, broken: false, dirty: false}))}
    end

    @impl Hob.Window
    def render(%{broken: true}), do: raise("can't be rendered")
    def render(assigns), do: Map.take(assigns, [:text, :ticks])

    @impl Hob.Window
    def handle_info({:change, :text, {n, char}}, socket) do
      :ok = Fake.handled(socket.__hob__.window_id, n)
      {:noreply, Socket.update(socket, :text, &(&1 <> char))}
    end

    def handle_info({:click, {n, action}, %{modifiers: _}}, socket) do
      :ok = Fake.handled(socket.__hob__.window_id, n)
      {:noreply, act(action, n, socket)}
    end

    def handle_info({:window, :focus}, socket), do: {:noreply, socket}

    def handle_info(:tick, socket) do
      :ok = Fake.handled(socket.__hob__.window_id, :tick)
      {:noreply, Socket.update(socket, :ticks, &(&1 + 1))}
    end

    defp act(:nothing, _n, socket), do: socket
    defp act(:raise, _n, _socket), do: raise("handler failed")
    defp act(:break, _n, socket), do: Socket.assign(socket, :broken, true)
    defp act({:dirty, dirty}, _n, socket), do: Socket.assign(socket, :dirty, dirty)
    defp act(:async, n, socket), do: Socket.start_async(socket, :work, fn -> n end)
    defp act({:close, target}, _n, socket), do: Socket.close_window(socket, target)

    defp act({:open, name}, _n, socket) do
      args = Map.take(socket.assigns, [:gate])
      Socket.open_window(socket, name, __MODULE__, args, title: "#{name}")
    end

    defp act(:slow, n, socket) do
      :ok = Gate.wait(socket.assigns.gate, n)
      socket
    end

    @impl Hob.Window
    def handle_async(:work, _outcome, socket), do: handle_info(:tick, socket)

    @impl Hob.Window
    def handle_close(socket) do
      answer = if socket.assigns.dirty, do: :stay, else: :close
      :ok = Fake.handled(socket.__hob__.window_id, answer)
      {answer, socket}
    end
  end
end
