defmodule Hob.TestSupport.FakeNative do
  @moduledoc """
  A native side for tests that keeps the `Hob.Native` contract.

  Every window has a real queue. It lives in this process, so queueing, draining and sending
  the notice are one step each, as they are under the native lock. `inject_on_next_drain/2`
  queues events after a drain has taken the queue and before `drain/1` returns.

  Everything that happens to a window is written to one log, in the order it happened, with
  what the window's handlers report through `handled/2`. So a test can tell from the log
  alone whether a tree was sent before a drained event was handled.

  A subscriber gets `{:hob_fake, :open | :update, window_id, frame, drained}` and
  `{:hob_fake, :close, window_id, dropped_events}`, where `drained` is the number of events
  drained when the frame was sent: the ones the real native side takes as seen. It also gets
  `{:hob_fake, :focus, window_id}` when a window is asked to take the focus, and
  `{:hob_fake, :refused, window_id}` when an update is refused, and
  `{:hob_fake, :take_over, window_id, frame, drained}` when a process takes over a kept window.
  `{:hob_fake, :question, window_id, texts}` comes when a question about a window that doesn't answer is
  shown, with `nil` when it is taken away.
  And `{:hob_fake, :identify, app}` when it is told who the app is.
  A frame is on the screen as soon as it is given.

  When the window that has the focus closes, the one that had it before gets it, or else any
  other, as a system would do.
  """

  use GenServer

  @behaviour Hob.Native

  # What only the window's own process may ask for.
  defguardp is_drain_or_update(request)
            when request == :drain or (is_tuple(request) and elem(request, 0) == :update)

  @type log_entry ::
          {:open, term()}
          | {:push, Hob.Native.event()}
          | {:drain, [Hob.Native.event()]}
          | {:handled, term()}
          | {:update, term(), non_neg_integer()}
          | {:refused, term(), non_neg_integer()}
          | :focus
          | {:focus_element, String.t()}
          | {:keep, [Hob.Native.event()]}
          | {:unheard, Hob.Native.event()}
          | {:take_over, term()}
          | {:close, [Hob.Native.event()], :window | :other}
          | {:question, Hob.Native.unanswered() | nil}

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Sets the displays there are. None at first."
  @spec set_displays([map()] | {:error, term()}) :: :ok
  def set_displays(displays), do: GenServer.call(__MODULE__, {:set_displays, displays})

  @doc "Forgets every window, and who follows the focus."
  @spec reset() :: :ok
  def reset, do: GenServer.call(__MODULE__, :reset)

  @doc "Gives a window the focus, as the user does by clicking it."
  @spec user_focus(Hob.Native.window_id()) :: :ok | {:error, :unknown_window}
  def user_focus(window_id), do: call(window_id, :user_focus)

  @doc "Takes the focus from every window, as when the user goes to another app."
  @spec user_leaves() :: :ok
  def user_leaves, do: GenServer.call(__MODULE__, :user_leaves)

  @doc "The window that has the focus, or `nil`."
  @spec focused() :: Hob.Native.window_id() | nil
  def focused, do: GenServer.call(__MODULE__, :focused)

  @doc "Queues a native event, as the user or the system would."
  @spec push(Hob.Native.window_id(), Hob.Native.event()) :: :ok | {:error, :unknown_window}
  def push(window_id, event), do: call(window_id, {:push, checked(event)})

  @doc "Queues a click on `tag` with `modifiers` held."
  @spec click(Hob.Native.window_id(), term(), [atom()]) :: :ok | {:error, :unknown_window}
  def click(window_id, tag, modifiers \\ []),
    do: push(window_id, {:click, tag, %{modifiers: modifiers}})

  @doc "Has a window drawn at another UI scale."
  @spec scale(Hob.Native.window_id(), float()) :: :ok | {:error, :unknown_window}
  def scale(window_id, scale), do: push(window_id, {:window, :ui_scale, scale})

  @doc "Queues `events` while the next `drain/1` runs, after it has taken the queue."
  @spec inject_on_next_drain(Hob.Native.window_id(), [Hob.Native.event()]) ::
          :ok | {:error, :unknown_window}
  def inject_on_next_drain(window_id, events),
    do: call(window_id, {:inject, Enum.map(events, &checked/1)})

  # Raises on an event the contract doesn't have.
  defp checked({:click, _tag, %{modifiers: held}} = event) when is_list(held), do: event
  defp checked({:change, _tag, _value} = event), do: event

  defp checked({kind, _tag, _answer} = event)
       when kind in [:open_files, :open_folders, :save_file, :open_url, :open_file, :show_file],
       do: event

  defp checked({:window, :close_request} = event), do: event
  defp checked({:window, :focus_missed, id} = event) when is_binary(id), do: event
  defp checked({:window, :appearance, mode} = event) when mode in [:light, :dark], do: event
  defp checked({:window, :place, %Hob.WindowPlacement{}} = event), do: event

  defp checked({:window, :state, %{minimized: _, maximized: _, fullscreen: _, scale: _}} = event),
    do: event

  defp checked({:window, :ui_scale, scale} = event) when is_float(scale), do: event

  @doc """
  Makes the next `:drain`, `:update`, `:focus`, `:keep` or `:close` of the window return
  `{:error, reason}`, or, if `reason` is a function, call it in the process that asked.

  For `open/4` there is `exit_after_next_open/1`.
  """
  @spec fail_next(Hob.Native.window_id(), atom(), term()) :: :ok | {:error, :unknown_window}
  def fail_next(window_id, operation, reason),
    do: call(window_id, {:fail, operation, {:once, reason}})

  @doc "Makes the next `open/4` exit with `reason` after it has opened the window."
  @spec exit_after_next_open(term()) :: :ok
  def exit_after_next_open(reason),
    do: GenServer.call(__MODULE__, {:exit_after_next_open, reason})

  @doc "Like `fail_next/3`, until `heal/2`."
  @spec fail(Hob.Native.window_id(), atom(), term()) :: :ok | {:error, :unknown_window}
  def fail(window_id, operation, reason),
    do: call(window_id, {:fail, operation, {:always, reason}})

  @doc "Ends `fail/3`."
  @spec heal(Hob.Native.window_id(), atom()) :: :ok | {:error, :unknown_window}
  def heal(window_id, operation), do: call(window_id, {:heal, operation})

  @doc "Notes in the window's log that a handler has started on an event."
  @spec handled(Hob.Native.window_id(), term()) :: :ok
  def handled(window_id, event_id),
    do: GenServer.call(__MODULE__, {:handled, window_id, event_id})

  @doc "The window's log, oldest first, over every time it was opened."
  @spec log(Hob.Native.window_id()) :: [log_entry()]
  def log(window_id), do: GenServer.call(__MODULE__, {:log, window_id})

  @doc "Every window opened so far: its options, frame, and whether it is open and drained."
  @spec windows() :: %{Hob.Native.window_id() => map()}
  def windows, do: GenServer.call(__MODULE__, :windows)

  # ── Hob.Native ────────────────────────────────────────────────────────────

  @impl Hob.Native
  def open(window_id, options, tree, notify) do
    # Only in development, and of no use here.
    options = Map.delete(options, :tells_overflow)
    # As the contract has them: all of them, and no others.
    %{title: _, size: _, min_size: _, resizable: _, chrome: _, place: _} = options
    6 = map_size(options)

    with {:ok, {:exit, reason}} <-
           GenServer.call(__MODULE__, {:open, window_id, options, tree, notify}),
         do: exit(reason)
  end

  @impl Hob.Native
  def keep(window_id), do: call(window_id, :keep)

  @impl Hob.Native
  def update(window_id, tree), do: call(window_id, {:update, tree})

  @impl Hob.Native
  def drain(window_id), do: call(window_id, :drain)

  @impl Hob.Native
  def close(window_id), do: call(window_id, :close)

  @impl Hob.Native
  def focus(window_id), do: call(window_id, :focus)

  @impl Hob.Native
  def focus_element(window_id, id), do: call(window_id, {:focus_element, id})

  @impl Hob.Native
  def follow_focus(pid), do: GenServer.call(__MODULE__, {:follow_focus, pid})

  @impl Hob.Native
  def ask_for_paths(window_id, kind, tag, options),
    do: call(window_id, {:asked, {:ask_for_paths, kind, tag, options}})

  @impl Hob.Native
  def open_external(window_id, kind, tag, target),
    do: call(window_id, {:asked, {:open_external, kind, tag, target}})

  @impl Hob.Native
  def announce(window_id, text, politeness),
    do: call(window_id, {:asked, {:announce, text, politeness}})

  @impl Hob.Native
  def ask_unanswered(window_id, texts), do: call(window_id, {:ask_unanswered, texts})

  @doc "Answers the question about a window that doesn't answer, as the user does."
  @spec answer_question(Hob.Native.window_id(), :wait | :close) :: :ok
  def answer_question(window_id, answer),
    do: GenServer.call(__MODULE__, {:answer_question, window_id, answer})

  @impl Hob.Native
  def quit_answer(answer), do: GenServer.call(__MODULE__, {:quit_answer, answer})

  @impl Hob.Native
  def set_theme(appearance, colors),
    do: GenServer.call(__MODULE__, {:set_theme, {appearance, colors}})

  # Its system is light.
  @impl Hob.Native
  def appearance do
    case theme() do
      {:dark, _colors} -> :dark
      _light_or_system -> :light
    end
  end

  @doc "What the last `set_theme/2` was given."
  def theme, do: GenServer.call(__MODULE__, :theme)

  @impl Hob.Native
  def displays, do: GenServer.call(__MODULE__, :displays)

  @impl Hob.Native
  def identify(app), do: GenServer.call(__MODULE__, {:identify, app})

  @doc "Makes the next `identify/1` return `error`."
  @spec fail_identify({:error, term()}) :: :ok
  def fail_identify(error), do: GenServer.call(__MODULE__, {:fail_identify, error})

  @impl Hob.Native
  def set_ui_scale(scale), do: GenServer.call(__MODULE__, {:set_ui_scale, scale})

  defp call(window_id, request) do
    case GenServer.call(__MODULE__, {:window, window_id, request}) do
      {:error, fun} when is_function(fun, 0) -> fun.()
      result -> result
    end
  end

  # ── GenServer ─────────────────────────────────────────────────────────────

  @impl GenServer
  def init(opts) do
    {:ok,
     %{
       subscriber: opts[:subscriber],
       follower: nil,
       displays: [],
       exit_after_open: nil,
       identified: :ok,
       focused: nil,
       theme: nil,
       # The windows that have had the focus and are open, newest first.
       focus: [],
       windows: %{}
     }}
  end

  @impl GenServer
  def handle_call(:reset, _from, state) do
    {:reply, :ok, %{state | windows: %{}, focus: [], focused: nil, follower: nil}}
  end

  def handle_call({:set_theme, theme}, _from, state), do: {:reply, :ok, %{state | theme: theme}}
  def handle_call(:theme, _from, state), do: {:reply, state.theme, state}

  def handle_call({:follow_focus, pid}, _from, state) do
    if state.follower not in [nil, pid] and Process.alive?(state.follower),
      do: {:reply, {:error, :already_followed}, state},
      else: {:reply, :ok, %{close_left_behind(state) | follower: pid}}
  end

  # What the text size of the system is, only a test can say: it pushes the event.
  def handle_call({:set_ui_scale, scale}, _from, state) do
    if state.subscriber, do: send(state.subscriber, {:hob_fake, :ui_scale, scale})
    {:reply, :ok, state}
  end

  def handle_call({:identify, app}, _from, state) do
    notify(state, {:hob_fake, :identify, app})
    {:reply, state.identified, %{state | identified: :ok}}
  end

  def handle_call({:fail_identify, error}, _from, state),
    do: {:reply, :ok, %{state | identified: error}}

  def handle_call({:exit_after_next_open, reason}, _from, state),
    do: {:reply, :ok, %{state | exit_after_open: {:exit, reason}}}

  def handle_call({:set_displays, displays}, _from, state),
    do: {:reply, :ok, %{state | displays: displays}}

  def handle_call(:displays, _from, %{displays: {:error, _reason} = error} = state),
    do: {:reply, error, state}

  def handle_call(:displays, _from, state), do: {:reply, {:ok, state.displays}, state}

  def handle_call(:focused, _from, state), do: {:reply, state.focused, state}

  def handle_call({:answer_question, id, answer}, _from, state) do
    send(state.follower, {:hob_question_answered, id, answer})
    {:reply, :ok, state}
  end

  def handle_call({:quit_answer, answer}, _from, state) do
    notify(state, {:hob_fake, :quit_answer, answer})
    {:reply, :ok, state}
  end

  def handle_call(:user_leaves, _from, state), do: {:reply, :ok, focus(state, nil)}

  def handle_call(:windows, _from, state) do
    windows =
      Map.new(state.windows, fn {id, window} ->
        {id,
         window
         |> Map.take([:options, :frame, :open?])
         |> Map.merge(%{queued: length(window.queue), log_length: length(window.log)})}
      end)

    {:reply, windows, state}
  end

  def handle_call({:log, id}, _from, state) do
    {:reply, Enum.reverse(state.windows[id].log), state}
  end

  def handle_call({:handled, id, event_id}, _from, state) do
    {:reply, :ok, put(state, log(state.windows[id], {:handled, event_id}))}
  end

  def handle_call({:open, id, options, frame, notify}, _from, state) do
    window = state.windows[id]

    # Checked where the ID is noted, as the contract says.
    cond do
      match?(%{open?: true, keeper: nil}, window) -> {:reply, {:error, :already_open}, state}
      not Process.alive?(notify) -> {:reply, {:error, :notify_is_dead}, state}
      match?(%{open?: true}, window) -> take_over(window, frame, notify, state)
      true -> open_window(id, options, frame, notify, window, state)
    end
  end

  def handle_call({:window, id, request}, {caller, _tag}, state) do
    case state.windows[id] do
      %{open?: true, notify: notify} when caller != notify and is_drain_or_update(request) ->
        {:reply, {:error, :unknown_window}, state}

      %{open?: true} = window ->
        request = with_caller(request, caller, window)

        case failure(request, window) do
          nil ->
            {reply, window} = handle_request(request, window, state)
            {:reply, reply, state |> put(window) |> move_focus(request, id)}

          {reason, window} ->
            {:reply, {:error, reason}, put(state, refused(request, window, state))}
        end

      _closed ->
        {:reply, {:error, :unknown_window}, state}
    end
  end

  defp open_window(id, options, frame, notify, closed, state) do
    window = %{
      id: id,
      options: options,
      notify: notify,
      # Who keeps the window while it has no process.
      keeper: nil,
      frame: frame,
      open?: true,
      queue: [],
      drained: 0,
      inject: [],
      failures: %{},
      log: if(closed, do: closed.log, else: [])
    }

    notify(state, {:hob_fake, :open, id, frame, 0})
    reply = if state.exit_after_open, do: {:ok, state.exit_after_open}, else: :ok
    {:reply, reply, put(%{state | exit_after_open: nil}, log(window, {:open, frame}))}
  end

  defp take_over(window, frame, notify, state) do
    notify(state, {:hob_fake, :take_over, window.id, frame, window.drained})
    window = %{window | notify: notify, keeper: nil, frame: frame}
    {:reply, :ok, put(state, log(window, {:take_over, frame}))}
  end

  defp failure(request, window) do
    operation = if is_tuple(request), do: elem(request, 0), else: request

    case window.failures do
      %{^operation => {:once, reason}} -> {reason, heal_window(window, operation)}
      %{^operation => {:always, reason}} -> {reason, window}
      _ -> nil
    end
  end

  defp heal_window(window, operation),
    do: %{window | failures: Map.delete(window.failures, operation)}

  defp refused({:update, frame}, window, state) do
    notify(state, {:hob_fake, :refused, window.id})
    log(window, {:refused, frame, window.drained})
  end

  defp refused(_request, window, _state), do: window

  defp move_focus(state, {:close, _by}, id) do
    others = for {other, %{open?: true}} <- state.windows, other not in state.focus, do: other
    before = List.delete(state.focus, id)
    state = %{state | focus: before}
    if state.focused == id, do: focus(state, List.first(before ++ others)), else: state
  end

  defp move_focus(state, request, id) when request in [:focus, :user_focus],
    do: focus(%{state | focus: [id | List.delete(state.focus, id)]}, id)

  defp move_focus(state, _request, _id), do: state

  defp focus(%{focused: id} = state, id), do: state

  defp focus(state, id) do
    if state.follower, do: send(state.follower, {:hob_focus, id})
    %{state | focused: id}
  end

  defp with_caller(:close, caller, window), do: {:close, closed_by(caller, window)}
  defp with_caller(:keep, caller, _window), do: {:keep, caller}
  defp with_caller(request, _caller, _window), do: request

  defp close_left_behind(state) do
    left_behind =
      for {id, window} <- state.windows, window.open?, not Process.alive?(window.notify), do: id

    Enum.reduce(left_behind, state, &close_window(&2, &1, :other))
  end

  defp close_window(state, id, by) do
    {:ok, window} = handle_request({:close, by}, state.windows[id], state)
    state |> put(window) |> move_focus({:close, by}, id)
  end

  defp closed_by(caller, window), do: if(caller == window.notify, do: :window, else: :other)

  defp handle_request({:push, {:window, :close_request}}, %{keeper: keeper} = window, _state)
       when keeper != nil do
    send(keeper, {:hob_close_request, window.id})
    {:ok, window}
  end

  defp handle_request({:push, event}, %{keeper: keeper} = window, _state) when keeper != nil,
    do: {:ok, log(window, {:unheard, event})}

  defp handle_request({:push, event}, window, state) do
    if event == {:window, :close_request} and state.follower != nil,
      do: send(state.follower, {:hob_close_clicked, window.id})

    {:ok, enqueue(event, window)}
  end

  defp handle_request({:ask_unanswered, texts}, window, state) do
    notify(state, {:hob_fake, :question, window.id, texts})
    {:ok, log(window, {:question, texts})}
  end

  defp handle_request({:keep, keeper}, window, _state) do
    if Process.alive?(window.notify),
      do: {{:error, :process_is_alive}, window},
      else: {:ok, keep_window(keeper, window)}
  end

  defp handle_request({:inject, events}, window, _state) do
    {:ok, %{window | inject: window.inject ++ events}}
  end

  defp handle_request({:fail, operation, reason}, window, _state) do
    {:ok, put_in(window.failures[operation], reason)}
  end

  defp handle_request({:heal, operation}, window, _state),
    do: {:ok, heal_window(window, operation)}

  defp handle_request(:user_focus, window, _state), do: {:ok, window}

  defp handle_request(:focus, window, state) do
    notify(state, {:hob_fake, :focus, window.id})
    {:ok, log(window, :focus)}
  end

  defp handle_request({:asked, request}, window, state) do
    notify(state, {:hob_fake, :asked, window.id, request})
    {:ok, log(window, {:asked, request})}
  end

  defp handle_request({:focus_element, id}, window, state) do
    notify(state, {:hob_fake, :focus_element, window.id, id})
    {:ok, log(window, {:focus_element, id})}
  end

  defp handle_request(:drain, window, _state) do
    events = Enum.reverse(window.queue)

    drained =
      log(
        %{window | queue: [], inject: [], drained: window.drained + length(events)},
        {:drain, events}
      )

    {{:ok, events}, Enum.reduce(window.inject, drained, &enqueue/2)}
  end

  defp handle_request({:update, frame}, window, state) do
    notify(state, {:hob_fake, :update, window.id, frame, window.drained})
    {:ok, log(%{window | frame: frame}, {:update, frame, window.drained})}
  end

  defp handle_request({:close, by}, window, state) do
    dropped = Enum.reverse(window.queue)
    notify(state, {:hob_fake, :close, window.id, dropped})
    {:ok, log(%{window | open?: false, queue: [], inject: []}, {:close, dropped, by})}
  end

  defp keep_window(keeper, window) do
    dropped = Enum.reverse(window.queue)
    if {:window, :close_request} in dropped, do: send(keeper, {:hob_close_request, window.id})
    drained = window.drained + length(dropped)
    window = %{window | keeper: keeper, queue: [], inject: [], drained: drained}
    log(window, {:keep, dropped})
  end

  # The notice goes out only as the queue stops being empty.
  defp enqueue(event, window) do
    if window.queue == [], do: send(window.notify, {:hob_events, window.id})
    log(%{window | queue: [event | window.queue]}, {:push, event})
  end

  defp put(state, window), do: put_in(state.windows[window.id], window)
  defp log(window, entry), do: %{window | log: [entry | window.log]}

  defp notify(%{subscriber: nil}, _message), do: :ok
  defp notify(%{subscriber: subscriber}, message), do: send(subscriber, message)
end
