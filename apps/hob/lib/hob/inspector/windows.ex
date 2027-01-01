defmodule Hob.Inspector.Windows do
  @moduledoc """
  Answers for the windows of a `Hob.Windows` what `Hob.Inspector` asks of a `Hob.Runtime`.

  `Hob.Windows` hands it every call of `Hob.Runtime`'s that a tool makes, so the tools take the one
  as they take the other. It starts with the first such call, or with `Hob.Windows` when inspection is
  on (`Hob.Inspector.Server.enabled?/0`), which then also has its endpoint.

  It never holds up a window or `Hob.Windows`, and a window that is busy holds up no other. What is
  read of one is what it was before the callback it is in, and says `busy: true`. An action, or a
  look at its layout, waits for the window.
  """

  use GenServer

  alias Hob.Display.Support
  alias Hob.Event.Tag
  alias Hob.Inspector
  alias Hob.Inspector.NativeUI
  alias Hob.Inspector.WindowMenus
  alias Hob.Runtime.Subscriptions
  alias Hob.Window.CrashReport
  alias Hob.Window.Server
  alias Hob.Window.Written

  # How long a look at all windows waits for one that is busy.
  @busy_ms 1_000
  @event_history_limit 1_000
  # The trees a window has sent are kept for as long as a frame may take to draw one of them, for a
  # layout to name. One that sends them in a tight loop sends hundreds meanwhile.
  @kept_ms 1_000
  @kept_trees 1_000
  @idle_ms 1_000
  # An app without a window by then gets its endpoint all the same.
  @first_window_ms 2_000

  @of_a_window [
    :inspect_window,
    :capture_window,
    :inject_input,
    :frame_times,
    :os_accessibility
  ]

  @plain [
    :info,
    :tools,
    :windows,
    :snapshot,
    :events,
    :drain_events,
    :refresh,
    :request_frame,
    :subscribe,
    :subscribe_snapshot,
    :unsubscribe
  ]
  @with_arguments [:display_call, :inject_event, :await_frame, :await_frame_after, :frame_token]

  @doc "Whether a call to `Hob.Windows` is one of `Hob.Runtime`'s that is answered here."
  @spec answers?(term()) :: boolean()
  def answers?(request) when is_atom(request), do: request in @plain

  def answers?(request) when is_tuple(request) and tuple_size(request) > 1,
    do: elem(request, 0) in @with_arguments

  def answers?(_request), do: false

  @doc """
  Starts it for `windows`, the calling process, whose native side is `native`. `reasons?` is whether
  the events that failed say why in full (`:dev_warnings` of `Hob.Windows.start_link/1`).
  """
  @spec start(module(), term(), boolean()) :: {:ok, pid()}
  def start(native, app, reasons?),
    # The steps it is told of hold the pictures that were shown (`Hob.Window.Pictures`). A process
    # that hibernates lets go of those it dropped.
    do: GenServer.start(__MODULE__, {self(), native, app, reasons?}, hibernate_after: @idle_ms)

  @doc "Has `pid` answer the caller of `Hob.Windows`."
  @spec forward(pid(), term(), GenServer.from()) :: :ok
  def forward(pid, request, from) do
    send(pid, {:"$gen_call", from, request})
    :ok
  end

  @impl GenServer
  def init({windows, native, app, reasons?}) do
    CrashReport.show_reasons(reasons?)
    Process.monitor(windows)
    :ok = Hob.Windows.observe(windows, self())

    if Inspector.Server.enabled?() do
      Inspector.Log.install()
      Process.send_after(self(), :start_endpoint, @first_window_ms)
    end

    {:ok,
     %{
       # The app, as the tools know it: every update comes from it.
       windows: windows,
       native: native,
       app: app,
       endpoint?: false,
       # What each window was after its last step: `%{pid:, assigns:, tree:, menus:}`, by ID.
       steps: %{},
       # The last trees each window has sent, newest first, as `{number, tree, since}`, by ID.
       frames: %{},
       # How many steps each window has taken, by ID.
       revisions: %{},
       # What `Hob.Windows` says of each window (`%{name:, title:, pid:, ...}`), by ID.
       known: %{},
       # What failed in the step a window is in, as `{input, text}`.
       failed: %{},
       # Of it only what the app opened.
       native_ui: %NativeUI{},
       events: [],
       revision: 0,
       subscribers: %{},
       # The windows whose real input is recorded, while a recording runs.
       observed: nil
     }, {:continue, :look}}
  end

  # The windows that are open say how they are, before the first question is answered.
  @impl GenServer
  def handle_continue(:look, state) do
    state = know(state)
    open = for {id, %{status: :ok}} <- state.known, do: id
    {:noreply, hear(open, now() + @busy_ms, state)}
  end

  defp hear([], _deadline, state), do: state

  defp hear(open, deadline, state) do
    receive do
      {:hob_window, id, _pid, _what} = told ->
        {:noreply, state} = handle_info(told, state)
        hear(if(state.steps[id], do: List.delete(open, id), else: open), deadline, state)
    after
      # One that is busy.
      max(deadline - now(), 0) -> state
    end
  end

  # ── Calls ─────────────────────────────────────────────────────────────────

  @impl GenServer
  def handle_call(:info, _from, state) do
    {:reply,
     %{
       application: state.app,
       identity: nil,
       session: state.windows,
       display: state.native,
       windows: map_size(state.steps),
       revision: state.revision,
       revisions: state.revisions,
       synchronized?: true
     }, state}
  end

  def handle_call(:tools, _from, state) do
    native = state.native

    {:reply,
     %{
       session: state.windows,
       display: self(),
       display_module: native,
       requests: if(function_exported?(native, :tools, 0), do: native.tools(), else: [])
     }, state}
  end

  def handle_call(:events, _from, state), do: {:reply, Enum.reverse(state.events), state}

  def handle_call(:snapshot, from, state) do
    {windows, keeper} = {state.windows, self()}
    Support.async_reply(from, fn -> {:ok, look(windows, keeper)} end)
    {:noreply, state}
  end

  def handle_call(:windows, from, state) do
    {windows, keeper} = {state.windows, self()}
    Support.async_reply(from, fn -> look(windows, keeper).windows end)
    {:noreply, state}
  end

  def handle_call({:kept, id}, _from, state), do: {:reply, state.steps[id], state}

  # The tree of a frame, as a layout names it. None if that is too long ago.
  def handle_call({:drawn, id, number}, _from, state) do
    tree =
      Enum.find_value(state.frames[id] || [], fn {kept, tree, _since} ->
        if kept == number, do: Written.tags(tree)
      end)

    {:reply, tree, state}
  end

  # The windows drain their own events. What came before this call has been handled after it.
  def handle_call(:drain_events, from, state) do
    windows = state.windows

    Support.async_reply(from, fn ->
      Hob.Windows.list(windows, timeout: @busy_ms)
      {:ok, []}
    end)

    {:noreply, state}
  end

  def handle_call(:request_frame, _from, state) do
    for {_id, step} <- state.steps, do: Server.draw_again(step.pid)
    {:reply, :ok, state}
  end

  def handle_call(:refresh, from, state) do
    for {_id, step} <- state.steps, do: Server.render_again(step.pid)
    handle_call(:snapshot, from, state)
  end

  def handle_call(:subscribe, {pid, _tag}, state),
    do: {:reply, :ok, %{state | subscribers: Subscriptions.subscribe(state.subscribers, pid)}}

  def handle_call(:subscribe_snapshot, {pid, _tag}, state) do
    subscribers = Subscriptions.subscribe(state.subscribers, pid)
    {:reply, {:ok, snapshot(state), state.revision}, %{state | subscribers: subscribers}}
  end

  def handle_call(:unsubscribe, {pid, _tag}, state),
    do: {:reply, :ok, %{state | subscribers: Subscriptions.unsubscribe(state.subscribers, pid)}}

  def handle_call({:inject_event, %{window_id: id} = event}, from, state),
    do: from_native(from, state, fn -> tool(state.native, id, :inject_event, [event]) end)

  def handle_call({:frame_token, id}, from, state),
    do: from_native(from, state, fn -> tool(state.native, id, :frame_token, []) end)

  # The frame that shows what the window makes of everything it was sent before.
  def handle_call({:await_frame, id, timeout}, from, state) do
    {native, window} = {state.native, state.steps[id] || state.known[id]}

    from_native(from, state, fn ->
      deadline = now() + timeout

      with :ok <- answered(window, timeout),
           do: tool(native, id, :await_frame, [max(deadline - now(), 1)])
    end)
  end

  def handle_call({:await_frame_after, id, generation, timeout}, from, state) do
    from_native(from, state, fn ->
      tool(state.native, id, :await_frame_after, [generation, timeout])
    end)
  end

  def handle_call({:display_call, :inspect_layout, [id]}, from, state) do
    {native, keeper} = {state.native, self()}

    from_native(from, state, fn ->
      case tool(native, id, :inspect_layout, []) do
        {:ok, %{generation: number} = layout} when number > 0 ->
          {:ok, Map.put(layout, :tree, GenServer.call(keeper, {:drawn, id, number}))}

        other ->
          other
      end
    end)
  end

  def handle_call({:display_call, request, [id | args]}, from, state)
      when request in @of_a_window,
      do: from_native(from, state, fn -> tool(state.native, id, request, args) end)

  def handle_call({:display_call, :observe_input, [action]}, _from, state) do
    {reply, state} = observe_input(action, state)
    {:reply, reply, state}
  end

  def handle_call({:display_call, :environment, [_request] = args}, from, state) do
    from_native(from, state, fn ->
      with {:ok, id} <- any_window(state), do: tool(state.native, id, :environment, args)
    end)
  end

  def handle_call({:display_call, :clock, [request]}, from, state) do
    from_native(from, state, fn ->
      with {:ok, id} <- any_window(state), do: clock(request, id, state)
    end)
  end

  # From the last step, so a busy window holds nothing up.
  def handle_call({:display_call, :native_ui, [{:menus, id}]}, _from, state) do
    reply =
      case state.steps[id] do
        nil -> {:error, :window_not_found}
        step -> {:ok, %{menus: WindowMenus.describe(step.menus)}}
      end

    {:reply, reply, state}
  end

  # What choosing an item does, for `Hob.Inspector.menu/3` to do.
  def handle_call({:display_call, :native_ui, [{:menu_item, id, path}]}, _from, state) do
    reply =
      with %{menus: menus} <- state.steps[id] || {:error, :window_not_found},
           {:ok, item} <- WindowMenus.find(menus, path),
           do: {:ok, %{does: item.os_action, command: Tag.encode(:click, item.tag)}}

    {:reply, reply, state}
  end

  def handle_call({:display_call, :native_ui, [:opened]}, _from, state),
    do: {:reply, {:ok, Enum.reverse(state.native_ui.opened)}, state}

  def handle_call({:display_call, :native_ui, [:take_opened]}, _from, state) do
    {opened, native_ui} = NativeUI.take_opened(state.native_ui)
    {:reply, {:ok, opened}, %{state | native_ui: native_ui}}
  end

  def handle_call({:display_call, _request, _args}, _from, state),
    do: {:reply, {:error, :unsupported}, state}

  # `Hob.Windows` waits for none of these, and the tool may take long.
  defp from_native(from, state, fun) do
    Support.async_reply(from, fun)
    {:noreply, state}
  end

  defp tool(native, id, request, args) do
    if function_exported?(native, :tool, 3) do
      with {:error, :unknown_window} <- native.tool(id, request, args),
           do: {:error, :window_not_found}
    else
      {:error, :unsupported}
    end
  end

  defp answered(nil, _timeout), do: :ok

  defp answered(%{pid: pid}, timeout) do
    case pid |> Server.request_info() |> :gen_server.receive_response(timeout) do
      :timeout -> {:error, "its process is busy, and has been for #{timeout} ms"}
      # Also if it ended: the native side knows whether there is a window.
      _answer -> :ok
    end
  end

  defp any_window(%{steps: steps}) do
    case Enum.min(Map.keys(steps), fn -> nil end) do
      nil -> {:error, "no window is open"}
      id -> {:ok, id}
    end
  end

  # The clock is the app's, but waits for the frame of the one window it is given.
  defp clock(:status, id, state), do: tool(state.native, id, :clock, [:status])

  defp clock(request, id, %{native: native, steps: steps}) do
    others = for other <- Map.keys(steps), other != id, do: other

    before =
      for other <- others,
          {:ok, frame} <- [tool(native, other, :frame_token, [])],
          do: {other, frame}

    with {:ok, status} <- tool(native, id, :clock, [request]) do
      for {other, frame} <- before,
          do: tool(native, other, :await_frame_after, [frame, 5_000])

      {:ok, status}
    end
  end

  # Each window has what a person did in it. One that opens meanwhile is looked at from the next time.
  defp observe_input(:start, state) do
    results =
      for id <- Map.keys(state.steps), do: tool(state.native, id, :observe_input, [:start])

    case Enum.find(results, &match?({:error, _reason}, &1)) do
      nil -> {{:ok, []}, %{state | observed: Map.keys(state.steps)}}
      error -> {error, state}
    end
  end

  defp observe_input(action, state) do
    open = Map.keys(state.steps)
    observed = state.observed || []

    inputs =
      Enum.flat_map(observed, fn id ->
        case tool(state.native, id, :observe_input, [action]) do
          {:ok, inputs} -> inputs
          {:error, _closed} -> []
        end
      end)

    if action == :drain do
      for id <- open -- observed, do: tool(state.native, id, :observe_input, [:start])
      {{:ok, inputs}, %{state | observed: open}}
    else
      {{:ok, inputs}, %{state | observed: nil}}
    end
  end

  # ── What the windows are ──────────────────────────────────────────────────

  # Runs in a process of its own.
  defp look(windows, keeper) do
    windows =
      for window <- Hob.Windows.list(windows, timeout: @busy_ms), entry = entry(window, keeper) do
        entry
      end

    %Hob.Snapshot{windows: windows, resources: %{}}
  end

  defp entry(%{status: :ok} = window, _keeper),
    do: entry(window, window.assigns, Written.tags(window.tree))

  # Busy, or its process is being started again.
  defp entry(window, keeper) do
    case GenServer.call(keeper, {:kept, window.id}) do
      %{assigns: assigns, tree: tree} -> busy(window, assigns, tree)
      nil when window.status in [:busy, :not_responding] -> busy(window, nil, nil)
      # It was never shown.
      nil -> nil
    end
  end

  defp busy(window, assigns, tree) do
    entry = window |> entry(assigns, tree) |> Map.put(:busy, true)
    if window.status == :not_responding, do: Map.put(entry, :not_responding, true), else: entry
  end

  defp entry(window, assigns, tree) do
    %{
      id: window.id,
      name: window.name,
      title: window.title,
      size: nil,
      root: %{module: inspect(window.module), assigns: assigns, tree: tree}
    }
  end

  # After the last step of each, without asking.
  defp snapshot(state) do
    windows =
      for {id, step} <- Enum.sort_by(state.steps, &elem(&1, 0)), window = state.known[id] do
        entry(window, step.assigns, step.tree)
      end

    %Hob.Snapshot{windows: windows, resources: %{}}
  end

  # ── What the windows do ───────────────────────────────────────────────────

  @impl GenServer
  def handle_info({:hob_window, id, pid, {:step, step}}, state) do
    before = state.steps[id]
    if before == nil or before.pid != pid, do: Process.monitor(pid)

    now = %{
      pid: pid,
      assigns: step.assigns,
      tree: Written.tags(step.tree),
      menus: step.menus
    }

    {failed, all_failed} = Map.pop(state.failed, id, [])
    events = Enum.map(step.events, &event(&1, id, failed))

    state = %{
      state
      | steps: Map.put(state.steps, id, now),
        revisions: Map.update(state.revisions, id, 1, &(&1 + 1)),
        failed: all_failed,
        events: events |> Enum.reverse(state.events) |> Enum.take(@event_history_limit)
    }

    state = if state.known[id], do: state, else: know(state)
    {:noreply, state |> publish(events) |> start_endpoint()}
  end

  def handle_info({:hob_window, id, _pid, {:frame, number, tree}}, state) do
    since = now()

    # The one before is on the screen until this one is drawn, however old it is.
    kept =
      case state.frames[id] || [] do
        [last | older] -> [last | Enum.take_while(older, &(elem(&1, 2) > since - @kept_ms))]
        [] -> []
      end

    frames = Enum.take([{number, tree, since} | kept], @kept_trees)
    {:noreply, %{state | frames: Map.put(state.frames, id, frames)}}
  end

  def handle_info({:hob_window, _id, _pid, {:opened, kind, target}}, state) do
    kind = %{open_url: :url, open_file: :path, show_file: :reveal}[kind]
    {:noreply, %{state | native_ui: NativeUI.record_opened(state.native_ui, kind, target)}}
  end

  # Nothing went wrong, and the window is gone.
  def handle_info({:hob_window, _id, _pid, {:tasks_ended, _names}}, state), do: {:noreply, state}

  # The window has logged it. Here it goes with its event.
  def handle_info({:hob_window, id, _pid, what}, state) do
    failure =
      case what do
        {:failed, _callback, args, {:bad_return_value, _value}} ->
          {List.first(args), "it returned something else than the callback allows"}

        {:failed, _callback, args, {kind, reason, stacktrace}} ->
          input = List.first(args)
          format = fn -> CrashReport.format_caught(kind, reason, stacktrace) end
          in_files = CrashReport.without_reasons(format)

          if match?({:masked, _event}, input) do
            {input, in_files}
          else
            # The log can be off, so it isn't left to it.
            Inspector.Log.hide_in_files(format.(), in_files)
            {input, format.()}
          end

        {:unhandled, event} ->
          {event, "no clause of handle_info/2 matches it"}
      end

    {:noreply, %{state | failed: Map.update(state.failed, id, [failure], &[failure | &1])}}
  end

  def handle_info(:start_endpoint, state), do: {:noreply, start_endpoint(state)}

  def handle_info({:DOWN, _monitor, :process, pid, _reason}, %{windows: pid} = state),
    do: {:stop, :normal, state}

  def handle_info({:DOWN, monitor, :process, pid, _reason}, state) do
    subscribers = Subscriptions.remove_down(state.subscribers, pid, monitor)
    state = %{state | subscribers: subscribers}

    if Enum.any?(state.steps, fn {_id, step} -> step.pid == pid end),
      do: {:noreply, state |> know() |> publish([])},
      else: {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp publish(state, events),
    do: Subscriptions.publish_update(state, state.windows, events, snapshot(state))

  # Asks which windows there are, and forgets those that have gone. `Hob.Windows` never waits for
  # this process, so this one may wait for it.
  defp know(state) do
    known = Map.new(GenServer.call(state.windows, :list), &{&1.id, &1})
    ids = Map.keys(known)

    %{
      state
      | known: known,
        steps: Map.take(state.steps, ids),
        frames: Map.take(state.frames, ids),
        revisions: Map.take(state.revisions, ids),
        failed: Map.take(state.failed, ids)
    }
  catch
    # It is ending.
    :exit, _reason -> state
  end

  defp start_endpoint(%{endpoint?: true} = state), do: state

  defp start_endpoint(state) do
    Inspector.Server.maybe_start(state.windows, state.app)
    %{state | endpoint?: true}
  end

  # As `Hob.Runtime` has them.
  defp event(input, id, failed) do
    input
    |> named()
    |> Map.put(:window_id, id)
    |> put_failure(List.keyfind(failed, input, 0))
  end

  defp named({:click, tag, %{modifiers: []}}), do: %{type: :click, event: tag}
  defp named({:masked, event}), do: event |> named() |> Map.put(:masked, true)
  defp named({:window, :close_request}), do: %{type: :window_close_request}
  defp named({:window, :ui_scale, scale}), do: %{type: :ui_scale, value: scale}
  defp named({type, tag}), do: %{type: type, event: tag}
  defp named({type, tag, value}), do: %{type: type, event: tag, value: value}

  defp put_failure(event, {_input, text}), do: Map.put(event, :error, text)
  defp put_failure(event, nil), do: event

  defp now, do: System.monotonic_time(:millisecond)
end
