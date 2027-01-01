defmodule Hob.Test.Native do
  @moduledoc """
  The native side of `Hob.Windows` in a test. It draws nothing.

  `Hob.Test.open_window!/3` starts windows with it. To test an app that starts its own `Hob.Windows`,
  give it to the module with `use Hob.Windows` in the configuration, and find a window with
  `Hob.Test.window!/2`:

      # config/config.exs
      if config_env() == :test do
        config :my_app, MyApp.Windows, native: Hob.Test.Native
      end

  Each `Hob.Windows` has one of its own, so tests can run at the same time. Everything but the
  screen is as in the app: a process for each window, its queue of events, the focus, and what
  becomes of a window whose process dies.
  """

  use GenServer

  @behaviour Hob.Native

  alias Hob.Window.CrashReport

  # Where the coordinator and its windows have the process of this module.
  @key {__MODULE__, :screen}

  @typedoc "How a window is, once it has handled everything it was sent."
  @type answer ::
          {:ok,
           %{
             assigns: map(),
             tree: term(),
             menus: [map()],
             shortcuts: [Hob.Window.Shortcuts.shortcut()],
             asked_focus: String.t() | nil,
             dialogs: [{Hob.Native.paths_kind(), tag :: term(), Hob.Native.paths_options()}],
             announced: [String.t()],
             opened: [{Hob.Window.External.kind(), binary()}],
             checking: non_neg_integer(),
             async_count: non_neg_integer(),
             frames: non_neg_integer(),
             theme: {:light | :dark, Hob.Theme.t()},
             steps: non_neg_integer()
           }}
          | :closed
          | {:died, reason :: term()}

  # ── For Hob.Test ──────────────────────────────────────────────────────────

  @doc false
  @spec screen(GenServer.server()) :: {:ok, pid()} | :error
  def screen(windows) do
    with pid when is_pid(pid) <- GenServer.whereis(windows),
         {_key, screen} when is_pid(screen) <- :erlang.process_info(pid, {:dictionary, @key}) do
      {:ok, screen}
    else
      _none -> :error
    end
  end

  @doc false
  # Queues native events, or sends an ordinary message, and waits until the window has handled it.
  # Also returns what went wrong in any window since this was last asked, oldest first.
  @spec perform(
          pid(),
          Hob.Native.window_id(),
          {:events, list()} | {:message, term()} | {:answer, tuple(), term()},
          timeout()
        ) ::
          {answer(), [tuple()]}
  def perform(screen, window_id, input, timeout),
    do: GenServer.call(screen, {:perform, window_id, input}, timeout)

  @doc false
  # Waits until the window has handled more than `steps` things.
  @spec await_step(pid(), Hob.Native.window_id(), non_neg_integer(), timeout()) :: :ok | :timeout
  def await_step(screen, window_id, steps, timeout) do
    GenServer.call(screen, {:await_step, window_id, steps}, timeout)
  catch
    :exit, {:timeout, _call} -> :timeout
  end

  @doc false
  # `message` is how `Hob.Windows` is asked to quit.
  @spec quit(pid(), tuple(), timeout()) :: {:quit | :open, [tuple()]}
  def quit(screen, message, timeout), do: GenServer.call(screen, {:quit, message}, timeout)

  @doc false
  # As if the system had turned light or dark.
  @spec system_appearance(pid(), :light | :dark) :: :ok
  def system_appearance(screen, appearance),
    do: GenServer.call(screen, {:system_appearance, appearance})

  @doc false
  @spec take_failures(pid()) :: [tuple()]
  def take_failures(screen), do: GenServer.call(screen, :take_failures)

  @doc "The names of the tasks that were cut off as the window closed."
  @spec ended_tasks(pid(), Hob.Native.window_id()) :: [term()]
  def ended_tasks(screen, window_id), do: GenServer.call(screen, {:ended_tasks, window_id})

  # ── Hob.Native ────────────────────────────────────────────────────────────

  @impl Hob.Native
  def follow_focus(windows) do
    {:ok, screen} = GenServer.start_link(__MODULE__, windows)
    Process.put(@key, screen)
    :ok
  end

  # The person who runs a test has no text size of their own.
  @impl Hob.Native
  def set_ui_scale(:system), do: set_ui_scale(1.0)
  def set_ui_scale(scale), do: ask({:ui_scale, scale})

  @impl Hob.Native
  def open(window_id, _options, _frame, notify) do
    # The window's process was started by the coordinator.
    [windows | _ancestors] = Process.get(:"$ancestors")
    {:ok, screen} = screen(windows)
    Process.put(@key, screen)
    ask({:open, window_id, notify})
  end

  @impl Hob.Native
  def update(window_id, _frame), do: ask({:update, window_id})

  @impl Hob.Native
  def drain(window_id), do: ask({:drain, window_id})

  @impl Hob.Native
  def keep(window_id), do: ask({:keep, window_id})

  @impl Hob.Native
  def focus(window_id), do: ask({:focus, window_id})

  @impl Hob.Native
  def focus_element(window_id, id), do: ask({{:focus_element, id}, window_id})

  @impl Hob.Native
  def ask_for_paths(window_id, kind, tag, options),
    do: ask({{:ask_for_paths, {kind, tag, options}}, window_id})

  @impl Hob.Native
  def announce(window_id, text, _politeness), do: ask({{:announce, text}, window_id})

  @impl Hob.Native
  def open_external(window_id, kind, tag, target),
    do: ask({{:open_external, kind, tag, target}, window_id})

  # A window opens where the system likes.
  @impl Hob.Native
  def displays, do: {:ok, []}

  # The system is light until `Hob.Test.system_appearance/2`, whatever the desktop here is.
  @impl Hob.Native
  def set_theme(appearance, colors), do: ask({:set_theme, {appearance, colors}})

  @impl Hob.Native
  def appearance, do: ask(:appearance)

  @impl Hob.Native
  def quit_answer(_answer), do: :ok

  # Nobody waits for a window here: a test that closes one gets its answer.
  @impl Hob.Native
  def ask_unanswered(_window_id, _texts), do: :ok

  @impl Hob.Native
  def close(window_id), do: ask({:close, window_id})

  # Whoever has no screen comes after the coordinator has gone, and all windows with it.
  defp ask(request) do
    case Process.get(@key) do
      nil -> {:error, :unknown_window}
      screen -> GenServer.call(screen, request, :infinity)
    end
  end

  # ── GenServer ─────────────────────────────────────────────────────────────

  # It never waits for a window or the coordinator: both wait for it.

  @impl GenServer
  def init(windows) do
    Process.monitor(windows)
    :ok = Hob.Windows.observe(windows, self())

    {:ok,
     %{
       coordinator: windows,
       windows: %{},
       ui_scale: 1.0,
       # The windows that have had the focus, the one that has it first.
       focus: [],
       system: :light,
       # As `c:Hob.Native.set_theme/2` got it.
       theme: {:system, nil},
       # What went wrong and nobody was told of yet, newest first.
       failures: [],
       # The names of the tasks that were cut off as a window closed, by its ID.
       ended_tasks: %{},
       # The calls that wait for a window to answer, as
       # `{window_id, process, from}`.
       asked: :gen_server.reqids_new(),
       # The calls that wait for a window's next step, as `{window_id, from}`.
       awaiting: [],
       # The calls that wait for what the windows say to quitting.
       quitting: []
     }}
  end

  @impl GenServer
  def handle_call({:perform, id, input}, from, state) do
    case state.windows do
      %{^id => %{process: nil} = window} ->
        {:noreply, put(state, id, %{window | later: [{input, from} | window.later]})}

      %{^id => window} ->
        {:noreply, perform_now(state, id, window, input, from)}

      _closed ->
        {:noreply, answer(state, from, :closed)}
    end
  end

  def handle_call({:await_step, id, steps}, from, state) do
    case state.windows do
      %{^id => %{steps: ^steps}} -> {:noreply, %{state | awaiting: [{id, from} | state.awaiting]}}
      _more_or_closed -> {:reply, :ok, state}
    end
  end

  def handle_call({:quit, message}, from, state) do
    send(state.coordinator, message)
    {:noreply, %{state | quitting: [from | state.quitting]}}
  end

  def handle_call({:ended_tasks, id}, _from, state),
    do: {:reply, Map.get(state.ended_tasks, id, []), state}

  def handle_call(:take_failures, _from, state),
    do: {:reply, Enum.reverse(state.failures), %{state | failures: []}}

  def handle_call({:ui_scale, scale}, _from, %{ui_scale: scale} = state),
    do: {:reply, :ok, state}

  # A window without a process is drawn at it when the next one gives it a tree.
  def handle_call({:ui_scale, scale}, _from, state) do
    windows =
      Map.new(state.windows, fn
        {id, %{process: nil} = window} -> {id, window}
        {id, window} -> {id, give(window, id, {:events, [{:window, :ui_scale, scale}]})}
      end)

    {:reply, :ok, %{state | windows: windows, ui_scale: scale}}
  end

  def handle_call({:open, id, process}, _from, state) do
    case state.windows do
      %{^id => %{process: nil, later: later} = kept} ->
        window = %{kept | process: process, frames: kept.frames + 1, later: []}

        {:reply, :ok,
         later
         |> Enum.reverse()
         |> Enum.reduce(put(state, id, window), fn {input, from}, state ->
           perform_now(state, id, state.windows[id], input, from)
         end)}

      %{^id => _open} ->
        {:reply, {:error, :already_open}, state}

      _new ->
        window = %{
          process: process,
          queue: [],
          frames: 1,
          steps: 0,
          later: [],
          asked_focus: nil,
          # The dialogs for files that are open, and what screen readers were given, oldest first.
          dialogs: [],
          announced: [],
          # What the system was given to open, oldest first, and the reasons for what is to fail, by tag.
          opened: [],
          fails: %{}
        }

        # The real one tells every new window. Here only what a test has changed is news.
        window =
          if drawn(state) == :light,
            do: window,
            else: give(window, id, {:events, [{:window, :appearance, drawn(state)}]})

        {:reply, :ok, put(state, id, window)}
    end
  end

  def handle_call({:set_theme, theme}, _from, state),
    do: {:reply, :ok, tell_appearance(%{state | theme: theme}, drawn(state))}

  def handle_call({:system_appearance, appearance}, _from, state),
    do: {:reply, :ok, tell_appearance(%{state | system: appearance}, drawn(state))}

  def handle_call(:appearance, _from, state), do: {:reply, drawn(state), state}

  def handle_call({request, id}, {caller, _tag}, state), do: of_window(request, id, caller, state)

  defp of_window(request, id, caller, state) when request in [:drain, :update] do
    case state.windows do
      %{^id => %{process: ^caller} = window} ->
        {reply, window} = of_its_own(request, window)
        {:reply, reply, put(state, id, window)}

      _not_its_own ->
        {:reply, {:error, :unknown_window}, state}
    end
  end

  defp of_window(_request, id, _caller, state) when not is_map_key(state.windows, id),
    do: {:reply, {:error, :unknown_window}, state}

  defp of_window(:keep, id, _caller, state),
    do: {:reply, :ok, put(state, id, %{state.windows[id] | process: nil, queue: [], dialogs: []})}

  defp of_window(:focus, id, _caller, state),
    do: {:reply, :ok, give_focus(state, [id | List.delete(state.focus, id)])}

  defp of_window({:focus_element, element}, id, _caller, state),
    do: {:reply, :ok, put(state, id, %{state.windows[id] | asked_focus: element})}

  defp of_window({:ask_for_paths, dialog}, id, _caller, state),
    do: {:reply, :ok, update_in(state.windows[id].dialogs, &(&1 ++ [dialog]))}

  defp of_window({:open_external, kind, tag, target}, id, _caller, state) do
    window = state.windows[id]
    {reason, fails} = Map.pop(window.fails, tag)
    window = %{window | fails: fails, opened: window.opened ++ [{kind, target}]}
    answer = if reason, do: {:error, reason}, else: :ok
    {:reply, :ok, put(state, id, give(window, id, {:events, [{kind, tag, answer}]}))}
  end

  defp of_window({:announce, text}, id, _caller, state),
    do: {:reply, :ok, update_in(state.windows[id].announced, &(&1 ++ [text]))}

  defp of_window(:close, id, _caller, state) do
    {window, windows} = Map.pop!(state.windows, id)
    state = give_focus(%{state | windows: windows}, List.delete(state.focus, id))

    state =
      Enum.reduce(window.later, state, fn {_input, from}, state ->
        answer(state, from, :closed)
      end)

    {:reply, :ok, stepped(state, id)}
  end

  defp of_its_own(:drain, window), do: {{:ok, window.queue}, %{window | queue: []}}
  defp of_its_own(:update, window), do: {:ok, %{window | frames: window.frames + 1}}

  @impl GenServer
  def handle_info({:hob_window, id, _pid, {:step, _step}}, state) do
    state =
      case state.windows do
        %{^id => window} -> put(state, id, %{window | steps: window.steps + 1})
        _closed -> state
      end

    {:noreply, stepped(state, id)}
  end

  # `open_external/4` has it.
  def handle_info({:hob_window, _id, _pid, {:opened, _kind, _target}}, state),
    do: {:noreply, state}

  def handle_info({:hob_window, id, _pid, {:tasks_ended, names}}, state),
    do: {:noreply, put_in(state.ended_tasks[id], names)}

  def handle_info({:hob_window, id, _pid, went_wrong}, state),
    do: {:noreply, %{state | failures: [{id, went_wrong} | state.failures]}}

  def handle_info({:hob_quit_ended, outcome}, state) do
    state = Enum.reduce(state.quitting, state, &answer(&2, &1, outcome))
    {:noreply, %{state | quitting: []}}
  end

  def handle_info({:DOWN, _monitor, :process, pid, _reason}, %{coordinator: pid} = state),
    do: {:stop, :normal, state}

  def handle_info(message, state) do
    case :gen_server.check_response(message, state.asked, true) do
      {{:reply, info}, {id, _process, from}, asked} ->
        {:noreply,
         answer(%{state | asked: asked}, from, how_it_is(info, state.windows[id], state))}

      {{:error, {:noproc, _server}}, {id, process, from}, asked} ->
        {:noreply, ask_the_next(%{state | asked: asked}, id, process, from)}

      {{:error, {reason, _server}}, {id, _process, from}, asked} ->
        {:noreply, answer(%{state | asked: asked}, from, ended(reason, state.windows[id]))}

      _no_answer ->
        {:noreply, state}
    end
  end

  defp drawn(%{theme: {:system, _colors}, system: system}), do: system
  defp drawn(%{theme: {fixed, _colors}}), do: fixed

  defp tell_appearance(state, before) do
    case drawn(state) do
      ^before ->
        state

      appearance ->
        windows =
          Map.new(state.windows, fn
            {id, %{process: nil} = window} ->
              {id, window}

            {id, window} ->
              {id, give(window, id, {:events, [{:window, :appearance, appearance}]})}
          end)

        %{state | windows: windows}
    end
  end

  # `process` was dead already. What the user did meanwhile was for a picture the next one doesn't
  # know, and is dropped.
  defp ask_the_next(state, id, process, from) do
    nothing = {:events, []}

    case state.windows do
      %{^id => %{process: next} = window} when next in [nil, process] ->
        put(state, id, %{window | later: [{nothing, from} | window.later]})

      %{^id => window} ->
        perform_now(state, id, window, nothing, from)

      _closed ->
        answer(state, from, :closed)
    end
  end

  defp perform_now(state, id, window, input, from) do
    window = give(window, id, input)
    label = {id, window.process, from}
    asked = :gen_server.send_request(window.process, :info, label, state.asked)
    put(%{state | asked: asked}, id, window)
  end

  defp give(window, _id, {:events, []}), do: window

  defp give(window, id, {:events, events}) do
    if window.queue == [], do: send(window.process, {:hob_events, id})
    %{window | queue: window.queue ++ events}
  end

  defp give(window, _id, {:fail_open, tag, reason}),
    do: %{window | fails: Map.put(window.fails, tag, reason)}

  defp give(window, id, {:answer, {kind, tag, _options} = dialog, answer}) do
    window = %{window | dialogs: List.delete(window.dialogs, dialog)}
    give(window, id, {:events, [{kind, tag, answer}]})
  end

  defp give(window, _id, {:message, message}) do
    send(window.process, message)
    window
  end

  defp answer(state, from, answer) do
    GenServer.reply(from, {answer, Enum.reverse(state.failures)})
    %{state | failures: []}
  end

  # It answered and has closed since.
  defp how_it_is(_info, nil, _state), do: :closed

  defp how_it_is(info, window, state) do
    {_chosen, colors} = state.theme

    {:ok,
     info
     |> Map.merge(
       Map.take(window, [:frames, :steps, :asked_focus, :dialogs, :announced, :opened])
     )
     |> Map.put(:theme, {drawn(state), colors})}
  end

  defp ended(_reason, nil), do: :closed

  defp ended(reason, _window),
    do: if(CrashReport.stopped?(reason), do: :closed, else: {:died, reason})

  defp stepped(state, id) do
    {stepped, awaiting} = Enum.split_with(state.awaiting, &(elem(&1, 0) == id))
    for {_id, from} <- stepped, do: GenServer.reply(from, :ok)
    %{state | awaiting: awaiting}
  end

  defp give_focus(state, focus) do
    focused = List.first(focus)

    if focused != List.first(state.focus),
      do: send(state.coordinator, {:hob_focus, focused})

    %{state | focus: focus}
  end

  defp put(state, id, window), do: put_in(state.windows[id], window)
end
