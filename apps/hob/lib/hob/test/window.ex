defmodule Hob.Test.Window do
  @moduledoc """
  An open window in a test, as `Hob.Test.open_window!/3` returns it.

  Pass it to the helpers `Hob.Test` imports. It stands for the window, not its process: after a
  crash it is still good. `window.windows` is the window's `Hob.Windows`.
  """

  alias Hob.Element
  alias Hob.Element.Name
  alias Hob.Event.Tag
  alias Hob.Event.Value
  alias Hob.Menu.Shortcut
  alias Hob.Test.Native
  alias Hob.Test.NativeSession
  alias Hob.Test.UI
  alias Hob.Tree.Selector
  alias Hob.Window.Finishing
  alias Hob.Window.Server
  alias Hob.Window.Shown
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

  # Of those a message lists.
  @most_tags 20

  @for_all_windows [:app_name, :on_quit]

  # ── Opening ───────────────────────────────────────────────────────────────

  @doc false
  @spec start_windows!(keyword()) :: pid()
  def start_windows!(opts) do
    # Else it would depend on Mix whether an app that quits ends the VM of the tests.
    opts = Keyword.merge([on_quit: fn -> :ok end, on_last_window_closed: :stay], opts)
    spec = Supervisor.child_spec({Windows, [native: Native] ++ opts}, id: {Windows, make_ref()})
    ExUnit.Callbacks.start_supervised!(spec)
  end

  @doc false
  @spec open!(module(), map(), keyword()) :: t()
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
  def tree(window) do
    info = info!(window)
    {appearance, colors} = info.theme
    with_colors(Written.tree(info.tree), Hob.Theme.palette(appearance, colors))
  end

  # Beside each style with colours of the theme, what they are now.
  defp with_colors(%{attrs: attrs, children: children} = node, palette) do
    attrs =
      case Hob.Theme.describe(attrs[:style] || [], palette) do
        nil -> attrs
        colors -> Map.put(attrs, :colors, colors)
      end

    %{node | attrs: attrs, children: Enum.map(children, &with_colors(&1, palette))}
  end

  defp with_colors(other, _palette), do: other

  @doc false
  @spec system_appearance(t(), :light | :dark) :: t()
  def system_appearance(window, appearance) do
    :ok = window |> windows() |> screen!() |> Native.system_appearance(appearance)
    info!(window)
    window
  end

  @doc false
  @spec appearance(t()) :: :light | :dark
  def appearance(window), do: Windows.appearance(window.windows).drawn

  @doc false
  @spec text(t() | Hob.Tree.element_node() | [Hob.Tree.element_node() | String.t()]) :: String.t()
  def text(%__MODULE__{} = window), do: window |> tree() |> text()

  def text(roots) when is_list(roots),
    do:
      roots
      |> Hob.Tree.entries()
      |> Enum.filter(&(&1.depth == 0))
      |> Enum.map_join(" ", &Shown.said/1)

  def text(%{type: _type, attrs: attrs} = tree), do: Shown.text(%{tree | attrs: Map.new(attrs)})

  @doc false
  @spec focused(t()) :: String.t() | nil
  def focused(window) do
    info = info!(window)
    asked = info.asked_focus && Name.decode(info.asked_focus)

    there? =
      info.tree
      |> Written.tree()
      |> Shown.entries()
      |> Enum.any?(&(&1.shut == nil and &1.element.attrs[:id] == asked))

    if there?, do: asked
  end

  # ── Acting ────────────────────────────────────────────────────────────────

  @doc false
  @spec click(t(), term(), keyword()) :: t()
  def click(window, target, opts) do
    {target, opts} = click_options(target, opts)
    dispatch(window, {:click, target, %{modifiers: Keyword.get(opts, :modifiers, [])}})
  end

  # Both are keywords: `click(window, id: "add", modifiers: [:shift])` has them in one list.
  defp click_options(target, opts) do
    {given, target} =
      if Keyword.keyword?(target), do: Keyword.split(target, [:modifiers]), else: {[], target}

    case Keyword.split(opts, [:modifiers]) do
      {opts, []} ->
        {target, given ++ opts}

      {_opts, names} ->
        raise ArgumentError,
              "click/3 has one option, modifiers:. An element is named by keywords alone, as in " <>
                "click(window, #{Selector.written(names)})"
    end
  end

  @doc false
  @spec press_shortcut(t(), String.t()) :: t()
  def press_shortcut(window, key) do
    info = info!(window)
    system = Shortcut.this_system()

    pressed =
      case Shortcut.check(key) do
        :ok -> Shortcut.for_system(key, system)
        {:error, problem} -> raise ArgumentError, "the shortcut #{inspect(key)} #{problem}"
      end

    # What the native side does itself, as Copy, it does with what has the focus.
    items = for %{os_action: nil, key: key} = item when key != nil <- items(info.menus), do: item
    keys = items ++ info.shortcuts

    case Enum.find(keys, &(&1.key == pressed)) do
      nil ->
        raise ArgumentError,
              "nothing in window #{inspect(window.name)} has the shortcut #{inspect(key)} now; " <>
                "there is: " <> Enum.map_join(keys, ", ", &inspect(&1.key))

      %{tag: tag} ->
        perform!(window, {:events, [{:click, tag, %{modifiers: []}}]})
        window
    end
  end

  # Those that can be chosen.
  defp items(menus) when is_list(menus), do: Hob.Menu.enabled_items(menus)
  defp items(_not_read), do: []

  @doc false
  # As the native side would send it, if the window shows something that sends it.
  @spec dispatch(t(), {atom(), term(), term()}) :: t()
  def dispatch(window, {kind, target, value}) do
    {tag, sender, value} = sender!(info!(window), kind, target, value, window)
    perform!(window, {:events, events({kind, tag, value}, sender)})
    window
  end

  # A menu closes before it says what was chosen.
  defp events({:select, _tag, _value} = event, %{type: :ui_dropdown_menu, attrs: attrs}),
    do: [{:change, attrs[:on_change], false}, event]

  defp events(event, %{attrs: %{masked: true}}), do: [{:masked, event}]
  defp events(event, _sender), do: [event]

  defp on!(kind) do
    heard = Tag.names() |> Keyword.keys() |> Enum.uniq()

    Enum.find(heard, &(Atom.to_string(&1) == "on_#{kind}")) ||
      raise ArgumentError,
            "a Hob.Window hears of no #{inspect(kind)}; it has #{Enum.join(heard, ", ")}"
  end

  # What sends the event, its tag, and the value as it sends it.
  defp sender!(info, kind, target, value, window) do
    on = on!(kind)

    all = info.tree |> Written.tree() |> Hob.Tree.entries()
    senders = senders(info, all, on)

    {what, entries} =
      case target do
        %{type: type, attrs: attrs, children: _children} ->
          Map.new(attrs)[on] ||
            raise ArgumentError, "the #{type} has no #{on}: #{inspect(attrs)}"

          {describe(target), all |> with_event(on) |> Enum.filter(&same?(&1.element, target))}

        [{^on, tag}] ->
          {"#{on}={#{inspect(tag)}}", Enum.filter(senders, &tag?(&1, on, tag))}

        [{name, _value} | _more] when is_atom(name) ->
          not_a_tag!(senders, on, target)
          {Selector.written(target), named!(all, on, target, window)}

        tag ->
          {"#{on}={#{inspect(tag)}}", Enum.filter(senders, &tag?(&1, on, tag))}
      end

    if entries == [] do
      raise ArgumentError,
            "nothing in window #{inspect(window.name)} has #{what}; there is: " <>
              tags(all, on) <> other_name(target, with_event(all, on))
    end

    checked = Enum.map(entries, &checked(&1, kind, value))

    case Enum.find(checked, &match?({:ok, _element, _value}, &1)) do
      {:ok, element, value} ->
        {element.attrs[on], element, value}

      nil ->
        [{:error, why} | _others] = checked
        raise ArgumentError, "what has #{what} in window #{inspect(window.name)} #{why}"
    end
  end

  defp with_event(entries, on), do: Enum.filter(entries, &(&1.element.attrs[on] != nil))

  # Menu items and shortcuts are known by their tag only.
  defp senders(info, all, :on_click),
    do: with_event(all, :on_click) ++ menu_items(info.menus) ++ shortcuts(info.shortcuts)

  defp senders(_info, all, on), do: with_event(all, on)

  defp tag?(entry, on, tag), do: entry.element.attrs[on] === tag

  defp tags(all, on) do
    all
    |> with_event(on)
    |> Enum.map(& &1.element.attrs[on])
    |> Enum.uniq()
    |> then(fn tags ->
      {first, more} = Enum.split(tags, @most_tags)
      Enum.map_join(first, ", ", &inspect/1) <> Selector.more(more, " and ")
    end)
  end

  defp other_name(target, entries) when is_binary(target),
    do: ". " <> Selector.hint(target, entries)

  defp other_name(_target, _entries), do: ""

  # A list of keywords is always a name. An app may have one as a tag all the same.
  defp not_a_tag!(senders, on, target) do
    if Enum.any?(senders, &tag?(&1, on, target)) do
      raise ArgumentError,
            "a list of keywords names an element. For the tag write " <>
              "#{String.replace_prefix(Atom.to_string(on), "on_", "")}(window, [#{on}: #{inspect(target)}]" <>
              if(on == :on_click, do: ")", else: ", …)")
    end
  end

  # The element with these names that has the event. If one is in reach, no other is meant.
  defp named!(all, on, selector, window) do
    selector = Selector.check!(selector, all)
    meant? = &(event?(&1, on) or (on == :on_click and selector[:text] != nil and changes?(&1)))
    found = Selector.choose(all, selector, meant?, &clickable_words(&1, on))

    case found |> in_reach() |> clicked(all, on) |> Selector.exact(selector) do
      [] ->
        raise ArgumentError, unnamed(all, on, selector, window)

      [entry] ->
        if event?(entry, on), do: [entry], else: raise(ArgumentError, by_change(entry, selector))

      several ->
        raise ArgumentError,
              "#{length(several)} elements in window #{inspect(window.name)} have " <>
                "#{Selector.written(selector)} and " <>
                if(Enum.all?(several, &event?(&1, on)), do: "#{on}", else: "take a click") <>
                Selector.which(several, selector)
    end
  end

  # A field or a tab with the words of a button isn't meant, unless it is in something clickable: then a click
  # on those words is for the control and not for what is around it.
  defp clicked(found, all, on) do
    {clickable, controls} = Enum.split_with(found, &event?(&1, on))

    case clickable ++ Enum.filter(controls, &inside?(&1, all, on)) do
      [] -> controls
      meant -> meant
    end
  end

  defp inside?(entry, all, on),
    do: all |> Hob.Tree.to(entry) |> Enum.drop(-1) |> Enum.any?(&event?(&1, on))

  # Of a dialog without an event of its own only the trigger is meant, and not what is in it.
  defp clickable_words(%{element: %{type: type}} = entry, on) do
    if event?(entry, on) or not Shown.overlay?(type),
      do: Shown.reached(entry),
      else: Shown.outside(entry)
  end

  defp in_reach(found) do
    case Enum.filter(found, &(&1.shut == nil)) do
      [] -> found
      some -> some
    end
  end

  defp event?(entry, on), do: entry.element.attrs[on] != nil

  # A click on one of these changes it, and doesn't get to a clickable row it is in.
  @changed_by_click [
    :ui_checkbox,
    :ui_switch,
    :ui_select,
    :ui_combobox,
    :ui_radio_group,
    :ui_tabs,
    :ui_input,
    :ui_slider,
    :ui_virtual_list,
    :ui_data_table,
    :ui_tree
  ]

  defp changes?(%{element: %{type: type}} = entry),
    do: event?(entry, :on_change) and (type in @changed_by_click or Shown.overlay?(type))

  defp by_change(%{element: %{type: type, attrs: attrs} = element}, selector) do
    how = if type == :ui_input, do: "typing in", else: "a click on"

    "#{how} the #{describe(element)} sends on_change, and no on_click. Write " <>
      "change(window, #{inspect(attrs[:on_change])}, #{changed(element, selector[:text])})"
  end

  defp changed(%{type: type, attrs: attrs}, _text) when type in [:ui_checkbox, :ui_switch],
    do: inspect(attrs[:checked] != true)

  defp changed(%{type: type} = element, text) when type in [:ui_tabs, :ui_radio_group] do
    options = Shown.options(element)

    case text && Selector.option(options, text) do
      %{value: value} -> inspect(value)
      nil -> "…"
    end
  end

  defp changed(%{type: type, attrs: attrs}, _text),
    do: if(Shown.overlay?(type), do: inspect(attrs[:open] != true), else: "…")

  defp unnamed(all, on, selector, window) do
    there = all |> with_event(on) |> in_reach() |> Selector.nearest(selector)

    "nothing in window #{inspect(window.name)} has #{Selector.written(selector)} and #{on}" <>
      case Selector.shut(all, selector, &event?(&1, on)) || Selector.shut(all, selector) do
        {%{element: %{attrs: %{^on => tag}}} = entry, shut} when tag != nil ->
          " in reach: the #{describe(entry.element)} has, and #{shut(shut)}"

        {_entry, shut} ->
          " on the screen: " <> shut(shut)

        nil ->
          without_event(Selector.choose(all, selector), on, selector) <> nearest(there, on)
      end
  end

  defp nearest([], _on), do: ""
  defp nearest(there, on), do: "; the nearest with #{on}:" <> Selector.lines(there)

  defp without_event([], _on, _selector), do: ""

  defp without_event([entry | _more], on, selector) do
    why =
      if on == :on_click and changes?(entry),
        do: by_change(entry, selector),
        else: "#{describe(entry.element)} has no #{on}"

    " (#{why})"
  end

  # These come because something went away.
  defp checked(%{shut: shut}, kind, _value) when shut != nil and kind not in [:blur, :drag_end],
    do: {:error, "can't be reached: #{shut(shut)}"}

  # A disabled list can be scrolled, and what has a place is told of it.
  defp checked(%{disabled?: true}, kind, _value)
       when kind not in [:blur, :drag_end, :range, :bounds, :scroll],
       do: {:error, "is disabled"}

  defp checked(%{element: element}, kind, value) do
    with :ok <- opened(element, kind),
         {:ok, value} <- Value.check(kind, element, value) do
      {:ok, element, value}
    else
      {:closed, element} -> {:error, "can't send #{inspect(kind)}: #{shut(element)}"}
      {:error, sends} -> {:error, "sends #{sends}, and not #{inspect(value)}"}
    end
  end

  # These come from what is in the overlay, though the tag is on it.
  defp opened(element, kind) when kind in [:select, :confirm],
    do: if(Shown.closed?(element), do: {:closed, element}, else: :ok)

  defp opened(_element, _kind), do: :ok

  defp shut(element), do: "the #{Shown.described(element)} #{Shown.why_shut(element)}"

  defp describe(%{attrs: attrs} = element),
    do: Shown.described(%{element | attrs: Map.new(attrs)})

  # The element as it is now: the one the test has may be from before the last change.
  defp same?(%{type: type, attrs: attrs} = element, target) do
    given = Map.new(target.attrs)

    if given[:id],
      do: type == target.type and attrs[:id] == given[:id],
      else: element === %{target | attrs: given}
  end

  defp shortcuts(shortcuts) do
    for %{tag: tag} <- shortcuts, do: not_in_the_tree(:shortcut, tag, false)
  end

  # As `Hob.Window.Shown` tells of an element.
  defp not_in_the_tree(type, tag, disabled?) do
    %{element: %Element{type: type, attrs: [on_click: tag]}, shut: nil, disabled?: disabled?}
  end

  defp menu_items(entries) do
    Enum.flat_map(entries, fn
      %{disabled: true, items: _items} ->
        []

      %{items: items} ->
        menu_items(items)

      %{kind: :item, tag: tag, disabled: disabled?} ->
        [not_in_the_tree(:menu_item, tag, disabled?)]

      _separator ->
        []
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

  @doc false
  @spec announced(t()) :: [String.t()]
  def announced(window), do: info!(window).announced

  @doc false
  @spec opened(t()) :: [{Hob.Window.External.kind(), binary()}]
  def opened(window) do
    # A file is looked at beside the window.
    await(window, "a file wasn't checked", &(&1.checking == 0), @timeout)
    info!(window).opened
  end

  @doc false
  @spec fail_open(t(), term(), String.t()) :: t()
  def fail_open(window, tag, reason) do
    perform!(window, {:fail_open, tag, reason})
    window
  end

  @doc false
  @spec answer_dialog(t(), term(), term()) :: t()
  def answer_dialog(window, tag, answer) do
    %{dialogs: dialogs} = info!(window)

    dialog =
      Enum.find(dialogs, &(elem(&1, 1) === tag)) ||
        raise ArgumentError,
              "window #{inspect(window.name)} has no dialog for files with the tag #{inspect(tag)}; " <>
                "open: " <> Enum.map_join(dialogs, ", ", &inspect(elem(&1, 1)))

    unless answer?(answer, dialog) do
      raise ArgumentError,
            "a dialog answers {:ok, paths}, :cancelled or {:error, text}, with full paths, and one " <>
              "unless it has multiple: true; got #{inspect(answer)}"
    end

    perform!(window, {:answer, dialog, answer})
    window
  end

  defp answer?({:ok, [_ | more] = paths}, {_kind, _tag, options}),
    do: Enum.all?(paths, &full_path?/1) and (more == [] or options.multiple)

  defp answer?({:error, reason}, _dialog), do: is_binary(reason)
  defp answer?(answer, _dialog), do: answer == :cancelled

  # On Windows "/tmp/a.png" is `:volumerelative`. An example with it works everywhere.
  defp full_path?(path), do: is_binary(path) and Path.type(path) != :relative

  @doc false
  @spec quit(t(), :user | :system) :: :quit | :open
  def quit(window, by) do
    info!(window)

    message =
      case by do
        :user -> {:hob_quit, :user}
        :system -> {:hob_quit, :system, 2 * @timeout}
      end

    # Longer than windows have to answer and then to close.
    {outcome, failures} = Native.quit(screen!(window.windows), message, 4 * @timeout)
    raise_first!(failures, window.name)
    outcome
  end

  # ── Waiting ───────────────────────────────────────────────────────────────

  @doc false
  @spec await(t(), String.t(), (map() -> as_boolean(term())), timeout()) :: t()
  def await(window, what, done?, timeout) do
    await_until(window, what, done?, timeout, System.monotonic_time(:millisecond) + timeout)
  end

  @doc false
  @spec await_async(t(), timeout()) :: t()
  def await_async(window, timeout) do
    if perform!(window, {:events, []}) == :closed do
      unless window.windows |> Windows.unfinished(window.name) |> Finishing.late(timeout) == [],
        do: raise(ExUnit.AssertionError, message: still_running(window, timeout))

      window
    else
      await(window, "its tasks didn't end", &(&1.async_count == 0), timeout)
    end
  end

  defp still_running(window, timeout),
    do: "window #{inspect(window.name)}: its tasks didn't end within #{timeout} ms"

  @doc false
  @spec ended_tasks(t()) :: [term()]
  def ended_tasks(window) do
    # What the window tells comes before its end.
    perform!(window, {:events, []})
    Native.ended_tasks(screen!(window.windows), window.id)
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
    {answer, failures} = answer!(window, input)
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

  defp answer!(window, input) do
    Native.perform(screen!(window.windows), window.id, input, @timeout)
  catch
    :exit, {:timeout, _call} ->
      raise "window #{inspect(window.name)} hasn't come back from #{describe_input(input)} " <>
              "within #{@timeout} ms: a callback of it still runs. Long work belongs into " <>
              "Hob.Socket.start_async/4"
  end

  defp describe_input({:events, []}), do: "what it was doing before"
  defp describe_input({:events, events}), do: Enum.map_join(events, " and ", &inspect(event(&1)))

  defp describe_input({:answer, {kind, tag, _options}, _answer}),
    do: "the answer to #{kind} #{inspect(tag)}"

  defp describe_input({:fail_open, _tag, _reason}), do: "what it was doing before"
  defp describe_input({:message, message}), do: "the message #{inspect(message)}"

  defp event({:masked, {kind, tag, _typed}}), do: {kind, tag, "[masked]"}
  defp event(event), do: event

  # The helpers read the tree as it is drawn now: with `dark:hidden` nobody clicks there in the dark.
  defp drawn(%{ui: nil}, info, _rounds), do: as_drawn(info)

  defp drawn(window, info, rounds) do
    case NativeSession.draw(window.ui, info.frames, info.tree, info.theme) do
      [] -> as_drawn(info)
      events -> perform!(window, {:events, events}, rounds - 1)
    end
  end

  defp as_drawn(%{theme: {appearance, _colors}} = info),
    do: %{info | tree: Hob.Theme.tree_in(info.tree, appearance)}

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
    event = with {:masked, event} <- event, do: event
    raise "window #{inspect(name)} has no handle_info/2 clause for #{inspect(event)}"
  end

  defp names(pairs), do: Enum.map_join(pairs, ", ", fn {name, _value} -> inspect(name) end)
end
