defmodule Hob.Test do
  @moduledoc """
  ExUnit helpers for renderer-independent application tests and deterministic
  Hob interaction tests.

  Renderer-independent tests run without a screen, a `Hob.Window` on `Hob.Test.Native` and a
  `Hob.Application` on `Hob.Test.Display`:

      use Hob.Test, async: true

  Deterministic tests that need GPUI layout, focus, hit testing, or keyboard
  dispatch opt in to a supervised native UI:

      use Hob.Test, native: [size: {640, 480}]

  Native UI cases are skipped by ordinary ExUnit runs. Use the dedicated
  deterministic native-test Mix task so the package is compiled for the
  `native_test` target.

  Both modes import one concise helper vocabulary; the first argument identifies
  whether an interaction targets a window, a runtime or an interactive UI. Those that only
  a native UI has, such as `press/3` and `type/2`, are imported with `native:` only, so
  that a test without it can have helpers with these names. For a clash with another one, leave
  that out: `use Hob.Test, async: true, except: [text: 1]`.

  ## A `Hob.Window`

      defmodule MyApp.CounterTest do
        use Hob.Test, async: true

        test "adds" do
          window = open_window!(MyApp.Counter, %{count: 1})

          click(window, :add)
          assert assigns(window).count == 2
          assert text(window) =~ "Count: 2"
        end
      end

  `click(window, :add)` is what `on_click={:add}` sends. `click(window, text: "Add")` and
  `click(window, id: "add")` click the element, as `Hob.Tree.find!/2` finds it. Every helper returns once the window has
  handled what it was sent, and those that act return the window. They raise if nothing in the
  window has the tag, or only something disabled. If one of the window's callbacks raises, so does
  the helper, with the same exception. The window itself logs it and keeps its state, so a test can
  `assert_raise` and look at the state afterwards.

  ## A `Hob.Application`

      defmodule FocusTimerTest do
        use Hob.Test, async: true

        test "advances from an OTP message" do
          runtime = start_runtime!(FocusTimerApp, args: %{seconds: 2})

          click(runtime, "start")
          send_view(runtime, :tick)
          assert %{remaining: 1, status: :running} = assigns(runtime)
        end
      end

  Events are dispatched through `Hob.Test.Display`, so the same
  `Hob.Runtime` polling boundary used by a real display is exercised without
  loading GPUI or requiring desktop libraries.
  """

  alias Hob.Element
  alias Hob.Event
  alias Hob.Event.Tag
  alias Hob.Runtime
  alias Hob.Snapshot
  alias Hob.Test.NativeSession
  alias Hob.Test.OtherWords
  alias Hob.Test.UI
  alias Hob.Test.Window
  alias Hob.Tree.Selector

  @typedoc "An element of a native UI: its ID, or keywords as for `Hob.Tree.find!/2`."
  @type place :: String.t() | integer() | Hob.Tree.selector()

  # Those that take nothing but a native UI.
  @drawn_only [
    accessible: 2,
    advance: 2,
    aria_snapshot: 1,
    aria_snapshot: 2,
    bounds: 2,
    drag: 3,
    focus: 2,
    hover: 2,
    press: 2,
    press: 3,
    resize: 2,
    scroll: 3,
    settle: 1,
    type: 2
  ]

  @from_tree [all: 2, find: 2, find!: 2, path: 2]

  defmacro __using__(opts) do
    {native_opts, opts} = Keyword.pop(opts, :native)
    {except, case_opts} = Keyword.pop(opts, :except, [])

    native_opts = session_opts!(:native, native_opts)

    left_out =
      Enum.uniq((except -- @from_tree) ++ if(native_opts, do: [], else: @drawn_only))

    quote do
      use ExUnit.Case, unquote(case_opts)

      import Hob.Test, except: unquote(left_out)
      import Hob.Tree, only: unquote(@from_tree -- except)

      @hob_test_except unquote(if(native_opts, do: [type: 2], else: []) ++ except)
      @before_compile Hob.Test

      if unquote(native_opts != nil) do
        @moduletag :native

        if unquote(Mix.target() != :native_test) do
          @moduletag skip: "run with mix hob.test.native"
        end

        setup context do
          Hob.Test.__setup_native__(context, unquote(native_opts))
        end
      end
    end
  end

  @doc false
  # A helper of another library, such as `render_click/1`, would only be an "undefined function". Here
  # it raises and names hob's. One the test has itself, or imports, stays as it is: that is why they
  # aren't imported, which would clash with it.
  defmacro __before_compile__(env) do
    given = Module.get_attribute(env.module, :hob_test_except)

    for {name, arity} = word <- OtherWords.names(),
        word not in given,
        not Module.defines?(env.module, word),
        Macro.Env.lookup_import(env, word) == [] do
      args = Macro.generate_arguments(arity, __MODULE__)

      quote do
        @doc false
        def unquote(name)(unquote_splicing(args)),
          do: Hob.Test.OtherWords.unquote(name)(unquote_splicing(args))
      end
    end
  end

  @doc "Initializes the supervised native UI handle used by `use Hob.Test, native: ...`."
  @spec __setup_native__(map(), keyword()) :: {:ok, ui: UI.t()}
  def __setup_native__(_context, opts) do
    child_spec =
      Supervisor.child_spec(
        {Hob.Test.NativeSession, Keyword.put(opts, :owner, self())},
        id: {Hob.Test.NativeSession, make_ref()}
      )

    pid = ExUnit.Callbacks.start_supervised!(child_spec)
    {:ok, ui: NativeSession.ui(pid)}
  end

  @doc """
  Opens a `Hob.Window` in a `Hob.Windows` of its own, supervised by the test. Raises what `mount/3`
  or `render/1` raised.

  `args` go to `mount/3`. Options:

    * `:name` - the window's name, `:main` by default;
    * `:in` - a window, or a `Hob.Windows` with `Hob.Test.Native`, to open this one beside;
    * `:session` and `:app_name` - as `Hob.Windows.start_link/1` takes them, for the first window;
    * those of `Hob.Window.Options`, such as `:title`.

  With a UI from `use Hob.Test, native: ...` first, the window is drawn there. What `click/2`,
  `type/2` or `press/3` do in that UI then reaches the window's own process, and its answer is drawn
  before they return:

      window = open_window!(ui, MyApp.Counter, %{count: 1})
      click(ui, "add")
      assert assigns(window).count == 2

  A UI shows one window. Those the app opens beside it are there, but not drawn.
  """
  @spec open_window!(module(), map(), keyword()) :: Window.t()
  @spec open_window!(UI.t(), module(), map()) :: Window.t()
  def open_window!(module_or_ui, args_or_module \\ %{}, opts_or_args \\ nil)

  def open_window!(%UI{} = ui, module, args),
    do: module |> Window.open!(args || %{}, []) |> Window.draw!(ui) |> tap(&Window.settle/1)

  def open_window!(module, args, opts), do: Window.open!(module, args, opts || [])

  @doc """
  The open window `name` beside `window`, such as one that the app opened, or that of a
  `Hob.Windows` started with `native: Hob.Test.Native`. Waits for one that is being opened, and
  raises if there is none.
  """
  @spec window!(Window.t() | GenServer.server(), Hob.Socket.window_name()) :: Window.t()
  def window!(window, name), do: Window.find!(window, name)

  @doc """
  The words in a window, in order: its texts, titles and labels. Also takes a tree, or a part of one.

      assert text(window) =~ "Saved"
  """
  @spec text(Window.t() | Hob.Tree.element_node()) :: String.t()
  def text(window), do: Window.text(window)

  @doc """
  The words of one element, named as for `Hob.Tree.find!/2`:

      assert text(window, id: "status") == "Saved"

  Those of something in a closed dialog, or hidden, are none: `""`.
  """
  @spec text(Window.t() | Hob.Tree.element_node(), Hob.Tree.selector()) :: String.t()
  def text(window, selector),
    do: window |> Hob.Tree.one!(selector) |> Hob.Window.Shown.said()

  @doc """
  Whether an element with these keywords is on the screen, as for `Hob.Tree.find!/2`:

      assert has_element?(window, id: "task-1", text: "Buy milk")
      refute has_element?(window, text: "Delete this?")

  What is in a closed dialog, or hidden, isn't, though `Hob.Tree.find/2` finds it by its `id:`. Ask the window
  then: a part of its tree doesn't know what it is in, and has no dialog around it that is closed.
  """
  @spec has_element?(Window.t() | Hob.Tree.element_node(), Hob.Tree.selector()) :: boolean()
  def has_element?(window, selector),
    do: window |> Hob.Tree.chosen(selector) |> Enum.any?(&(&1.shut == nil))

  @doc """
  Asks a window to close, as its close button does. `:open` means that its `handle_close/1` refused.
  """
  @spec close_window(Window.t()) :: :closed | :open
  def close_window(%Window{} = window), do: Window.close(window)

  @doc """
  Asks every window whether the app may quit, as Quit in the menus does (`Hob.Windows.quit/1`).
  `:open` means that one refused in its `handle_close/1`: then all are as before. After `:quit` they
  are closed and their `terminate/2` has run. The app itself never stops in a test; an `:on_quit`
  function given to `open_window!/3` runs.

  `by: :system` asks as the system does when its session ends. There is little time then, so a window
  that gives no answer counts as agreed.
  """
  @spec quit_app(Window.t(), by: :user | :system) :: :quit | :open
  def quit_app(%Window{} = window, opts \\ []) do
    case Keyword.validate!(opts, by: :user)[:by] do
      by when by in [:user, :system] -> Window.quit(window, by)
      other -> raise ArgumentError, "by: must be :user or :system, got #{inspect(other)}"
    end
  end

  @doc """
  Answers the dialog for files that a `Hob.Window` opened with `tag`, with `Hob.Socket.open_files/3`,
  `open_folders/3` or `save_file/3`, and returns the window:

      window |> click(:open) |> answer_dialog(:picture, {:ok, ["/tmp/a.png"]})
      window |> click(:open) |> answer_dialog(:picture, :cancelled)

  Raises if no such dialog is open, or for an answer it can't give.
  """
  @spec answer_dialog(
          Window.t(),
          term(),
          {:ok, [binary()]} | :cancelled | {:error, String.t()}
        ) :: Window.t()
  def answer_dialog(%Window{} = window, tag, answer),
    do: Window.answer_dialog(window, tag, answer)

  @doc "What a `Hob.Window` had screen readers say with `Hob.Socket.announce/3`, the first first."
  @spec announced(Window.t()) :: [String.t()]
  def announced(%Window{} = window), do: Window.announced(window)

  @doc """
  What a `Hob.Window` handed to the system with `Hob.Socket.open_url/3`, `open_file/3` and `show_file/3`, the
  first first. In a test nothing opens:

      assert window |> click(:help) |> opened() == [{:open_url, "https://example.com/help"}]

  What hob refuses isn't among them: a program, a file that isn't there, or a link with another scheme.
  The answer with a tag is `:ok`, unless `fail_open/3` says otherwise.
  """
  @spec opened(Window.t()) :: [{:open_url | :open_file | :show_file, binary()}]
  def opened(%Window{} = window), do: Window.opened(window)

  @doc """
  Has the system fail at the next link or file that a `Hob.Window` opens with `tag`, and returns the window:

      window |> fail_open(:export, "no program for it") |> click(:export)
      assert text(window) =~ "couldn't be opened"
  """
  @spec fail_open(Window.t(), term(), String.t()) :: Window.t()
  def fail_open(%Window{} = window, tag, reason) when is_binary(reason),
    do: Window.fail_open(window, tag, reason)

  @doc """
  Presses a shortcut of a `Hob.Window`, one of `shortcuts/1` or of a menu item, and returns the window:

      press_shortcut(window, "primary-s")

  It is written as there, and `primary` is the key of the system the test runs on. It raises if nothing
  has it now, as while a dialog is open or if the item is disabled. That a text field with the focus
  keeps the keys that edit isn't known here.
  """
  @spec press_shortcut(Window.t(), String.t()) :: Window.t()
  def press_shortcut(%Window{} = window, key) when is_binary(key),
    do: Window.press_shortcut(window, key)

  @doc """
  Turns the system light or dark, for the app of this `Hob.Window` only, and returns the window:

      assert window |> system_appearance(:dark) |> appearance() == :dark

  In a test the system is light until then, whatever the computer's is. An app with a fixed
  `:appearance` (`Hob.Windows`) stays as it is, and its windows aren't told. What a class of
  `Hob.Theme` is now stands beside the style in `tree/1`:
  `find!(window, id: "card").attrs.colors` is `%{background: "card #0a0a0a"}`.
  """
  @spec system_appearance(Window.t(), :light | :dark) :: Window.t()
  def system_appearance(%Window{} = window, appearance) when appearance in [:light, :dark],
    do: Window.system_appearance(window, appearance)

  @doc "Whether the app of a `Hob.Window` is drawn `:light` or `:dark`."
  @spec appearance(Window.t()) :: :light | :dark
  def appearance(%Window{} = window), do: Window.appearance(window)

  @doc """
  The `id` of the element a `Hob.Window` last gave the focus with `Hob.Socket.focus/2`, if that is on
  the screen, or `nil`. Where a person has clicked since isn't known here.
  """
  @spec focused(Window.t()) :: String.t() | nil
  def focused(%Window{} = window), do: Window.focused(window)

  @doc """
  Waits until `fun`, given the window's assigns, returns something true, and returns the window.
  For what comes from another process. It looks each time the window has handled something.
  """
  @spec await_window(Window.t(), (map() -> as_boolean(term())), timeout()) :: Window.t()
  def await_window(%Window{} = window, fun, timeout \\ 1_000) when is_function(fun, 1),
    do: Window.await(window, "didn't become as expected", &fun.(&1.assigns), timeout)

  @doc """
  Waits until no task of `Hob.Socket.start_async/4` runs in the window, and returns the window. After
  the window has closed those with `on_close: :finish` still run, and it waits for them too:

      assert window |> click(:delete_and_close) |> await_async() |> ended_tasks() == []
      assert Repo.get(Note, note.id) == nil
  """
  @spec await_async(Window.t(), timeout()) :: Window.t()
  def await_async(%Window{} = window, timeout \\ 1_000), do: Window.await_async(window, timeout)

  @doc """
  The names of the tasks of `Hob.Socket.start_async/4` that were cut off as the window closed.

      assert close_window(window) == :closed
      assert ended_tasks(window) == []

  For a search that is right. One that writes something needs `on_close: :finish`.
  """
  @spec ended_tasks(Window.t()) :: [term()]
  def ended_tasks(%Window{} = window), do: Window.ended_tasks(window)

  @doc "Starts a supervised runtime backed by `Hob.Test.Display`."
  @spec start_runtime!(module(), keyword()) :: pid()
  def start_runtime!(app, opts \\ []) do
    runtime_opts =
      opts
      |> Keyword.put(:app, app)
      |> Keyword.put_new(:display, Hob.Test.Display)
      |> Keyword.put_new(:poll_interval, nil)

    child_spec =
      Supervisor.child_spec({Runtime, runtime_opts}, id: {Runtime, make_ref()})

    ExUnit.Callbacks.start_supervised!(child_spec)
  end

  @doc "Renders a view directly with map or keyword assigns."
  @spec render(module(), map() | keyword()) :: Element.t()
  def render(view, assigns \\ %{})

  def render(%Window{}, _assigns) do
    raise ArgumentError,
          "render/2 is for a Hob.View. text(window) has the words in a window, " <>
            "and tree(window) its elements"
  end

  def render(view, assigns) do
    view.render(Map.new(assigns))
  end

  @doc "Renders a view into an interactive deterministic native UI."
  @spec render(UI.t(), module(), map() | keyword()) :: UI.t()
  def render(%UI{} = ui, view, assigns),
    do: NativeSession.render(ui, view, assigns)

  @doc "Returns the runtime snapshot, or passes an existing snapshot through. Raises on render failure."
  @spec snapshot(GenServer.server() | Snapshot.t()) :: Snapshot.t()
  def snapshot(%Snapshot{} = snapshot), do: snapshot
  def snapshot(runtime), do: Runtime.snapshot!(runtime)

  @doc "Returns a window snapshot from a runtime or full snapshot."
  @spec window_snapshot(
          GenServer.server() | Snapshot.t(),
          :first | pos_integer() | String.t()
        ) :: map()
  def window_snapshot(source, selector \\ :first)

  def window_snapshot(source, :first) do
    case snapshot(source).windows do
      [window | _windows] -> window
      [] -> raise ArgumentError, "Hob snapshot has no windows"
    end
  end

  def window_snapshot(source, selector) when is_integer(selector) do
    find_window!(source, &(&1.id == selector), "id #{selector}")
  end

  def window_snapshot(source, selector) when is_binary(selector) do
    find_window!(source, &(&1.title == selector), "title #{inspect(selector)}")
  end

  @doc "Returns a window's assigns, or the root view's for a selected window of a runtime."
  @spec assigns(
          Window.t() | GenServer.server() | Snapshot.t(),
          :first | pos_integer() | String.t()
        ) :: map()
  def assigns(source, selector \\ :first)
  def assigns(%Window{} = window, :first), do: Window.assigns(window)

  def assigns(source, selector),
    do: source |> window_snapshot(selector) |> get_in([:root, :assigns])

  @doc """
  Returns a window's rendered tree, or that of a selected window of a runtime.

  A `Hob.Window`'s has its tags as they were written: `find!(window, on_click: :save)`.
  """
  @spec tree(
          Window.t() | GenServer.server() | Snapshot.t(),
          :first | pos_integer() | String.t()
        ) :: map()
  def tree(source, selector \\ :first)
  def tree(%Window{} = window, :first), do: Window.tree(window)

  def tree(source, selector),
    do: source |> window_snapshot(selector) |> get_in([:root, :tree])

  @doc """
  Dispatches a normalized display event and returns handled events plus the new snapshot.

  For a `Hob.Window`, sends it an event as `c:Hob.Window.handle_info/2` gets it, from something in
  the window that has the tag, and returns the window: `dispatch(window, {:change, :name, "Ada"})`.
  Raises if nothing on the screen would send it like this, and says what it sends.
  """
  @spec dispatch(GenServer.server(), Event.t() | map() | keyword()) :: {[map()], Snapshot.t()}
  @spec dispatch(Window.t(), Hob.Native.element_event()) :: Window.t()
  def dispatch(%Window{} = window, {_kind, _tag, _value} = event),
    do: Window.dispatch(window, event)

  def dispatch(runtime, event) do
    event =
      case Event.normalize(event) do
        {:ok, event} -> event
        {:error, reason} -> raise ArgumentError, "invalid Hob test event: #{inspect(reason)}"
      end

    with {:ok, :ok} <- Runtime.inject_event(runtime, event),
         {:ok, handled} when is_list(handled) <- Runtime.drain_events(runtime) do
      {handled, Runtime.snapshot!(runtime)}
    else
      {:error, reason} -> raise "Hob test display failed to process event: #{inspect(reason)}"
    end
  end

  @doc """
  Delivers an OTP message to a root view and returns the updated snapshot, or to a window's process
  and returns the window.
  """
  @spec send_view(GenServer.server(), term(), keyword()) :: Snapshot.t()
  @spec send_view(Window.t(), term(), []) :: Window.t()
  def send_view(runtime, message, opts \\ [])
  def send_view(%Window{} = window, message, []), do: Window.send_message(window, message)

  def send_view(runtime, message, opts) do
    window_id = event_window_id(runtime, opts)
    {:ok, snapshot} = Runtime.send_view(runtime, window_id, message)
    snapshot
  end

  @doc "Dispatches an application command and returns the updated snapshot."
  @spec command(GenServer.server(), String.t(), keyword()) :: Snapshot.t()
  def command(runtime, event, opts \\ []),
    do: dispatch_named(runtime, :command, event, opts)

  @doc "Simulates a left-button drag between logical points and settles native work."
  @spec drag(UI.t(), {number(), number()}, {number(), number()}) :: UI.t()
  def drag(%UI{} = ui, from, to), do: NativeSession.drag(ui, from, to)

  @doc """
  Clicks an element or a point `{x, y}` in an interactive deterministic UI. The element is named by its
  ID, `click(ui, "save")`, or as for `Hob.Tree.find!/2`, `click(ui, text: "Save")`. So it is for `hover/2`,
  `focus/2`, `bounds/2` and `scroll/3`. The UI knows elements by their ID. If the one with that text has
  none, `click/2`, `hover/2` and `scroll/3` take the nearest around it with one, up to the one with the click.

  What scrolls around the element scrolls until it is in view first, as a person would see to. If
  that doesn't bring it into view, because something hides it that can't scroll, it raises.
  """
  @spec click(UI.t(), place() | {number(), number()}) :: UI.t()
  def click(%UI{} = ui, target), do: NativeSession.click(ui, place!(ui, target, true))

  @doc """
  Moves the pointer over a stable element ID in an interactive deterministic UI, as a
  person resting the mouse on it does (its `title` tooltip shows after the delay, see
  `advance/2`).
  """
  @spec hover(UI.t(), place()) :: UI.t()
  def hover(%UI{} = ui, target), do: NativeSession.hover(ui, place!(ui, target, true))

  @doc "Scrolls a stable target by a bounded logical-pixel delta."
  @spec scroll(UI.t(), place(), keyword()) :: UI.t()
  def scroll(%UI{} = ui, target, opts),
    do: NativeSession.scroll(ui, place!(ui, target, true), opts)

  @doc "Types text into the focused native input."
  @spec type(UI.t(), String.t()) :: UI.t()
  def type(%UI{} = ui, text), do: NativeSession.type(ui, text)
  def type(_other, _text), do: OtherWords.type(:window, :text)

  @doc "Resizes the deterministic native viewport."
  @spec resize(UI.t(), {number(), number()}) :: UI.t()
  def resize(%UI{} = ui, size), do: NativeSession.resize(ui, size)

  @doc "Moves native keyboard focus to a stable element ID."
  @spec focus(UI.t(), place()) :: UI.t()
  def focus(%UI{} = ui, target), do: NativeSession.focus(ui, place!(ui, target))

  @doc """
  Presses a semantic key in an interactive deterministic UI: down, then up.

  `repeat: n` holds it down for `n` auto-repeated key downs before the release, as the
  operating system repeats a key held past its repeat delay: what a window shortcut's
  `repeat:` option (`Hob.Command`) and a view's `phx-keydown` see when a person holds
  the key.
  """
  @spec press(UI.t(), atom() | String.t(), keyword()) :: UI.t()
  def press(%UI{} = ui, key, opts \\ []),
    do: NativeSession.press(ui, key, opts)

  @doc "Returns the rendered bounds for a stable element ID."
  @spec bounds(UI.t(), place()) :: map()
  def bounds(%UI{} = ui, target), do: NativeSession.bounds(ui, place!(ui, target))

  @doc "Runs native UI work until GPUI is parked."
  @spec settle(UI.t()) :: UI.t()
  def settle(%UI{} = ui), do: NativeSession.settle(ui)

  @doc "Advances GPUI's deterministic clock by the given milliseconds."
  @spec advance(UI.t(), non_neg_integer()) :: UI.t()
  def advance(%UI{} = ui, milliseconds),
    do: NativeSession.advance(ui, milliseconds)

  @doc """
  The window's accessibility tree as a screen reader gets it: built from the AccessKit
  tree GPUI hands the platform's accessibility adapter (VoiceOver, UI Automation,
  AT-SPI), with the names those adapters compute. Returns the YAML-like outline
  `Hob.Inspector.aria_snapshot/2` gives, one line per node with its role, accessible
  name, `#id` (the element's `id`), state and value:

      - button "Scan" #scan [focused]
      - group "Plan" #plan:
        - radio "Free" [selected]
      - status "Saved" #status [live=polite]

  Options: `within: target` outlines one element (a target as `accessible/2` takes),
  `format: :tree` returns the nodes (`role`, `name`, `id`, `value`, `description`,
  `checked`, `selected`, `expanded`, `focused`, `enabled: false`, `live`,
  `multiline: true` on a multi-line text field, `children`)
  instead. Only for native UIs (`use Hob.Test, native: ...`).
  """
  @spec aria_snapshot(UI.t(), keyword()) :: String.t() | [map()]
  def aria_snapshot(%UI{} = ui, opts \\ []) do
    nodes = ui |> NativeSession.accessibility() |> Hob.Test.Accessible.tree()

    nodes =
      case Keyword.fetch(opts, :within) do
        {:ok, target} ->
          case Hob.Test.Accessible.find(nodes, target) do
            nil -> raise ArgumentError, "no accessible element matches #{inspect(target)}"
            node -> [node]
          end

        :error ->
          nodes
      end

    if opts[:format] == :tree, do: nodes, else: Hob.Inspector.A11y.outline(nodes)
  end

  @doc """
  One node of the window's accessibility tree (see `aria_snapshot/2`), or `nil` when
  nothing matches: `target` is an element `id`, `:focused` (the node with keyboard
  focus), or `role:`, `name:` (a string or a regex) and `id:` to match.

      assert %{role: "button", name: "Save", focused: true} = accessible(ui, "save")
      assert %{id: "pro"} = accessible(ui, :focused)
      assert %{live: "polite", name: "Saved"} = accessible(ui, role: :status)
  """
  @spec accessible(UI.t(), String.t() | integer() | :focused | keyword() | map()) ::
          map() | nil
  def accessible(%UI{} = ui, target) do
    ui
    |> NativeSession.accessibility()
    |> Hob.Test.Accessible.tree()
    |> Hob.Test.Accessible.find(target)
  end

  @doc """
  Dispatches a click event and returns the updated snapshot.

  Pass `modifiers: [:shift]` (any of `:primary`, `:ctrl`, `:alt`, `:shift`, in
  that order) to dispatch a pointer click made while those modifiers are held.

  For a `Hob.Window`, takes the tag of `on_click`, of a menu item or of a shortcut, or an element that
  has an `on_click`, named as for `Hob.Tree.find!/2`, and returns the window:

      click(window, {:remove, 3})
      click(window, id: "save")
      click(window, text: "Save", modifiers: [:shift])

  A list of keywords always names an element. For a tag that is one, write
  `click(window, on_click: [sort: :name])`.
  """
  @spec click(GenServer.server(), String.t(), keyword()) :: Snapshot.t()
  @spec click(Window.t(), term(), keyword()) :: Window.t()
  def click(runtime, event, opts \\ [])
  def click(%Window{} = window, tag, opts), do: Window.click(window, tag, opts)

  def click(runtime, event, opts) do
    case Keyword.get(opts, :modifiers, []) do
      [] -> dispatch_named(runtime, :click, event, opts)
      modifiers -> dispatch_value(runtime, :click, event, %{modifiers: modifiers}, opts)
    end
  end

  @doc """
  Dispatches a change event and returns the updated snapshot.

  For a `Hob.Window`, takes the tag of `on_change`, or an element that has one, and returns the
  window:

      change(window, :name, "Ada")
      change(window, [id: "name"], "Ada")
  """
  @spec change(GenServer.server(), String.t(), term(), keyword()) :: Snapshot.t()
  @spec change(Window.t(), term(), term(), []) :: Window.t()
  def change(runtime, event, value, opts \\ []),
    do: dispatch_value(runtime, :change, event, value, opts)

  @doc """
  Opens the item `id` of a list, table or tree: its `phx-activate`, as Enter and a
  double-click send it.
  """
  @spec activate(GenServer.server(), String.t(), String.t() | integer(), keyword()) ::
          Snapshot.t()
  def activate(runtime, event, id, opts \\ [])

  def activate(%Window{} = window, tag, id, []),
    do: Window.dispatch(window, {:activate, tag, Hob.Schema.id_text(id)})

  def activate(runtime, event, id, opts) when is_integer(id) or (is_binary(id) and id != ""),
    do: change(runtime, event, Hob.Schema.id_text(id), opts)

  @doc """
  Dispatches an input submission with its current string value. For a `Hob.Window`, takes the tag of
  `on_submit`, or an element that has one, as `change/3` does.
  """
  @spec submit(GenServer.server(), String.t(), String.t(), keyword()) :: Snapshot.t()
  def submit(runtime, event, value, opts \\ []) when is_binary(value),
    do: dispatch_value(runtime, :submit, event, value, opts)

  @doc "Delivers a deterministic source-backed virtual-list range request."
  @spec range(GenServer.server(), String.t(), non_neg_integer(), non_neg_integer(), keyword()) ::
          Snapshot.t()
  def range(runtime, event, first, last, opts \\ [])
      when is_integer(first) and first >= 0 and is_integer(last) and last >= first do
    dispatch_value(runtime, :range, event, %{first: first, last: last}, opts)
  end

  @doc "Dispatches a deterministic sortable data-table header selection."
  @spec table_sort(GenServer.server(), String.t(), String.t(), keyword()) :: Snapshot.t()
  def table_sort(runtime, event, column_id, opts \\ [])

  def table_sort(%Window{} = window, tag, column_id, []),
    do: Window.dispatch(window, {:sort, tag, column_id})

  def table_sort(runtime, event, column_id, opts)
      when is_binary(column_id) and column_id != "",
      do: change(runtime, event, column_id, opts)

  @doc "Dispatches a deterministic data-table cell selection."
  @spec table_cell_select(
          GenServer.server(),
          String.t(),
          String.t(),
          String.t(),
          keyword()
        ) :: Snapshot.t()
  def table_cell_select(runtime, event, row_id, column_id, opts \\ [])

  def table_cell_select(%Window{} = window, tag, row_id, column_id, []),
    do: Window.dispatch(window, {:cell_change, tag, [row_id, column_id]})

  def table_cell_select(runtime, event, row_id, column_id, opts)
      when is_binary(row_id) and row_id != "" and is_binary(column_id) and column_id != "",
      do: change(runtime, event, [row_id, column_id], opts)

  @doc "Acknowledges deterministic copying of a selected code-viewer line."
  @spec copy_selected_line(GenServer.server(), String.t(), keyword()) :: Snapshot.t()
  def copy_selected_line(runtime, event, opts \\ [])

  def copy_selected_line(%Window{} = window, tag, []),
    do: Window.dispatch(window, {:copy, tag, %{}})

  def copy_selected_line(runtime, event, opts), do: dispatch_named(runtime, :copy, event, opts)

  @doc "Selects deterministic file bytes for a display-side button file read."
  @spec file_select(GenServer.server(), String.t(), String.t(), binary(), keyword()) ::
          Snapshot.t()
  def file_select(runtime, event, name, data, opts \\ [])

  def file_select(%Window{} = window, tag, name, data, []),
    do: Window.dispatch(window, {:file, tag, {:ok, %{name: name, data: data}}})

  def file_select(runtime, event, name, data, opts)
      when is_binary(name) and name != "" and is_binary(data) do
    dispatch_value(
      runtime,
      :file_read,
      event,
      %{operation_id: 0, status: :selected, name: name, size: byte_size(data), data: data},
      opts
    )
  end

  @doc "Cancels a deterministic display-side button file read."
  @spec file_cancel(GenServer.server(), String.t(), keyword()) :: Snapshot.t()
  def file_cancel(runtime, event, opts \\ [])

  def file_cancel(%Window{} = window, tag, []),
    do: Window.dispatch(window, {:file, tag, :cancelled})

  def file_cancel(runtime, event, opts),
    do: dispatch_value(runtime, :file_read, event, %{operation_id: 0, status: :cancelled}, opts)

  @doc "Selects a controlled form value and returns the updated snapshot."
  @spec select(GenServer.server(), String.t(), String.t() | nil, keyword()) :: Snapshot.t()
  def select(runtime, event, value, opts \\ []), do: change(runtime, event, value, opts)

  @doc "Dispatches a slider release event and returns the updated snapshot."
  @spec release(GenServer.server(), String.t(), number(), keyword()) :: Snapshot.t()
  def release(runtime, event, value, opts \\ []),
    do: dispatch_value(runtime, :release, event, value, opts)

  @doc """
  Dispatches one application drag-and-drop fact and returns the updated snapshot.

  `kind` is `:item_drag_start` or `:item_drag_end` with `[drag_id]`, or
  `:item_drag_over` or `:item_drop` with `[drag_id, target_id, side]` where
  `side` is `"before"` or `"after"`.
  """
  @spec item_drag(
          GenServer.server(),
          :item_drag_start | :item_drag_end | :item_drag_over | :item_drop,
          String.t(),
          [String.t()],
          keyword()
        ) :: Snapshot.t()
  def item_drag(runtime, kind, event, value, opts \\ [])

  def item_drag(%Window{} = window, kind, tag, [drag_id | place], [])
      when kind in [:item_drag_start, :item_drag_end, :item_drag_over, :item_drop] do
    info =
      case place do
        [] ->
          %{drag_id: drag_id}

        [_target_id, side] ->
          %{drag_id: drag_id, side: if(side == "before", do: :before, else: :after)}
      end

    "item_" <> kind = Atom.to_string(kind)
    Window.dispatch(window, {String.to_existing_atom(kind), tag, info})
  end

  def item_drag(runtime, kind, event, value, opts)
      when kind in [:item_drag_start, :item_drag_end, :item_drag_over, :item_drop],
      do: dispatch_value(runtime, kind, event, value, opts)

  @doc """
  Dispatches one `phx-pointer` fact and returns the updated snapshot: `phase` (`:down`,
  `:move` or `:up`) at `{x, y}` relative to a container of `{width, height}`.
  """
  @spec pointer(
          GenServer.server(),
          String.t(),
          :down | :move | :up,
          {number(), number()},
          {number(), number()},
          keyword()
        ) :: Snapshot.t()
  def pointer(runtime, event, phase, at, size, opts \\ [])

  def pointer(%Window{} = window, tag, phase, at, size, []),
    do: Window.dispatch(window, {:pointer, tag, Hob.Event.Value.pointer(phase, at, size)})

  def pointer(runtime, event, phase, {x, y}, {width, height}, opts)
      when phase in [:down, :move, :up] do
    code = Enum.find_index([:down, :move, :up], &(&1 == phase))
    dispatch_value(runtime, :pointer, event, [code, x, y, width, height], opts)
  end

  @doc "Dispatches a combobox search event and returns the updated snapshot."
  @spec search(GenServer.server(), String.t(), String.t(), keyword()) :: Snapshot.t()
  def search(runtime, event, query, opts \\ []),
    do: dispatch_value(runtime, :search, event, query, opts)

  @doc """
  Enables a `Hob.Stub` fake for the duration of the current ExUnit test, starting the
  stub registry if it is not already running and resetting the stub automatically on test
  exit.

  Accepts either:

    * `stub(FakeModule, with_value, opts \\\\ [])` — registers `FakeModule` (if needed)
      and enables it with `with_value`; `opts` may pass `sink: pid`.
    * `stub(:name, with_value, opts \\\\ [])` — enables an already-registered stub by
      name.
    * `stub(:name, FakeModule, with_value)` — registers `FakeModule` (checking its name
      matches `:name`) and enables it with `with_value`.
  """
  @spec stub(module() | atom() | String.t(), term(), term()) :: map()
  def stub(target, arg2, arg3 \\ []) do
    ensure_stub_registry!()

    {name, module, with_value, opts} = parse_stub_args!(target, arg2, arg3)

    if module do
      Hob.Stub.register(module)
    end

    if sink = opts[:sink] do
      Hob.Stub.sink(name, sink)
    end

    reply = Hob.Stub.enable(name, with_value)

    ExUnit.Callbacks.on_exit(fn ->
      if Hob.Stub.running?() do
        try do
          Hob.Stub.reset(name)
        rescue
          ArgumentError -> :ok
        end
      end
    end)

    reply
  end

  @doc """
  Returns the recorded calls for `stub` (a stub name or `Hob.Stub` module) in the
  current test. Options: `:fun` (filter by function name atom or string), `clear: true`
  (clear the stub's call log after reading).
  """
  @spec stub_calls(module() | Hob.Stub.name(), keyword()) :: [Hob.Stub.call_entry()]
  def stub_calls(stub, opts \\ []) do
    name =
      if stub_module?(stub),
        do: stub.__stub__(:name),
        else: stub

    Hob.Stub.calls(name, opts)
  end

  # The ID under which the native UI knows an element. For the pointer that may be one around it, which
  # has the click of a person too: a row with that text in it.
  defp place!(ui, target, around? \\ false)

  defp place!(ui, [{name, _value} | _more] = selector, around?) when is_atom(name) do
    entries = ui |> NativeSession.tree() |> Hob.Tree.entries()
    entry = Hob.Tree.one!(entries, selector)
    whole!(entry, selector)

    case with_id(Enum.reverse(Hob.Tree.to(entries, entry)), around?) do
      nil ->
        raise ArgumentError,
              "the #{entry.element.type} with #{Selector.written(selector)} has no id:, and a native " <>
                "UI knows elements by it. Give it one"

      id ->
        id
    end
  end

  defp place!(ui, "#" <> _id = target, _around?) do
    tree = NativeSession.tree(ui)
    if Hob.Tree.find(tree, id: target), do: target, else: Hob.Tree.find(tree, target)
  end

  defp place!(_ui, target, _around?), do: target

  # The element, or the nearest around it, up to the one that a click on the text is for.
  defp with_id([%{element: %{attrs: %{id: id}}} | _around], _around?) when id != nil, do: id

  defp with_id([%{element: element} | around], true) do
    if Tag.bound?(element.attrs, :"phx-click") or not Enum.any?(around, &clicked?/1),
      do: nil,
      else: with_id(around, true)
  end

  defp with_id(_entries, _around?), do: nil

  defp clicked?(%{element: element}), do: Tag.bound?(element.attrs, :"phx-click")

  # The UI knows where a tab bar is, and not where one of its tabs is.
  defp whole!(%{element: element}, selector) do
    if selector[:text] && Selector.option(Hob.Window.Shown.options(element), selector[:text]) do
      raise ArgumentError,
            "#{Selector.written(selector)} is an option of the #{Hob.Window.Shown.described(element)}, " <>
              "and a native UI only knows where all of that is. Click a point: click(ui, {x, y}), with " <>
              "bounds/2"
    end
  end

  defp ensure_stub_registry! do
    unless Hob.Stub.running?() do
      ExUnit.Callbacks.start_supervised!({Hob.Stub, enabled: true, fakes: []})
    end

    :ok
  end

  defp parse_stub_args!(target, arg2, arg3) do
    cond do
      stub_module?(arg2) ->
        mod_name = arg2.__stub__(:name)

        unless target == mod_name or to_string(target) == Atom.to_string(mod_name) do
          raise ArgumentError,
                "stub name #{inspect(target)} does not match #{inspect(arg2)}'s name #{inspect(mod_name)}"
        end

        {mod_name, arg2, arg3, []}

      stub_module?(target) and is_list(arg3) ->
        {target.__stub__(:name), target, arg2, arg3}

      (is_atom(target) or is_binary(target)) and is_list(arg3) ->
        {target, nil, arg2, arg3}

      true ->
        raise ArgumentError,
              "invalid arguments to Hob.Test.stub/3: #{inspect({target, arg2, arg3})}"
    end
  end

  defp stub_module?(mod) when is_atom(mod) and not is_nil(mod),
    do: Code.ensure_loaded?(mod) and function_exported?(mod, :__stub__, 1)

  defp stub_module?(_other), do: false

  defp session_opts!(_name, true), do: []
  defp session_opts!(_name, opts) when is_list(opts), do: opts
  defp session_opts!(_name, nil), do: nil

  defp session_opts!(name, other) do
    raise ArgumentError,
          "expected #{inspect(name)} to be true or a keyword list, got: #{inspect(other)}"
  end

  defp dispatch_named(runtime, type, event, opts) do
    {_handled, snapshot} =
      dispatch(runtime, %{
        type: type,
        window_id: event_window_id(runtime, opts),
        event: event
      })

    snapshot
  end

  defp dispatch_value(%Window{} = window, type, tag, value, []),
    do: Window.dispatch(window, {type, tag, value})

  defp dispatch_value(runtime, type, event, value, opts) do
    {_handled, snapshot} =
      dispatch(runtime, %{
        type: type,
        window_id: event_window_id(runtime, opts),
        event: event,
        value: value
      })

    snapshot
  end

  defp find_window!(source, predicate, description) do
    Enum.find(snapshot(source).windows, predicate) ||
      raise ArgumentError, "Hob snapshot has no window with #{description}"
  end

  defp event_window_id(runtime, opts) do
    runtime
    |> window_snapshot(Keyword.get(opts, :window, :first))
    |> Map.fetch!(:id)
  end
end
