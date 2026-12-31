defmodule Hob.Test.Window do
  @moduledoc """
  An open window in a test, as `Hob.Test.open_window!/3` returns it.

  Pass it to the helpers `Hob.Test` imports. It stands for the window, not its process: after a
  crash it is still good. `window.windows` is the window's `Hob.Windows`.
  """

  alias Hob.Event.Tag
  alias Hob.Test.Native
  alias Hob.Test.NativeSession
  alias Hob.Test.UI
  alias Hob.Tree
  alias Hob.Window.Server
  alias Hob.Window.Written
  alias Hob.Windows

  @enforce_keys [:windows, :id, :name]
  defstruct [:windows, :id, :name, :ui]

  @type t :: %__MODULE__{
          windows: GenServer.server(),
          id: Hob.Native.window_id(),
          name: Hob.Socket.window_name(),
          ui: UI.t() | nil
        }

  # What a handler may take. Longer is a test that hangs.
  @timeout 5_000
  # How often a window may answer what its own picture causes, such as a list that asks for rows.
  @most_rounds 100

  @for_all_windows [:session, :app_name]

  # ── Opening ───────────────────────────────────────────────────────────────

  @doc false
  @spec start_windows!(keyword()) :: pid()
  def start_windows!(opts) do
    spec = Supervisor.child_spec({Windows, [native: Native] ++ opts}, id: {Windows, make_ref()})
    ExUnit.Callbacks.start_supervised!(spec)
  end

  @doc false
  @spec open!(module(), map() | keyword(), keyword()) :: t()
  def open!(module, args, opts) do
    {name, opts} = Keyword.pop(opts, :name, :main)
    {beside, opts} = Keyword.pop(opts, :in)
    {for_all, opts} = Keyword.split(opts, @for_all_windows)

    if beside && for_all != [],
      do: raise(ArgumentError, "#{names(for_all)} can only be given with the first window")

    windows = if beside, do: windows(beside), else: start_windows!(for_all)
    screen = screen!(windows)

    if Windows.whereis(windows, name),
      do: raise(ArgumentError, "a window #{inspect(name)} is open already; give this one a :name")

    case Windows.open(windows, name, module, args, opts) do
      {:ok, id, _pid} ->
        %__MODULE__{windows: windows, id: id, name: name}

      {:error, reason} ->
        raise_first!(Native.take_failures(screen), name)
        raise "window #{inspect(name)} did not open: #{inspect(reason)}"
    end
  end

  @doc false
  # Draws a window from now on.
  @spec draw!(t(), UI.t()) :: t()
  def draw!(%__MODULE__{} = window, %UI{} = ui) do
    window = %{window | ui: ui}
    :ok = NativeSession.show_window(ui, window)
    window
  end

  @doc false
  @spec find!(t() | GenServer.server(), Hob.Socket.window_name()) :: t()
  def find!(beside, name) do
    windows = windows(beside)
    screen = screen!(windows)
    open = Windows.list(windows, timeout: @timeout)

    case Enum.find(open, &(&1.name === name)) do
      nil ->
        raise_first!(Native.take_failures(screen), name)

        raise ArgumentError,
              "no window #{inspect(name)} is open; open: #{Enum.map_join(open, ", ", &inspect(&1.name))}"

      %{id: id, pid: pid} ->
        # One that is being opened answers when it is open.
        request = Server.request_info(pid)

        unless match?({:reply, _info}, :gen_server.receive_response(request, @timeout)) do
          raise_first!(Native.take_failures(screen), name)
          raise "window #{inspect(name)} did not open"
        end

        %__MODULE__{windows: windows, id: id, name: name}
    end
  end

  defp windows(%__MODULE__{windows: windows}), do: windows
  defp windows(windows), do: windows

  defp screen!(windows) do
    case Native.screen(windows) do
      {:ok, screen} ->
        screen

      :error ->
        raise ArgumentError,
              "#{inspect(windows)} is no Hob.Windows started with native: Hob.Test.Native"
    end
  end

  # ── Looking ───────────────────────────────────────────────────────────────

  @doc false
  @spec assigns(t()) :: map()
  def assigns(window), do: info!(window).assigns

  @doc false
  @spec tree(t()) :: term()
  def tree(window), do: Written.tree(info!(window).tree)

  @doc false
  @spec text(t() | Tree.element_node()) :: String.t()
  def text(%__MODULE__{} = window), do: window |> tree() |> text()
  def text(tree), do: tree |> words() |> String.split() |> Enum.join(" ")

  defp words(%{attrs: attrs, children: children}) do
    attrs = Map.new(attrs)
    shown = for name <- [:title, :label], text = attrs[name], is_binary(text), do: text <> " "
    IO.iodata_to_binary([" ", shown, Enum.map(children, &words/1), " "])
  end

  defp words(text) when is_binary(text), do: text
  defp words(number) when is_number(number), do: to_string(number)
  defp words(_other), do: ""

  # ── Acting ────────────────────────────────────────────────────────────────

  @doc false
  @spec click(t(), term(), keyword()) :: t()
  def click(window, tag, opts) do
    dispatch(window, {:click, tag, %{modifiers: Keyword.get(opts, :modifiers, [])}})
  end

  @doc false
  # As the native side would send it, if the window shows something that sends it.
  @spec dispatch(t(), {atom(), term(), term()}) :: t()
  def dispatch(window, {kind, %{type: _type, attrs: attrs, children: _children} = element, value}) do
    case Map.fetch(Map.new(attrs), on!(kind)) do
      {:ok, tag} ->
        dispatch(window, {kind, tag, value})

      :error ->
        raise ArgumentError, "the #{element.type} has no #{on!(kind)}: #{inspect(element.attrs)}"
    end
  end

  def dispatch(window, {kind, tag, _value} = event) do
    check_sender!(info!(window), on!(kind), tag, window)
    perform!(window, {:events, [event]})
    window
  end

  defp on!(kind) do
    heard = Tag.names() |> Keyword.keys() |> Enum.uniq()

    Enum.find(heard, &(Atom.to_string(&1) == "on_#{kind}")) ||
      raise ArgumentError,
            "a Hob.Window hears of no #{inspect(kind)}; it has #{Enum.join(heard, ", ")}"
  end

  defp check_sender!(info, on, tag, window) do
    senders =
      for(
        %{attrs: %{^on => tag} = attrs} <- Tree.walk(Written.tree(info.tree)),
        do: {tag, attrs[:disabled] == true}
      ) ++ if(on == :on_click, do: menu_items(info.menus), else: [])

    case for {sent, disabled?} <- senders, sent === tag, do: disabled? do
      [] ->
        raise ArgumentError,
              "nothing in window #{inspect(window.name)} has #{on}={#{inspect(tag)}}; there is: " <>
                (senders
                 |> Enum.map(&elem(&1, 0))
                 |> Enum.uniq()
                 |> Enum.map_join(", ", &inspect/1))

      disabled ->
        if Enum.all?(disabled) do
          raise ArgumentError,
                "what has #{on}={#{inspect(tag)}} in window #{inspect(window.name)} is disabled"
        end
    end
  end

  defp menu_items(entries) do
    Enum.flat_map(entries, fn
      %{disabled: true, items: _items} -> []
      %{items: items} -> menu_items(items)
      %{kind: :item, tag: tag, disabled: disabled?} -> [{tag, disabled?}]
      _separator -> []
    end)
  end

  @doc false
  @spec send_message(t(), term()) :: t()
  def send_message(window, message) do
    perform!(window, {:message, message})
    window
  end

  @doc false
  @spec close(t()) :: :open | :closed
  def close(window) do
    info!(window)

    case perform!(window, {:events, [{:window, :close_request}]}) do
      :closed -> :closed
      _info -> :open
    end
  end

  # ── Waiting ───────────────────────────────────────────────────────────────

  @doc false
  @spec await(t(), String.t(), (map() -> as_boolean(term())), timeout()) :: t()
  def await(window, what, done?, timeout) do
    await_until(window, what, done?, timeout, System.monotonic_time(:millisecond) + timeout)
  end

  defp await_until(window, what, done?, timeout, deadline) do
    info = info!(window)
    left = max(deadline - System.monotonic_time(:millisecond), 0)

    cond do
      done?.(info) ->
        window

      Native.await_step(screen!(window.windows), window.id, info.steps, left) == :ok ->
        await_until(window, what, done?, timeout, deadline)

      true ->
        raise ExUnit.AssertionError,
          message:
            "window #{inspect(window.name)}: #{what} within #{timeout} ms. Its assigns: " <>
              inspect(info.assigns, pretty: true)
    end
  end

  # ── The window's process ──────────────────────────────────────────────────

  @doc false
  # Has a window that is drawn answer what its picture caused, and draws the answer.
  @spec settle(t()) :: :ok
  def settle(window) do
    perform!(window, {:events, []})
    :ok
  end

  defp info!(window) do
    case perform!(window, {:events, []}) do
      :closed -> raise ArgumentError, "window #{inspect(window.name)} is closed"
      info -> info
    end
  end

  defp perform!(window, input), do: perform!(window, input, @most_rounds)

  defp perform!(window, _input, 0) do
    raise "window #{inspect(window.name)} doesn't come to rest: each picture causes new events"
  end

  defp perform!(window, input, rounds) do
    {answer, failures} = Native.perform(screen!(window.windows), window.id, input, @timeout)
    raise_first!(failures, window.name)

    case answer do
      {:ok, info} ->
        drawn(window, info, rounds)

      :closed ->
        :closed

      {:died, reason} ->
        raise "the process of window #{inspect(window.name)} died: #{inspect(reason)}"
    end
  end

  defp drawn(%{ui: nil}, info, _rounds), do: info

  defp drawn(window, info, rounds) do
    case NativeSession.draw(window.ui, info.frames, info.tree) do
      [] -> info
      events -> perform!(window, {:events, events}, rounds - 1)
    end
  end

  # As if the test had called the window's code itself: with the exception it raised, and where.
  defp raise_first!([], _name), do: :ok

  defp raise_first!(
         [{_id, {:failed, _callback, _args, {kind, reason, stacktrace}}} | _later],
         _name
       ),
       do: :erlang.raise(kind, reason, stacktrace)

  defp raise_first!([{_id, {:failed, callback, args, {:bad_return_value, value}}} | _later], name) do
    raise "#{callback}/#{length(args) + 1} of window #{inspect(name)} returned #{inspect(value)}"
  end

  defp raise_first!([{_id, {:unhandled, event}} | _later], name) do
    raise "window #{inspect(name)} has no handle_info/2 clause for #{inspect(event)}"
  end

  defp names(pairs), do: Enum.map_join(pairs, ", ", fn {name, _value} -> inspect(name) end)
end
