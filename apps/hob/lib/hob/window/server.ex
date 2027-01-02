defmodule Hob.Window.Server do
  @moduledoc """
  The process behind one open window. It owns the window's `Hob.Socket` and drains its
  native events.

  `Hob.Native` counts a tree as drawn after every event drained so far. So everything drained
  is handled before a tree is sent, and nothing else runs in between.

  A drained batch renders once, with what all its events changed. If that can't be rendered,
  the window goes back to the newest state in the batch that can: one bad click doesn't take
  the typing before it along.

  An unchanged tree isn't sent, except after a `{:change, tag, value}` and a new UI scale. A native
  input keeps what the user typed until a tree answers it, so a handler that refuses an edit by
  changing nothing still has to be heard.

  A tree the native side didn't take is sent again by itself, for about three seconds. What is
  sent is always the newest one, and nothing is drained for it, so it claims no event that
  wasn't handled.

  Unlike `Mob.Screen.Server`, a callback that raises doesn't end the process, because that
  would lose unsaved assigns. `mount/2` runs after `start_link/1` has returned, so a slow one
  holds up nobody else.
  """

  use GenServer, restart: :temporary

  require Logger

  alias Hob.Element.Name
  alias Hob.Event.Tag
  alias Hob.Inspector.DialogAnswers
  alias Hob.Socket
  alias Hob.Window.Async
  alias Hob.Window.CrashReport
  alias Hob.Window.External
  alias Hob.Window.FixedColors
  alias Hob.Window.Overflow
  alias Hob.Window.Pictures
  alias Hob.Window.Place
  alias Hob.Window.Resting
  alias Hob.Window.Shortcuts
  alias Hob.Window.Tree

  defstruct [
    :module,
    :window_id,
    :name,
    :coordinator,
    :native,
    :socket,
    :read_menus,
    :dev_warnings,
    # Whether the app did when this process started.
    :follows_system?,
    # The last description from menus/1 and what was read from it, `{described, menus, problems}`:
    # reading takes far longer than comparing.
    :menus_read,
    # The same of shortcuts/1, `{described, menus, shortcuts, problems}`. A menu item keeps its key.
    :shortcuts_read,
    # Where the window is, if that is to be remembered (`Hob.Window.Place`).
    :place,
    # What the current state looks like; nil until the window is open.
    :frame,
    # The native side must be sent `frame` even if it hasn't changed.
    send_due?: false,
    # The next try to send it, as `{ref, delays after it}`.
    retry: nil,
    # The tries have run out and that was logged. Forgotten once an update works.
    gave_up?: false,
    # The native side doesn't know this window any more.
    gone?: false,
    # The problems with the menus and shortcuts that were logged.
    problems: MapSet.new(),
    open?: false,
    # The dialogs for files that are open, as `{kind, tag}`.
    dialogs: MapSet.new(),
    # The answers an agent had queued for dialogs that the callback asked for. They are events, handled
    # as soon as it is done.
    agents_answers: [],
    # When each link or file was last handed to the system, by `{kind, target}`, in ms.
    handed_over: %{},
    # Whether the requests of the callback that closes it are being carried out.
    closing?: false,
    # What is being checked before that, by reference.
    checking: %{},
    # The pictures in `frame`, and whether the garbage of one that has gone is to be collected.
    pictures: MapSet.new(),
    collect_due?: false,
    # Who is told what the window handled (`Hob.Windows.observe/2`).
    observers: [],
    # The callback that runs was given what a person typed into a masked field.
    masked?: false,
    # Whose windows these are, for the tasks that outlive this one (`Hob.Window.Finishing`).
    app: nil,
    tasks: %{}
  ]

  # A process that waits this long collects its garbage and hibernates. That also lets go of
  # pictures it dropped without ever showing them (`Hob.Window.Pictures`).
  @hibernate_after_ms 1_000

  @external External.kinds()
  # The same link or file asked for again within this time opens once.
  @once_within_ms 1_000

  # How long to wait before each new try of an update that failed.
  @retry_delays_ms [50, 100, 200, 400, 800, 1_600]

  @doc """
  Starts a window's process, linked to its coordinator, which is the caller.

  It reports to the coordinator, always before it exits:

    * `{:hob_window_opened, id, pid}` or `{:hob_window_failed, id, pid, reason}`, once;
    * `{:hob_window_request, request}` for what a callback asked of other windows;
    * `{:hob_close_asked, id, pid, ref}` when the close button asks it to close;
    * `{:hob_close_refused, id, pid, ref}`, if it won't, for the button and `ask_to_close/2`;
    * `{:hob_window_closed, id, pid}` once it is certain to end for good;
    * `{:hob_window_crashed, id, pid, reason}` before its `terminate/2` runs after a crash.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, hibernate_after: @hibernate_after_ms)

  @doc """
  Asks for the window's assigns, tree, menus and number of running tasks. The answer comes
  to `:gen_server.receive_response/2`, so several windows can be asked at once.
  """
  @spec request_info(pid()) :: :gen_server.request_id()
  def request_info(pid), do: :gen_server.send_request(pid, :info)

  @doc "Says who is told from now on what the window handles (`Hob.Windows.observe/2`)."
  @spec observed_by(pid(), [pid()]) :: :ok
  def observed_by(pid, observers), do: GenServer.cast(pid, {:observed_by, observers})

  @doc "Sends the tree there is once more, so that the native side draws a frame."
  @spec draw_again(pid()) :: :ok
  def draw_again(pid), do: GenServer.cast(pid, :draw_again)

  @doc "Has the window render again, with the code there is now, and sends the tree in any case."
  @spec render_again(pid()) :: :ok
  def render_again(pid), do: GenServer.cast(pid, :render_again)

  @doc """
  Asks the window to close, through its `handle_close/1`.

  Native events already queued are handled first: what the user typed before the request
  may be why the window refuses.
  """
  @spec ask_to_close(pid(), reference()) :: :ok
  def ask_to_close(pid, ref), do: GenServer.cast(pid, {:close_request, ref})

  @doc """
  Asks whether the window may close, through its `handle_close/1`, without closing it: the app quits
  only if every window agrees. The answer is `{:hob_quit_answer, window_id, pid, ref, answer}`,
  `:agreed` or `:refused`, to the coordinator.
  """
  @spec ask_to_quit(pid(), reference()) :: :ok
  def ask_to_quit(pid, ref), do: GenServer.cast(pid, {:quit_request, ref})

  # ── GenServer callbacks ───────────────────────────────────────────────────

  # As in mob, every callback that can run app code redacts its failure here, before it
  # becomes the exit reason that OTP and the coordinator log.

  @impl GenServer
  def init(opts) do
    # Without this the coordinator's exit would kill the window before terminate/2.
    Process.flag(:trap_exit, true)

    {mount, opts} = Keyword.split(opts, [:args, :options])
    state = struct!(__MODULE__, opts)
    CrashReport.show_reasons(state.dev_warnings)
    socket = Socket.new(state.module, window_id: state.window_id, name: state.name)

    {:ok, %{state | socket: socket}, {:continue, {:open, Map.new(mount)}}}
  end

  @impl GenServer
  def handle_continue({:open, mount}, state) do
    case open(mount, state) do
      {:ok, requests, state} ->
        tell_frame(state)
        tell_step([], state)
        send(state.coordinator, {:hob_window_opened, state.window_id, self()})
        requests |> perform(state) |> shown()

      {:closed, requests, state} ->
        {:stop, :normal, perform(requests, state)}

      # The coordinator tells whoever opened the window. A shutdown reason keeps OTP from
      # logging it a second time.
      {:error, reason} ->
        send(state.coordinator, {:hob_window_failed, state.window_id, self(), reason})
        {:stop, {:shutdown, :open_failed}, state}
    end
  end

  @impl GenServer
  def handle_call(:info, _from, state) do
    frame = state.frame || %{tree: nil, menus: nil, shortcuts: []}

    {:reply,
     %{
       assigns: state.socket.assigns,
       tree: frame.tree,
       menus: frame.menus,
       shortcuts: frame.shortcuts,
       async_count: map_size(state.tasks),
       checking: map_size(state.checking)
     }, state}
  end

  def handle_call(request, _from, state), do: unknown_request("call", request, state)

  @impl GenServer
  def handle_cast({:quit_request, ref}, state) do
    case state.native.drain(state.window_id) do
      {:ok, events} -> handle_inputs(native_inputs(events) ++ [{:quit, ref}], events, state)
      {:error, reason} -> drain_failed(reason, state)
    end
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  def handle_cast({:close_request, ref}, state) do
    with {:ok, events} <- state.native.drain(state.window_id),
         {:noreply, state} <-
           handle_inputs(native_inputs(events) ++ [:close], events, state) do
      send(state.coordinator, {:hob_close_refused, state.window_id, self(), ref})
      {:noreply, state}
    else
      {:error, reason} -> drain_failed(reason, state)
      {:stop, reason, state} -> {:stop, reason, state}
    end
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  # They start with what is there. Before the window is open there is nothing yet.
  def handle_cast({:observed_by, observers}, state) do
    state = %{state | observers: observers}

    if state.frame do
      tell_frame(state)
      tell_step([], state)
    end

    {:noreply, state}
  end

  def handle_cast(request, %{frame: nil} = state) when request in [:draw_again, :render_again],
    do: {:noreply, state}

  def handle_cast(:draw_again, state),
    do: shown(send_frame(state.frame, %{state | send_due?: true}))

  def handle_cast(:render_again, state) do
    state = show([{state.socket, []}], %{state | send_due?: true})
    tell_step([], state)
    shown(state)
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  def handle_cast(request, state), do: unknown_request("cast", request, state)

  # Crashing on it would cost the window its unsaved assigns.
  defp unknown_request(kind, request, state) do
    Logger.error(
      "[hob] window #{inspect(CrashReport.name(state.name))} (#{state.window_id}) was sent a #{kind} it doesn't know, " <>
        "#{inspect(CrashReport.message(request))}; send it a message instead"
    )

    {:noreply, state}
  end

  @impl GenServer
  def handle_info({:hob_events, id}, %{window_id: id} = state) do
    case state.native.drain(id) do
      # A close request got to them first.
      {:ok, []} -> {:noreply, state}
      {:ok, events} -> events |> native_inputs() |> handle_inputs(events, state)
      {:error, reason} -> drain_failed(reason, state)
    end
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  def handle_info({:hob_retry_update, ref}, state) do
    case state.retry do
      {^ref, delays} -> shown(send_frame(state.frame, %{state | retry: nil}, delays))
      # An update has worked since.
      _other -> {:noreply, state}
    end
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  def handle_info(:hob_save_place, state),
    do: {:noreply, %{state | place: Place.save(state.place)}}

  def handle_info({:hob_checked, ref, checked}, state) do
    {{kind, target, tag}, checking} = Map.pop!(state.checking, ref)
    state = hand_over(checked, {kind, target, tag}, %{state | checking: checking})
    handle_inputs([], [], state)
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  def handle_info(:hob_collect, state) do
    :erlang.garbage_collect()
    {:noreply, %{state | collect_due?: false}}
  end

  def handle_info(message, state) do
    case Async.handle_message(message, state.tasks) do
      :unknown -> handle_message(message, state)
      :dropped -> {:noreply, state}
      {:deliver, name, outcome, tasks} -> handle_async(name, outcome, %{state | tasks: tasks})
    end
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  @impl GenServer
  def terminate(reason, state) do
    if state.open? do
      # The app's terminate/2 may take its time. The coordinator sees to it that it ends, and
      # has to know the reason by then: OTP only logs it afterwards.
      reason = CrashReport.reason(reason)
      stopped? = CrashReport.stopped?(reason)

      if stopped?,
        do: send(state.coordinator, {:hob_window_closed, state.window_id, self()}),
        else: send(state.coordinator, {:hob_window_crashed, state.window_id, self(), reason})

      # After a crash the coordinator keeps the window for the next process, or closes it.
      if stopped? or not Process.alive?(state.coordinator), do: close_native(state)
    end
  catch
    kind, crash -> CrashReport.reraise(kind, crash, __STACKTRACE__)
  after
    # Before the app cleans up, or a task could still write what terminate/2 is saving.
    tell_of_ended(Async.ending(state.tasks), reason, state)
    Async.stop_all(state.tasks)
    if state.frame, do: run_terminate(CrashReport.returned(reason), state)
    Place.save(state.place)
    if state.open?, do: close_if_alone(state)
    CrashReport.scrub_process()
  end

  defp tell_of_ended([], _reason, _state), do: :ok

  defp tell_of_ended(names, reason, state) do
    if CrashReport.stopped?(reason) do
      tell(state, {:tasks_ended, names})
      send(state.coordinator, {:hob_tasks_ended, state.name, names})
    end
  end

  @impl GenServer
  def format_status(status), do: CrashReport.format_status(status, summary(status[:state]))

  defp summary(%__MODULE__{} = state) do
    state
    |> Map.take([:module, :window_id, :open?])
    |> Map.put(:name, CrashReport.name(state.name))
    |> Map.put(:assigns, Map.new(state.socket.assigns, fn {key, _value} -> {key, :redacted} end))
  end

  defp summary(_state), do: %{}

  # ── Opening and ending ────────────────────────────────────────────────────

  defp open(%{args: args, options: options}, state) do
    with {:ok, socket} <- mount(state, args) do
      {requests, socket} = Socket.take_requests(socket)
      state = %{state | socket: socket}

      if closes_self?(requests, state) do
        # It closed itself in mount/2, so it is never shown.
        {:closed, without_tasks(requests), state}
      else
        open_native(requests, options, state)
      end
    end
    |> CrashReport.error()
  catch
    kind, reason ->
      tell(state, {:failed, :open, [], {kind, reason, __STACKTRACE__}})
      {:error, CrashReport.caught(kind, reason, __STACKTRACE__)}
  end

  defp open_native(requests, options, state) do
    {frame, read} = frame(state.socket.assigns, state)

    {options, place} = Place.restore(options, state.native)

    options = if state.dev_warnings, do: Map.put(options, :tells_overflow, true), else: options

    with :ok <- state.native.open(state.window_id, options, frame, self()) do
      state =
        %{state | place: place} |> Map.merge(read) |> warn_of_problems() |> warn_of_colors(frame)

      {:ok, requests, %{state | open?: true, frame: frame, pictures: Pictures.shown(frame.tree)}}
    end
  end

  defp mount(state, args) do
    if Code.ensure_loaded?(state.module) and function_exported?(state.module, :mount, 2) do
      case state.module.mount(args, state.socket) do
        {:ok, %Socket{} = socket} -> {:ok, socket}
        {:error, reason} -> {:error, reason}
        _other -> {:error, {:bad_return_value, :mount}}
      end
    else
      {:ok, Socket.assign(state.socket, args)}
    end
  end

  # The notice is used up and the queue isn't empty, so no other would come and the window
  # would be deaf for good. The coordinator opens it again.
  defp drain_failed(reason, state) do
    {:stop, {:drain_failed, CrashReport.reason(reason)}, state}
  end

  defp close_native(state) do
    with {:error, reason} when reason != :unknown_window <- state.native.close(state.window_id) do
      {reason, metadata} = CrashReport.report(fn -> CrashReport.format(reason) end)

      Logger.warning(
        "[hob] window #{inspect(CrashReport.name(state.name))} (#{state.window_id}) did not close: " <>
          reason,
        metadata
      )
    end
  end

  # The coordinator may go while this process ends. The next one closes the windows without a
  # process, but this one still has its own then. So somebody looks once it has none: if the
  # coordinator is gone by then nobody else will close it, and if it goes later, the next one does.
  defp close_if_alone(state) do
    window = Map.take(state, [:native, :window_id, :name])
    {process, coordinator} = {self(), state.coordinator}
    shown? = CrashReport.reasons_shown?()

    spawn(fn ->
      CrashReport.show_reasons(shown?)
      monitor = Process.monitor(process)

      receive do
        {:DOWN, ^monitor, :process, ^process, _reason} ->
          unless Process.alive?(coordinator), do: close_native(window)
      end
    end)
  end

  defp run_terminate(reason, state) do
    if function_exported?(state.module, :terminate, 2),
      do: state.module.terminate(reason, state.socket)
  catch
    kind, crash ->
      tell(state, {:failed, :terminate, [reason], {kind, crash, __STACKTRACE__}})

      stacktrace = __STACKTRACE__

      {failure, metadata} =
        CrashReport.report(fn -> CrashReport.format_caught(kind, crash, stacktrace) end)

      Logger.error(
        "[hob] window #{inspect(state.module)} terminate/2 failed: " <> failure,
        metadata
      )
  end

  # ── Messages ──────────────────────────────────────────────────────────────

  # This process traps exits, so a linked process that ends is a message here.
  defp handle_message({:EXIT, _pid, :normal}, state), do: {:noreply, state}

  defp handle_message({:EXIT, pid, reason} = message, state) do
    {reason, metadata} = CrashReport.report(fn -> CrashReport.format(reason) end)

    Logger.warning(
      "[hob] window #{inspect(state.module)}: linked process #{inspect(pid)} exited: " <> reason,
      metadata
    )

    handle_inputs([{:message, message}], [], state)
  end

  defp handle_message(message, state), do: handle_inputs([{:message, message}], [], state)

  defp handle_async(name, outcome, state) do
    handle_inputs([{:async, name, outcome}], [], state)
  end

  # ── Handling and rendering ────────────────────────────────────────────────

  defp native_inputs(events) do
    events
    |> Enum.reject(&match?({:window, :overflow, _excess}, &1))
    |> Enum.map(fn
      {:window, :close_request} -> :close_button
      {:window, :focus_missed, id} -> {:focus_missed, id}
      {kind, nil, answer} when kind in @external -> {:untagged, kind, answer}
      {:masked, event} -> {:masked, event}
      event -> {:message, event}
    end)
  end

  # Handles every input, then renders once. `events` are the native events among them.
  defp handle_inputs(inputs, events, state) do
    if Enum.any?(events, &match?({:masked, _event}, &1)),
      do: CrashReport.without_reasons(fn -> handle_all(inputs, events, state) end),
      else: handle_all(inputs, events, state)
  end

  defp handle_all(inputs, events, state) do
    {overflows, events} = Enum.split_with(events, &match?({:window, :overflow, _excess}, &1))
    Enum.each(overflows, &warn_of_overflow(&1, state))

    state = %{
      state
      | send_due?: state.send_due? or Enum.any?(events, &answered?/1),
        place: Place.note(state.place, events),
        dialogs: Enum.reduce(events, state.dialogs, &answered/2)
    }

    inputs |> run([], state) |> finish(events, state)
  end

  defp finish({:open, steps}, events, state) do
    state = show(steps, state)
    tell_step(events, state)
    shown(state)
  end

  defp finish({:closing, steps, unhandled}, events, state) do
    state = close(steps, unhandled, state)
    left = Enum.count(unhandled, &(&1 == :close_button or event?(&1)))
    tell_step(Enum.drop(events, -left), state)
    {:stop, :normal, state}
  end

  # The answer comes last: a window that handle_close/1 opened is asked too.
  defp finish({:quit, outcome, ref, answer}, events, state) do
    result = finish(outcome, events, state)
    send(state.coordinator, {:hob_quit_answer, state.window_id, self(), ref, answer})
    result
  end

  defp answered({kind, tag, _answer}, dialogs)
       when kind in [:open_files, :open_folders, :save_file],
       do: MapSet.delete(dialogs, {kind, tag})

  defp answered(_event, dialogs), do: dialogs

  # A window that is gone stops at once: what is still in its mailbox would run for nothing.
  defp shown(%{gone?: true} = state), do: {:stop, {:update_failed, :unknown_window}, state}

  defp shown(%{agents_answers: [_ | _] = answers} = state),
    do: answers |> native_inputs() |> handle_inputs(answers, %{state | agents_answers: []})

  defp shown(state), do: {:noreply, state}

  defp answered?({:masked, event}), do: answered?(event)
  defp answered?({:change, _tag, _value}), do: true
  # The native side needs the tree again to draw it at the new scale.
  defp answered?({:window, :ui_scale, _scale}), do: true
  defp answered?(_event), do: false

  # Runs one callback per input. `steps` are the sockets they returned with the requests in
  # them, newest first; an input that failed or went unhandled leaves no step.
  defp run([], steps, _state), do: {:open, steps}

  # The answer may rest on the state, so it has to be one the window really is in.
  defp run([:close | rest], steps, state) do
    run_one(:close, rest, drawable(steps, state), state)
  end

  # The coordinator knows while the window is being asked: if its process dies of that, the
  # user has still asked for it to close.
  defp run([:close_button | rest], steps, state) do
    ref = make_ref()
    send(state.coordinator, {:hob_close_asked, state.window_id, self(), ref})
    run_one(:close, [{:close_refused, ref} | rest], drawable(steps, state), state)
  end

  # Asked like a close, but whatever the answer the window stays, in the state it returned. It is the
  # last of its inputs.
  defp run([{:quit, ref}], steps, state) do
    steps = drawable(steps, state)
    result = call(:close, newest_socket(steps, state), state)
    answer = if match?({:close, _socket}, result), do: :agreed, else: :refused

    outcome =
      case result do
        {_close_or_keep, socket} -> keep(socket, [], steps, state)
        :ignore -> {:open, steps}
      end

    {:quit, outcome, ref, answer}
  end

  defp run([{:close_refused, ref} | rest], steps, state) do
    send(state.coordinator, {:hob_close_refused, state.window_id, self(), ref})
    run(rest, steps, state)
  end

  defp run([{:focus_missed, id} | rest], steps, state) do
    warn_of_missed_focus(id, state)
    run(rest, steps, state)
  end

  defp run([{:untagged, kind, answer} | rest], steps, state) do
    log_not_opened(kind, nil, answer, state)
    run(rest, steps, state)
  end

  defp run([input | rest], steps, state), do: run_one(input, rest, steps, state)

  defp run_one(input, rest, steps, state) do
    socket = newest_socket(steps, state)

    case call(input, socket, state) do
      {:keep, socket} ->
        keep(socket, rest, steps, state)

      {:close, socket} ->
        {requests, socket} = Socket.take_requests(socket)
        {:closing, [{socket, [{:close_window, :self} | requests]} | steps], rest}

      :ignore ->
        run(rest, steps, state)
    end
  end

  defp keep(socket, rest, steps, state) do
    {requests, socket} = Socket.take_requests(socket)
    steps = [{socket, requests} | steps]

    if closes_self?(requests, state),
      do: {:closing, steps, rest},
      else: run(rest, steps, state)
  end

  defp newest_socket([{socket, _requests} | _older], _state), do: socket
  defp newest_socket([], state), do: state.socket

  # Only what a kept step asked for is carried out: a discarded one leaves nothing behind.
  defp show(steps, state) do
    case newest_drawable(steps, state) do
      {{frame, read}, [{socket, _requests} | _older] = kept} ->
        state =
          %{state | socket: socket}
          |> Map.merge(read)
          |> warn_of_problems()
          |> warn_of_colors(frame)

        kept |> requests() |> urgent_first() |> perform(send_frame(frame, state))

      {nil, []} ->
        send_frame(state.frame, state)
    end
  end

  # Of the announcements the assertive ones, which don't wait for the others to be said.
  defp urgent_first(requests) do
    {said, others} = Enum.split_with(requests, &(elem(&1, 0) == :announce))
    others ++ Enum.sort_by(said, &(elem(&1, 2) != :assertive))
  end

  defp drawable(steps, state) do
    {_frame, kept} = newest_drawable(steps, state)
    kept
  end

  defp newest_drawable([], _state), do: {nil, []}

  defp newest_drawable([{socket, _requests} | older] = steps, state) do
    case render(socket.assigns, state) do
      {:ok, frame} ->
        {frame, steps}

      {:error, {failure, metadata}} ->
        Logger.error(
          "[hob] window #{inspect(state.module)} render/1, menus/1 or shortcuts/1 failed; " <>
            "keeping the state before it: " <> failure,
          metadata
        )

        newest_drawable(older, state)
    end
  end

  defp render(assigns, state) do
    {:ok, frame(assigns, state)}
  catch
    kind, reason ->
      tell(state, {:failed, :render, [], {kind, reason, __STACKTRACE__}})
      stacktrace = __STACKTRACE__
      {:error, CrashReport.report(fn -> CrashReport.format_caught(kind, reason, stacktrace) end)}
  end

  # The frame, and what was read from the descriptions for it, to be kept in the state.
  defp frame(assigns, %{module: module} = state) do
    {_described, menus, _problems} =
      menus_read = read_menus(describe(module, :menus, assigns), state)

    {_described, _menus, shortcuts, _problems} =
      shortcuts_read = read_shortcuts(describe(module, :shortcuts, assigns), menus, state)

    frame = %{tree: Tree.encode(module.render(assigns)), menus: menus, shortcuts: shortcuts}

    {Resting.rest(frame), %{menus_read: menus_read, shortcuts_read: shortcuts_read}}
  end

  defp describe(module, callback, assigns) do
    if function_exported?(module, callback, 1), do: apply(module, callback, [assigns]), else: []
  end

  defp read_menus(described, %{menus_read: {described, _menus, _problems} = read}), do: read

  defp read_menus(described, state) do
    {menus, problems} = state.read_menus.(described)
    {described, menus, problems}
  end

  defp read_shortcuts(described, menus, %{shortcuts_read: {described, menus, _, _} = read}),
    do: read

  defp read_shortcuts(described, menus, _state) do
    {shortcuts, problems} = Shortcuts.normalize(described, menus)
    {described, menus, shortcuts, problems}
  end

  defp warn_of_problems(%{dev_warnings: true} = state) do
    {_described, _menus, in_menus} = state.menus_read
    {_described, _menus, _shortcuts, in_shortcuts} = state.shortcuts_read

    problems =
      problems("menus/1", in_menus, &Hob.Menu.explain/1) ++
        problems("shortcuts/1", in_shortcuts, &Shortcuts.explain/1)

    for problem <- problems, problem not in state.problems do
      Logger.warning(
        "[hob] window #{inspect(state.module)} (#{inspect(state.name)}) has a problem in " <>
          problem
      )
    end

    %{state | problems: MapSet.union(state.problems, MapSet.new(problems))}
  end

  defp warn_of_problems(state), do: state

  defp warn_of_colors(%{dev_warnings: true, follows_system?: true} = state, frame)
       when frame != state.frame do
    new = frame.tree |> FixedColors.problems() |> Map.drop(MapSet.to_list(state.problems))

    for {_class, problem} <- new,
        do: Logger.warning("[hob] window #{inspect(state.module)}: #{problem}")

    %{state | problems: MapSet.union(state.problems, MapSet.new(Map.keys(new)))}
  end

  defp warn_of_colors(state, _frame), do: state

  # Only a window that was opened with `tells_overflow` hears of it.
  defp warn_of_overflow({:window, :overflow, excess}, state) do
    for sentence <- Overflow.sentences(state.frame.tree, excess),
        do: Logger.warning("[hob] window #{inspect(state.module)}: #{sentence}")
  end

  defp problems(callback, problems, explain) do
    told = if proper_list?(problems), do: problems, else: [problems]
    told |> Enum.map(&"#{callback}: #{problem(&1, explain)}") |> Enum.uniq()
  end

  # Where it is and what kind, never the text: a label comes from the assigns. A problem that is
  # told wrongly must not cost the window its menus.
  defp problem({path, kind}, explain) when is_atom(kind) do
    place =
      if path != [] and proper_list?(path) and Enum.all?(path, &is_integer/1),
        do: ", at #{Enum.join(path, " > ")} counted from 0"

    case explain.(kind) do
      nil -> "#{kind}#{place}"
      sentence -> "#{kind}#{place}. #{sentence}"
    end
  end

  defp problem(_other, _explain), do: "one that is not told as {path, kind}"

  defp proper_list?(term), do: is_list(term) and not List.improper?(term)

  defp send_frame(frame, state, delays \\ @retry_delays_ms)

  defp send_frame(frame, %{frame: current, send_due?: false} = state, _delays)
       when frame === current,
       do: state

  defp send_frame(frame, state, delays) do
    state = let_go_of_pictures(frame, state)

    case state.native.update(state.window_id, frame) do
      :ok ->
        state = %{state | frame: frame, send_due?: false, retry: nil, gave_up?: false}
        tell_frame(state)
        state

      {:error, :unknown_window} ->
        %{state | frame: frame, gone?: true}

      {:error, reason} ->
        retry_update(%{state | frame: frame, send_due?: true}, delays, reason)
    end
  end

  defp let_go_of_pictures(frame, state) do
    shown = Pictures.shown(frame.tree)
    due? = state.collect_due? or Pictures.collect_later?(state.pictures, shown)
    %{state | pictures: shown, collect_due?: due?}
  end

  # A try that is planned already will send this frame.
  defp retry_update(%{retry: {_ref, _delays}} = state, _again, _reason), do: state

  defp retry_update(state, [delay | later], _reason) do
    ref = make_ref()
    Process.send_after(self(), {:hob_retry_update, ref}, delay)
    %{state | retry: {ref, later}}
  end

  defp retry_update(state, [], reason) do
    unless state.gave_up? do
      {reason, metadata} = CrashReport.report(fn -> CrashReport.format(reason) end)

      Logger.error(
        "[hob] window #{inspect(CrashReport.name(state.name))} (#{state.window_id}) could not be updated and " <>
          "shows an old state until its next change: " <> reason,
        metadata
      )
    end

    %{state | gave_up?: true}
  end

  # ── Requests ──────────────────────────────────────────────────────────────

  defp requests(steps) do
    steps |> Enum.reverse() |> Enum.flat_map(fn {_socket, requests} -> requests end)
  end

  defp closes_self?(requests, state) do
    Enum.any?(requests, fn
      {:close_window, target} -> self?(target, state)
      _request -> false
    end)
  end

  defp self?(target, state), do: target in [:self, state.window_id, state.name]

  # Nothing is rendered: the window goes. Requests made after closing it follow the news of
  # it, so `close_window(socket) |> open_window(own_name, ...)` opens a new window.
  defp close(steps, unhandled, state) do
    with [_ | _] = events <- Enum.filter(unhandled, &event?/1) do
      Logger.debug(
        "[hob] window #{inspect(CrashReport.name(state.name))} (#{state.window_id}) closed with " <>
          "#{length(events)} drained events unhandled"
      )
    end

    # The closing step needn't be drawable, but what it rests on must. If that isn't, the
    # window still closes, but in the newest state before it that can be drawn, and nothing the
    # closing step changed or asked for besides counts. That it closes the window is only known
    # once it has run, so it can't be started from that state, and running it again would handle
    # its event twice.
    [closing | older] = steps
    kept = drawable(older, state)

    [{socket, _requests} | _older] =
      steps =
      if length(kept) == length(older),
        do: [closing | kept],
        else: [{newest_socket(kept, state), [{:close_window, :self}]} | kept]

    requests = requests(steps)

    for {:ask_for_paths, kind, tag, _options} <- requests,
        do: warn_of_dialog(kind, tag, "as it closed; nobody would hear the answer", state)

    requests |> without_tasks() |> perform(%{state | socket: socket, closing?: true})
  end

  defp event?({kind, _event}), do: kind in [:message, :masked]
  defp event?(_other), do: false

  defp warn_of_dialog(kind, tag, why, state) do
    if state.dev_warnings do
      Logger.warning(
        "[hob] window #{inspect(state.module)} asked for #{kind} with the tag #{inspect(tag)} " <>
          why
      )
    end
  end

  # They would be stopped before they had done anything, and nothing is left to have the focus. A task
  # that finishes is started: deleting something and closing is one step.
  defp without_tasks(requests) do
    Enum.reject(requests, fn
      {:start_async, _name, _fun, on_close} -> on_close == :stop
      request -> elem(request, 0) in [:cancel_async, :focus, :ask_for_paths, :announce]
    end)
  end

  defp perform(requests, state), do: Enum.reduce(requests, state, &perform_one/2)

  defp perform_one({:start_async, name, fun, :stop}, state) do
    %{state | tasks: Async.start(state.tasks, name, fun)}
  end

  defp perform_one({:start_async, name, fun, :finish}, state) do
    key = {state.app, state.name || {:id, state.window_id}, name}
    %{state | tasks: Async.start_finishing(state.tasks, key, fun)}
  end

  defp perform_one({:cancel_async, name, reason}, state) do
    %{state | tasks: Async.cancel(state.tasks, name, reason)}
  end

  defp perform_one({:close_window, target} = request, state) do
    if self?(target, state) do
      # First the news: if closing the native window fails, the window has still decided to go.
      send(state.coordinator, {:hob_window_closed, state.window_id, self()})
      if state.open?, do: close_native(state)
      %{state | open?: false}
    else
      ask_coordinator(request, state)
    end
  end

  # A held key or a double click asks again and again.
  defp perform_one({:open_external, kind, target, tag, options}, state) do
    now = System.monotonic_time(:millisecond)
    recent = Map.filter(state.handed_over, fn {_what, at} -> now - at < @once_within_ms end)

    if is_map_key(recent, {kind, target}) do
      %{state | handed_over: recent}
    else
      state = %{state | handed_over: Map.put(recent, {kind, target}, now)}
      check_external(kind, target, tag, options, state)
    end
  end

  # A disabled field would take the keys and do nothing with them.
  defp perform_one({:focus, id}, state) do
    id = Name.encode(id)

    if disabled?(state.frame.tree, id) do
      warn_of_missed_focus(id, state)
    else
      with {:error, reason} when reason != :unknown_window <-
             state.native.focus_element(state.window_id, id) do
        Logger.warning(
          "[hob] window #{inspect(state.module)} could not give an element the focus: " <>
            CrashReport.format(reason)
        )
      end
    end

    state
  end

  defp perform_one({:ask_for_paths, kind, tag, options}, state) do
    with false <- dialog_open?(kind, tag, state),
         :none <- agents_answer(kind, state),
         :ok <- state.native.ask_for_paths(state.window_id, kind, tag, options) do
      %{state | dialogs: MapSet.put(state.dialogs, {kind, tag})}
    else
      {:ok, answer} ->
        event = {kind, tag, possible(answer, kind, options)}
        %{state | agents_answers: state.agents_answers ++ [event]}

      # As with a key that is held down. hob can't close a dialog, so each would stay.
      true ->
        warn_of_dialog(kind, tag, "while one is open; no second one is shown", state)
        state

      {:error, :unknown_window} ->
        state

      {:error, reason} ->
        # The window waits for an answer.
        send(self(), {kind, tag, {:error, CrashReport.format(reason)}})
        state
    end
  end

  defp perform_one({:announce, text, politeness}, state) do
    with {:error, reason} when reason != :unknown_window <-
           state.native.announce(state.window_id, text, politeness) do
      Logger.warning(
        "[hob] window #{inspect(state.module)} could not have a text announced: " <>
          CrashReport.format(reason)
      )
    end

    state
  end

  defp perform_one({:focus_window, :self}, state) do
    ask_coordinator({:focus_window, state.window_id}, state)
  end

  defp perform_one(request, state), do: ask_coordinator(request, state)

  # Or its answer is there, and the window hasn't heard it yet.
  defp dialog_open?(kind, tag, state) do
    {kind, tag} in state.dialogs or
      Enum.any?(state.agents_answers, &match?({^kind, ^tag, _answer}, &1))
  end

  defp agents_answer(kind, state) do
    answer = DialogAnswers.take(state.coordinator)

    if answer == :none and Hob.Inspector.Server.enabled?() do
      Logger.info(
        "[hob] #{kind}: the inspector has no file_chooser answer queued for this dialog"
      )
    end

    answer
  end

  # The system's dialog gives several only if it may, and no app is written for anything else.
  defp possible({:ok, [_, _ | _] = paths}, kind, %{multiple: false}) do
    reason = "the inspector's answer has #{length(paths)} paths, and this dialog gives one"
    Logger.warning("[hob] #{kind}: #{reason}")
    {:error, reason}
  end

  defp possible(answer, _kind, _options), do: answer

  # A file can be on a drive that doesn't answer, so the window doesn't wait. One that closes has no
  # other moment: the native side takes requests only from the window's process.
  defp check_external(kind, target, tag, options, state) do
    if kind == :open_url or state.closing? do
      kind |> External.check(target, options) |> hand_over({kind, target, tag}, state)
    else
      {window, ref} = {self(), make_ref()}
      spawn(fn -> send(window, {:hob_checked, ref, External.check(kind, target, options)}) end)
      %{state | checking: Map.put(state.checking, ref, {kind, target, tag})}
    end
  end

  defp hand_over({:ok, checked}, {kind, _target, tag}, state) do
    tell(state, {:opened, kind, checked})

    case state.native.open_external(state.window_id, kind, tag, checked) do
      :ok -> state
      {:error, :unknown_window} -> state
      {:error, reason} -> not_opened(kind, nil, tag, CrashReport.reason(reason), state)
    end
  end

  defp hand_over({:error, reason}, {kind, target, tag}, state),
    do: not_opened(kind, target, tag, reason, state)

  defp not_opened(kind, target, nil, reason, state) do
    log_not_opened(kind, target, {:error, reason}, state)
    state
  end

  # As the native side answers, in its turn.
  defp not_opened(kind, _target, tag, reason, state) do
    send(self(), {kind, tag, {:error, reason}})
    state
  end

  defp log_not_opened(_kind, _target, :ok, _state), do: :ok

  # The target can be private, and so can what the system says about it.
  defp log_not_opened(kind, target, {:error, reason}, state) do
    {said, metadata} = CrashReport.report(fn -> CrashReport.format(reason) end)
    what = if target && state.dev_warnings, do: " " <> inspect(target), else: ""
    advice = if state.dev_warnings, do: " (#{External.advice(reason)})", else: ""

    Logger.warning(
      "[hob] window #{inspect(state.module)}: #{kind}/3 did not open#{what}: " <> said <> advice,
      metadata
    )
  end

  defp disabled?(%{attrs: %{id: id, disabled: true}}, id), do: true

  defp disabled?(%{children: children}, id) when is_list(children),
    do: Enum.any?(children, &disabled?(&1, id))

  defp disabled?(_text, _id), do: false

  defp warn_of_missed_focus(id, state) do
    if state.dev_warnings do
      Logger.warning(
        "[hob] window #{inspect(state.module)} asked for the focus for #{inspect(id)}, but it has no " <>
          "element with this id that can take it"
      )
    end
  end

  defp ask_coordinator(request, state) do
    send(state.coordinator, {:hob_window_request, request})
    state
  end

  # ── App callbacks ─────────────────────────────────────────────────────────

  defp call({:async, name, outcome}, socket, state) do
    guarded(:handle_async, [name, outcome, socket], state)
  end

  defp call(:close, socket, state) do
    if function_exported?(state.module, :handle_close, 1),
      do: guarded(:handle_close, [socket], state),
      else: {:close, socket}
  end

  defp call({:masked, event}, socket, state),
    do: call({:message, event}, socket, %{state | masked?: true})

  defp call({:message, message}, socket, state) do
    if function_exported?(state.module, :handle_info, 2) do
      guarded(:handle_info, [message, socket], state)
    else
      unhandled(message, state)
      :ignore
    end
  end

  # A window that can't answer whether it may close stays open: `:ignore` here too.
  defp guarded(callback, args, state) do
    case {callback, apply(state.module, callback, args)} do
      {:handle_close, {:close, %Socket{} = socket}} ->
        {:close, socket}

      {:handle_close, {:stay, %Socket{} = socket}} ->
        {:keep, socket}

      {callback, {:noreply, %Socket{} = socket}} when callback != :handle_close ->
        {:keep, socket}

      {_callback, other} ->
        tell(state, {:failed, callback, told(args, state), {:bad_return_value, other}})
        failure = {"it returned something else than the callback allows", []}
        log_failure(state, callback, args, failure)
        :ignore
    end
  catch
    kind, reason ->
      if no_clause?(kind, reason, __STACKTRACE__, state.module, args) and expected?(hd(args)) do
        unhandled(hd(args), state)
      else
        tell(state, {:failed, callback, told(args, state), {kind, reason, __STACKTRACE__}})
        stacktrace = __STACKTRACE__
        format = fn -> CrashReport.format_caught(kind, reason, stacktrace) end
        log_failure(state, callback, args, CrashReport.report(format))
      end

      :ignore
  end

  # A callback's arguments, without the socket.
  defp told([_socket], _state), do: []
  defp told([message | rest], state), do: [marked(message, state) | Enum.drop(rest, -1)]

  defp marked(event, %{masked?: true}), do: {:masked, event}
  defp marked(message, _state), do: message

  # No clause of handle_info/2 for this very message, as opposed to a function it called,
  # itself included, having none for something else.
  defp no_clause?(:error, :function_clause, [{module, :handle_info, args, _} | _], module, args),
    do: true

  defp no_clause?(_kind, _reason, _stacktrace, _module, _args), do: false

  # Messages a window may leave out. A linked process's exit has been logged already.
  defp expected?({:EXIT, _pid, _reason}), do: true
  defp expected?(message), do: CrashReport.ui_event?(message)

  # Every window is told, whether the app cares or not.
  defp unhandled({:window, _what}, _state), do: :ok
  defp unhandled({:window, _what, _value}, _state), do: :ok
  # It went well, and nobody has to do anything.
  defp unhandled({kind, _tag, :ok}, _state) when kind in @external, do: :ok

  defp unhandled(message, state) do
    if CrashReport.ui_event?(message) do
      tell(state, {:unhandled, marked(message, state)})
      if state.dev_warnings, do: warn_unhandled(message, state)
    end

    :ok
  end

  defp warn_unhandled(message, state) do
    Logger.warning(
      "[hob] window #{inspect(state.module)} (#{inspect(state.name)}) has no handle_info/2 " <>
        "clause for the UI event #{clause(message)}"
    )
  end

  # The pattern to write. For a clause of the wrong shape, as `{:click, :save}` without the
  # info, the shape is what the author has to see.
  defp clause(message) do
    case CrashReport.message(message) do
      {event, tag, _third} ->
        third = if Tag.info?(event), do: "info", else: "value"
        "{#{inspect(event)}, #{inspect(tag)}, #{third}}"

      other ->
        inspect(other)
    end
  end

  defp log_failure(state, callback, args, {failure, metadata}) do
    Logger.error(
      "[hob] window #{inspect(state.module)} #{callback}/#{length(args)} failed; " <>
        "keeping the state before it: " <> failure,
      metadata
    )
  end

  # ── Observers ─────────────────────────────────────────────────────────────

  # The native side has taken the tree. Its number is that of the newest one, and no other process
  # can send one.
  defp tell_frame(%{observers: []}), do: :ok

  defp tell_frame(%{native: native, window_id: id} = state) do
    with true <- function_exported?(native, :tool, 3),
         {:ok, number} <- native.tool(id, :generation, []),
         do: tell(state, {:frame, number, state.frame.tree})
  end

  defp tell_step(events, state) do
    step = %{
      events: events,
      assigns: state.socket.assigns,
      tree: state.frame.tree,
      menus: state.frame.menus
    }

    tell(state, {:step, step})
  end

  defp tell(state, what) do
    for observer <- state.observers,
        do: send(observer, {:hob_window, state.window_id, self(), what})

    :ok
  end
end
