defmodule Hob.Windows do
  @moduledoc """
  The coordinator: opens windows by name, closes them, and restarts one whose process dies.

  An app has a module of its own for it, which says who the app is:

      defmodule Notes.Windows do
        use Hob.Windows, otp_app: :notes, name: "Notes", id: "com.example.notes"
      end

  The app's supervisor starts it, with the windows that are open from the start:

      children = [{Notes.Windows, open: [{:main, Notes.Window}]}]

  And `Notes.Windows.open(:about, Notes.About)` opens another from anywhere. The module has the functions
  here, without the first argument. After `use Hob.Windows` come:

    * `:otp_app` - the app's name in `mix.exs`. Required. Options of `start_link/1` can also stand in its
      config, such as `config :notes, Notes.Windows, native: Hob.Test.Native` for the tests. What the
      supervisor gives wins.
    * `:name` - what people call the app, for its menus and the system. Made from `:otp_app` by default.
    * `:id` - what the system knows the app by, for its icon in the taskbar, and for packages: a domain of
      yours, backwards, and the app's name. Without one the app runs, and `mix hob.doctor` shows the line
      to add.
    * `:icon` - a `Hob.Application.Icon`. By default `priv/branding/icon.png`, if it is there
      (`mix hob.icon`).

  It is for `Hob.Window` modules only; the windows of a `Hob.Application` belong to `Hob.Runtime`.

  Adapted from `Mob.Router`. Windows are linked to this process and it traps exits, so they
  come down with it while a crash in one is only a message here. It isn't a `Supervisor`
  because a restarted window has to keep its name and ID.

  A process that dies doesn't take the window off the screen: the window keeps its place, its size,
  the focus and its last picture, and the restarted process takes it over (`c:Hob.Native.keep/1`).
  It closes only when it is given up on. If the user closes it before the new process is ready it
  closes at once: there is no state to ask about.

  It hears of what opens, closes and focuses windows, of tasks that were cut off with one, and of
  nothing else. Clicks, edits, async
  results and renders stay between the window's process and `Hob.Native`.

  It never waits for a window either, so one that is stuck, or slow in `mount/2`, holds up no
  other. Two things follow:

    * A window that is closing still has its name. Opening that name waits until it is gone,
      and then opens a new window with a new ID. So a `terminate/2` that saves something has
      finished before the next `mount/2` loads it.
    * A window whose process dies while it is asked to close, by its close button, `close/3`
      or another window, is not restarted. Its state is gone either way.

  ## Quitting

  `quit/1`, or Quit in the menus, asks the windows one after the other through `handle_close/1`. None
  closes before all have agreed. The first that stays ends it: it gets the focus, and every window
  is as before. A window that is opened meanwhile is asked too, also one that the last window opens in
  its `handle_close/1`. Once all have agreed they are closed, and from then on no window opens:
  `open/5` returns `{:error, :closed}`. When their processes have ended, `terminate/2` included, and the
  tasks that `Hob.Socket.start_async/4` runs with `on_close: :finish` are done, the app stops
  (`:on_quit`). All those tasks together have the `:close_timeout`, or 5 seconds if that is `:infinity`.

  A window that crashes as it is asked stays closed, and so doesn't stand in the way. One that gives no
  answer within the `:close_timeout`, or 5 seconds if that is `:infinity`, ends the quit. If it still hasn't answered when the user asks to
  quit again, it is not asked any more, and closed with the others.

  When the system ends the session, a window that gives no answer in the short time there is counts as
  agreed: the app would be killed otherwise. One that stays still keeps the app, if the system lets it.

  ## A window that doesn't answer

  A window whose process is busy, or hangs, can't say whether it may close. If it gives no answer to its
  close button within the `:close_timeout`, or 5 seconds if that is `:infinity`, the user is asked, in
  that window: "Notes isn't responding", with Wait and Close. hob does nothing by itself, as busy and
  hanging look the same from outside. The question goes away when the window answers after all.

  Close kills the process, without its `terminate/2`, and what wasn't saved is lost; the question says so.
  With Wait the window stays, and the next click on its close button starts the time again. Meanwhile
  `list/2` gives the window the status `:not_responding`.

  Work that takes long belongs in `Hob.Socket.start_async/4`. Then the window always answers.

  ## Light and dark

  The app is as the system is, and changes with it. Then the window's background, the components and
  everything with a colour of `Hob.Theme` (`bg-background`, `text-muted-foreground`) change at once in
  every window, without a new `render/1`. A colour like `bg-white` stays. Each window is told how the
  app is drawn, `{:window, :appearance, :dark}`, after its first picture and with each change.

  `appearance: :light` or `:dark` fixes it. `set_appearance/2` changes it while the app runs, as for a
  setting; the app keeps the setting itself (`Hob.Settings`). There is one theme for the whole app. If
  it has a `Hob.Display.Native` with a `:theme` as well, who sets it last wins.

  ## The last window

  When no window is left, whoever closed the last one, the app ends on Windows and Linux. On macOS it
  stays, as apps do there, and a click on the Dock opens the windows of `:open` again. Every window counts,
  a small one too. `:on_last_window_closed` of `start_link/1` changes it, which an app with an icon in the
  tray needs.

  A window that opens another as it closes isn't the last, nor is one whose process is only being
  restarted. One that is given up on, after it has crashed too often, is, and then the exit status of the app is 1.

  The app ends as with `quit/1`: it waits for the tasks with `on_close: :finish`, and `:on_quit` says how it ends. In `iex` it goes on, and the log says how to open the
  windows again. In tests nothing ends.

  `config :hob, :stay_running, true` keeps the VM running whatever the app says, also after Quit. It is for a
  program that runs the app and must go on, such as `mix hob.host`, and is set before the app starts. The
  windows are asked and closed as ever, and `reopen/0` opens the first ones again.

  Inside a window's callback, use `Hob.Socket.open_window/5` and `Hob.Socket.close_window/2`,
  which don't wait. `open/5` and `close/3` do, and two windows that wait for each other wait
  for ever. Where the window would wait for itself they return `{:error, :own_window}`.
  """

  use GenServer

  require Logger

  alias Hob.Socket
  alias Hob.Window.CrashReport
  alias Hob.Window.Finishing
  alias Hob.Window.Options
  alias Hob.Window.Server
  alias Hob.Windows.App
  alias Hob.Windows.Running

  @default_max_restarts 5
  @default_restart_window_ms 10_000
  @default_close_timeout_ms 5_000
  # Also with a `:close_timeout` of `:infinity`. A window may have for ever to save, but a stuck one
  # mustn't make it impossible to quit.
  @quit_answer_ms 5_000
  # How long a quit waits for a `terminate/2` before the log says for whose.
  @quit_patience_ms 5_000

  @options [
    :native,
    :name,
    :app,
    :open,
    :ui_scale,
    :max_restarts,
    :restart_window_ms,
    :close_timeout,
    :on_quit,
    :on_last_window_closed,
    :app_name,
    :read_menus,
    :appearance,
    :theme_colors,
    :dev_warnings,
    # Not for apps (`child_spec/1`).
    :tasks_of
  ]

  # The longest `Process.send_after/3` takes.
  @max_timeout_ms 4_294_967_295

  defstruct [
    :native,
    :max_restarts,
    :restart_window_ms,
    :close_timeout,
    :on_quit,
    :on_last_window_closed,
    :read_menus,
    :appearance,
    :theme_colors,
    :dev_warnings,
    :app,
    # The windows of `:open`.
    first: [],
    # Until those have been asked for, no window is the last.
    starting: false,
    # Whether a window has been open since there was none.
    shown: false,
    # Whether the first windows are to open again once a quit is done, if the app goes on then.
    reopen: false,
    # 1 if the window that went last was given up on.
    exit_status: 0,
    # What the app is called, if it says so.
    app_name: nil,
    # Whose windows these are, for the tasks that outlive them (`Hob.Window.Finishing`).
    tasks_of: nil,
    # Of which tasks the log has said that they were cut off.
    ended_tasks: MapSet.new(),
    # `nil`, or how far a quit is: `{:asking, asked}`, `{:closing, ids}`, or `{:finishing, tasks}` while
    # tasks still run that outlive their windows.
    quit: nil,
    quit_patience: nil,
    # When the system wants to be done with the app, in monotonic time, if it is what quits it.
    system_waits_until: nil,
    # The windows that didn't answer a quit in time, and still haven't.
    silent: MapSet.new(),
    windows: %{},
    # The windows that are to get the focus once they are open, by ID, the last one asked for
    # first. Once one gets it, those asked for before it have lost their turn.
    wanted: [],
    # The window that has the focus, as the native side says. `nil` while another app has it. It
    # doesn't change when a window's process dies: the window is still there.
    focused: nil,
    # Who is told what the windows handle (`observe/2`).
    observers: [],
    # The process that answers the tools, once one has asked (`Hob.Inspector.Windows`).
    inspector: nil
  ]

  @doc false
  defmacro __using__(opts) do
    quote do
      require Hob.Windows.App
      Hob.Windows.App.define(unquote(opts))
    end
  end

  @typedoc "A window in `:open` of `start_link/1`, as the arguments of `open/5`."
  @no_such_open "it opens nothing. The first windows are named where the app starts: " <>
                  "{MyApp.Windows, open: [{:main, MyApp.Main}]}, with `use Hob.Windows` in MyApp.Windows"

  # What to write for the first window, in a message.
  @first """
  An app says once who it is, and which windows it opens first:

      defmodule MyApp.Windows do
        use Hob.Windows, otp_app: :my_app, name: "My App", id: "com.example.my_app"
      end

      # among the children of MyApp.Application
      {MyApp.Windows, open: [{:main, MyApp.Main}]}
  """

  @type first_window ::
          {Socket.window_name(), module()}
          | {Socket.window_name(), module(), args :: map()}
          | {Socket.window_name(), module(), args :: map(), opts :: keyword()}

  @typedoc """
  Something wrong with a window's menus: the positions that lead to it, from 0, and what kind
  of problem it is. The kind is logged, so it mustn't hold a label or anything else from the
  assigns.
  """
  @type menu_problem :: {path :: [non_neg_integer()], kind :: atom()}

  @type target :: Socket.window_name() | Hob.Native.window_id()
  @type window_info :: %{
          id: Hob.Native.window_id(),
          name: Socket.window_name(),
          title: String.t(),
          module: module(),
          pid: pid(),
          focused: boolean(),
          status: :ok | :busy | :opening | :restarting | :not_responding,
          assigns: map() | nil,
          tree: term(),
          menus: term(),
          async_count: non_neg_integer() | nil
        }

  @doc """
  Starts the coordinator. The screen has one: while it runs, a second one with the same `:native`
  gets `{:error, :already_followed}`.

    * `:native` - the module implementing `Hob.Native`: `Hob.Native.GPUI`, or a stand-in in a
      test. Required.
    * `:name` - the name to register the process under. A module with `use Hob.Windows` gives its own.
    * `:app` - a module with `use Hob.Windows`, which says the app's name, ID and icon. It gives itself.
    * `:open` - the windows to open first, as `{name, module}`, `{name, module, args}` or
      `{name, module, args, opts}` (`open/5`). One after the other, so the last one has the focus.
      `start_link/1` returns once they are open. If one can't be, it returns the error, and the app
      doesn't start. One that closes itself in `mount/2` is no error.

      They open again when the supervisor restarts this process, with the same `args`: a window reads what
      it shows from where it is kept, in `mount/2`. Windows that were opened later don't come back.
    * `:ui_scale` - how large every window is drawn, as in `set_ui_scale/2`. `:system` by default.
    * `:max_restarts` and `:restart_window_ms` - how many times a window is restarted within
      that time before it is given up on. 5 in 10,000 ms by default.
    * `:close_timeout` - how long a window's process gets to end, its `terminate/2` included,
      before it is killed, in milliseconds or `:infinity`. 5,000 by default.
    * `:on_quit` - what happens once every window has agreed to quit and is closed: `:stop`, for
      `System.stop/1`, or a function without arguments. By default `:stop`, but in `iex` a line in the
      log says that the app would end here. In tests it is never more than that line.
    * `:on_last_window_closed` - what happens when no window is left ("The last window" above): `:system`,
      the default, for what is usual there, `:quit` on Windows and Linux and `:stay` on macOS and in tests;
      `:quit` or `:stay` everywhere; or a function without arguments, which runs in a process of its own and
      decides:

          on_last_window_closed: fn -> unless Notes.Sync.running?(), do: Notes.Windows.quit() end

    * `:app_name` - the app's name in the menu items hob adds, such as About. By default that of `:app`,
      or `"App"`.
    * `:appearance` - whether the app is light or dark: `:system`, the default, to follow the system,
      `:light` or `:dark`. `set_appearance/2` changes it. ("Light and dark" above.)
    * `:theme_colors` - the app's own colours, by mode (`Hob.Theme`):
      `%{light: %{primary: 0x0F766E}, dark: %{primary: 0x2DD4BF}}`.
    * `:read_menus` - a function that turns what `menus/1` returned into the menus for the
      native side, and says what was wrong with it: `term -> {[map], [menu_problem]}`. By
      default `Hob.Menu.normalize/2` with the `:app_name`. It is called again only when what
      `menus/1` returned has changed, so its answer must depend on nothing else.
    * `:dev_warnings` - whether to tell what is only for the developer. By default only where Mix is
      running, and not in its `:prod` environment. It logs a UI event no clause matches, and each
      problem with the menus, once until the window is opened again. And the
      log says in full why something failed. Without it, a message, an argument or a window's name
      that isn't an atom is `:redacted`: it can hold what a person typed.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    _valid = close_timeout!(opts)
    :ok = check_on_quit!(opts)
    :ok = check_on_last_window_closed!(opts)
    _appearance = appearance!(Keyword.get(opts, :appearance, :system))
    _colors = theme_colors!(opts)
    _valid = opts |> Keyword.get(:ui_scale, :system) |> ui_scale!()
    :ok = check_native!(opts[:native])
    :ok = check_app!(opts[:app])
    first = opts |> Keyword.get(:open, []) |> first_windows!()
    {server_opts, init_opts} = opts |> Keyword.put(:open, first) |> Keyword.split([:name])

    with {:ok, pid} <- GenServer.start_link(__MODULE__, init_opts, server_opts),
         do: open_first(pid, first)
  end

  defp check_on_last_window_closed!(opts) do
    wish = Keyword.get(opts, :on_last_window_closed, :system)

    unless wish in [:system, :quit, :stay] or is_function(wish, 0) do
      raise ArgumentError,
            "the option :on_last_window_closed must be :system, :quit, :stay or a function without " <>
              "arguments"
    end

    :ok
  end

  defp check_native!(nil),
    do: raise(ArgumentError, "the option :native is required: what draws the windows. " <> @first)

  defp check_native!(native) do
    unless is_atom(native) and Code.ensure_loaded?(native) do
      raise ArgumentError,
            "the option :native names no module that is there" <>
              if(native == Hob.Native.GPUI,
                do: ": Hob.Native.GPUI is in hob_native, which belongs in the deps of mix.exs",
                else: ""
              )
    end

    :ok
  end

  defp check_app!(app) do
    unless is_nil(app) or (is_atom(app) and App.of(app) != nil),
      do: raise(ArgumentError, "the option :app must be a module with use Hob.Windows")

    :ok
  end

  defp first_windows!(windows) when is_list(windows) do
    specs = Enum.map(windows, &first_window!/1)
    names = Enum.map(specs, & &1.name)

    if names != Enum.uniq(names),
      do: raise(ArgumentError, "two windows in the option :open have the same name")

    specs
  end

  defp first_windows!(_other), do: raise(ArgumentError, first_window_rule())

  defp first_window!({name, module}), do: first_window!({name, module, %{}, []})
  defp first_window!({name, module, args}), do: first_window!({name, module, args, []})

  defp first_window!({name, module, args, opts}) do
    :ok = Options.check_args!(args)

    unless Socket.valid_name?(name),
      do: raise(ArgumentError, "a window in the option :open has a name that can't be one")

    unless is_atom(module) and Code.ensure_loaded?(module),
      do: raise(ArgumentError, "a window in the option :open names no module that is there")

    spec(name, module, args, Options.new!(module, opts))
  end

  defp first_window!(_other), do: raise(ArgumentError, first_window_rule())

  defp first_window_rule do
    "the option :open must be a list of {name, module}, {name, module, args} or " <>
      "{name, module, args, opts}, as in open: [{:main, Notes.Window}]"
  end

  # By the caller, so that the process itself never waits for a window.
  defp open_first(pid, specs) do
    Enum.find_value(specs, fn spec ->
      case GenServer.call(pid, {:open, spec}, :infinity) do
        {:ok, _id, _pid} -> nil
        {:error, :closed} -> nil
        {:error, reason} -> not_started(pid, reason)
      end
    end) || started(pid)
  end

  defp started(pid) do
    send(pid, :hob_started)
    {:ok, pid}
  end

  # The error is the answer, so the end of the process mustn't be an exit signal to the caller too.
  defp not_started(pid, reason) do
    Process.unlink(pid)
    GenServer.stop(pid, :shutdown)
    {:error, reason}
  end

  defp appearance!(appearance) when appearance in [:system, :light, :dark], do: appearance

  defp appearance!(other) do
    raise ArgumentError,
          "the appearance must be :system, :light or :dark, got: #{inspect(other)}"
  end

  defp theme_colors!(opts) do
    case Hob.Theme.parse(opts[:theme_colors]) do
      {:ok, colors} ->
        colors

      {:error, {:invalid_theme_colors, message}} ->
        raise ArgumentError, "theme_colors: " <> message
    end
  end

  defp check_on_quit!(opts) do
    case Keyword.get(opts, :on_quit, :stop) do
      :stop ->
        :ok

      fun when is_function(fun, 0) ->
        :ok

      _other ->
        raise ArgumentError, "the option :on_quit must be :stop or a function without arguments"
    end
  end

  @doc "A child specification that gives every window its `:close_timeout` when the app stops."
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) do
    shutdown =
      case close_timeout!(opts) do
        :infinity -> :infinity
        # For the windows, and again for the tasks that outlive them.
        timeout -> min(2 * timeout + 5_000, @max_timeout_ms)
      end

    # A restart uses the same specification, so the next one knows the tasks of this one.
    opts = Keyword.put_new_lazy(opts, :tasks_of, &make_ref/0)
    %{id: __MODULE__, start: {__MODULE__, :start_link, [opts]}, shutdown: shutdown}
  end

  defp close_timeout!(opts) do
    :ok = Options.check_names!(opts, @options)
    with {:ok, warn?} <- Keyword.fetch(opts, :dev_warnings), do: boolean!(warn?)
    timeout!(:close_timeout, Keyword.get(opts, :close_timeout, @default_close_timeout_ms))
  end

  # The value isn't told: it can be anything.
  defp boolean!(warn?) when is_boolean(warn?), do: warn?
  defp boolean!(_other), do: raise(ArgumentError, "the option :dev_warnings must be a boolean")

  defp timeout!(_option, :infinity), do: :infinity

  defp timeout!(_option, timeout) when is_integer(timeout) and timeout in 0..@max_timeout_ms,
    do: timeout

  defp timeout!(option, _other) do
    raise ArgumentError, "the option #{inspect(option)} must be milliseconds or :infinity"
  end

  @doc false
  # There is no window without a name and no server to guess. Who writes this looks for how an app opens its
  # first window. `@deprecated` is what says so while it compiles.
  @deprecated @no_such_open
  @spec open(term()) :: no_return()
  def open(_module), do: not_so!(1)

  @doc false
  @deprecated @no_such_open
  @spec open(term(), term()) :: no_return()
  def open(_module, _opts), do: not_so!(2)

  @spec not_so!(arity()) :: no_return()
  defp not_so!(arity) do
    raise ArgumentError,
          "there is no Hob.Windows.open/#{arity}. " <>
            @first <>
            """

            Later, a window opens another with open_window(socket, :details, MyApp.Details, %{id: id}), and
            any other code with MyApp.Windows.open(:details, MyApp.Details, %{id: id}).
            """
  end

  @doc """
  Opens a window named `name`, showing `module` mounted with `args`, and returns once it is
  open. The name is any term, such as `{:details, id}` (`t:Hob.Socket.window_name/0`). `opts` are
  those of `Hob.Window.Options`, and win over what follows the module's `use Hob.Window`. A wrong
  one raises `ArgumentError`, and so do `args` that aren't a map.

  If a window with that name is open already it is focused instead, and `module`, `args` and
  `opts` are ignored. `{:error, :closed}` means that it was closed before it was open, by
  itself in `mount/2` or by someone else, or that the app is quitting and closes its windows.

  What else can go wrong comes back in the same shape in development and in production: of an error of
  the app's or the system's only the atoms, as in `{:enoent, :redacted}`, and of an exception a
  `Hob.Window.CrashReport.RedactedError` with its module and the stacktrace. Its `:message` is `nil`
  in production. In development the reason in full is in the log (`:dev_warnings` of `start_link/1`).
  """
  @spec open(GenServer.server(), Socket.window_name(), module(), map(), keyword()) ::
          {:ok, Hob.Native.window_id(), pid()} | {:error, term()}
  def open(server, name, module, args \\ %{}, opts \\ []) do
    :ok = Options.check_args!(args)
    options = Options.new!(module, opts)

    cond do
      not Socket.valid_name?(name) ->
        {:error, :invalid_name}

      not is_atom(module) ->
        {:error, :invalid_module}

      true ->
        GenServer.call(server, {:open, spec(name, module, args, options)}, :infinity)
    end
  end

  @doc """
  Brings a window to the front, by name or ID, and asks the system to give it the focus.

  The system may refuse. A window that is still opening gets it once it is open, unless another
  was opened or focused since.
  """
  @spec focus(GenServer.server(), target()) :: :ok | {:error, :not_found}
  def focus(server, target), do: GenServer.call(server, {:focus, target})

  @doc """
  Closes a window by name or ID, and returns once its process has ended.

  The window's `handle_close/1` is asked first and can refuse, unless `force: true` is given.
  `:timeout` is the coordinator's `:close_timeout` by default. For a window that is asked, it
  is how long to wait: after `{:error, :timeout}` the window has still been asked, and may
  close later. For a forced close, it is how long the window's process gets before it is
  killed; one that is closing already may have less time left.

  An open of the same name that is still waiting for the window to go gives
  `{:error, :closed}` once it is gone.
  """
  @spec close(GenServer.server(), target(), keyword()) ::
          :ok | {:error, :refused | :not_found | :timeout | :own_window}
  def close(server, target, opts \\ []) do
    :ok = Options.check_names!(opts, [:force, :timeout])
    force? = Keyword.get(opts, :force, false)

    timeout =
      case Keyword.fetch(opts, :timeout) do
        {:ok, timeout} -> timeout!(:timeout, timeout)
        :error -> :default
      end

    unless is_boolean(force?) do
      raise ArgumentError, "the option :force must be a boolean"
    end

    GenServer.call(server, {:close, target, force?, timeout}, :infinity)
  end

  @doc """
  Quits the app if every window agrees, as Quit in the menus does ("Quitting" above).

  Returns at once, so a window may call it in a callback. While a quit is under way another does
  nothing.
  """
  @spec quit(GenServer.server()) :: :ok
  def quit(server) do
    send(
      GenServer.whereis(server) || raise(ArgumentError, "no Hob.Windows runs there"),
      {:hob_quit, :user}
    )

    :ok
  end

  @doc """
  Makes the app `:light` or `:dark`, or has it follow the `:system` ("Light and dark" above).

  Every open window has changed when it returns.
  """
  @spec set_appearance(GenServer.server(), :system | :light | :dark) :: :ok | {:error, term()}
  def set_appearance(server, appearance),
    do: GenServer.call(server, {:set_appearance, appearance!(appearance)}, :infinity)

  @doc """
  What was chosen for the app, and how it is drawn now: `%{chosen: :system, drawn: :dark}`. `drawn` is
  `nil` while no window has been open.
  """
  @spec appearance(GenServer.server()) :: %{
          chosen: :system | :light | :dark,
          drawn: :light | :dark | nil
        }
  def appearance(server), do: GenServer.call(server, :appearance)

  @doc """
  Opens the windows of `:open` that aren't open, as a click on the Dock does on macOS when there is no
  window. Returns at once. One that can't be opened is logged.
  """
  @spec reopen(GenServer.server()) :: :ok
  def reopen(server), do: GenServer.cast(server, :reopen)

  @doc "As `reopen/1`, for the only `Hob.Windows` that runs. Raises if there is none, or several."
  @spec reopen() :: :ok
  def reopen, do: reopen(Running.one!())

  @doc """
  Draws every window, now open or later, `scale` times as large as its templates say, like a
  browser's zoom: text, spacing, borders and boxes grow together, and so do the sizes a window opens
  with. Only the one-pixel borders and the corners of the controls of `Hob.UI` stay as they are.

  `:system`, which the coordinator starts with, is the text size the user has set for all apps, and is
  followed as it changes: Accessibility on Windows and macOS, Large Text or the text scaling factor
  under GNOME, the font size under KDE. A number, from 0.25 to 8, is for an app with a setting of its own. The system's
  text size counts for nothing then.

  Each open window hears `{:window, :ui_scale, scale}`. Places and sizes that events tell are as
  large as in the templates, whatever the scale is. The one exception is where a window itself is,
  `{:window, :place, placement}`: that is in points of the screen (`Hob.WindowPlacement`).
  """
  @spec set_ui_scale(GenServer.server(), number() | :system) :: :ok | {:error, term()}
  def set_ui_scale(server, scale), do: GenServer.call(server, {:set_ui_scale, ui_scale!(scale)})

  defp ui_scale!(:system), do: :system
  defp ui_scale!(scale) when is_number(scale) and scale >= 0.25 and scale <= 8, do: scale / 1
  defp ui_scale!(_other), do: raise(ArgumentError, ui_scale_rule())

  @doc false
  @spec ui_scale_rule() :: String.t()
  def ui_scale_rule,
    do:
      "the UI scale must be a number from 0.25 to 8, or :system; 1.5 is 150 %, and 150 would mean " <>
        "150 times as large"

  @doc false
  # The queues of tasks that a window with this name started and that outlive it (`Hob.Test`).
  @spec unfinished(GenServer.server(), Socket.window_name()) :: [pid()]
  def unfinished(server, name), do: GenServer.call(server, {:unfinished, name})

  @doc "Returns the process of an open window by name or ID, or `nil`."
  @spec whereis(GenServer.server(), target()) :: pid() | nil
  def whereis(server, target), do: GenServer.call(server, {:whereis, target})

  @doc """
  Lists the windows and their state, for tools and tests.

  The windows are asked from the calling process, all at once. One that doesn't answer
  within `:timeout` (5,000 ms by default, or `:infinity`) has the status `:busy` and no state, and so has the
  window this is called in. One that is not open yet has the
  status `:opening`, one that isn't there again after a crash `:restarting`, and one the user is being asked
  about, as it didn't answer its close button, `:not_responding`. `:focused` is whether it has the focus: none has while the user is in another
  app.
  """
  @spec list(GenServer.server(), keyword()) :: [window_info()]
  def list(server, opts \\ []) do
    :ok = Options.check_names!(opts, [:timeout])
    timeout = timeout!(:timeout, Keyword.get(opts, :timeout, 5_000))
    windows = GenServer.call(server, :list)

    deadline =
      if timeout == :infinity,
        do: :infinity,
        else: {:abs, System.monotonic_time(:millisecond) + timeout}

    windows
    |> Enum.map(fn window -> {window, ask_state(window)} end)
    |> Enum.map(fn {window, request} -> with_state(window, request, deadline) end)
    |> look_again(server)
  end

  # Some processes ended as they were asked. A window that is still there is being restarted, and was on the
  # screen all the time.
  defp look_again(windows, server) do
    if Enum.any?(windows, &match?({:ended, _window}, &1)) do
      there = MapSet.new(GenServer.call(server, :list), & &1.id)
      Enum.flat_map(windows, &still_there(&1, there))
    else
      windows
    end
  end

  defp still_there({:ended, %{id: id} = window}, there) do
    if id in there, do: [without_state(window, :restarting)], else: []
  end

  defp still_there(window, _there), do: [window]

  defp ask_state(%{status: status}) when status in [:opening, :restarting, :not_responding],
    do: nil

  defp ask_state(%{pid: pid}) when pid == self(), do: :own_window
  defp ask_state(%{pid: pid}), do: Server.request_info(pid)

  @no_state %{assigns: nil, tree: nil, menus: nil, async_count: nil}

  defp with_state(window, nil, _deadline), do: without_state(window, window.status)
  defp with_state(window, :own_window, _deadline), do: without_state(window, :busy)

  defp with_state(window, request, deadline) do
    case :gen_server.receive_response(request, deadline) do
      {:reply, state} -> Map.merge(window, state)
      :timeout -> without_state(window, :busy)
      {:error, _reason} -> {:ended, window}
    end
  end

  defp without_state(window, status),
    do: window |> Map.merge(@no_state) |> Map.put(:status, status)

  @doc """
  Tells `pid` from now on what every window handles, for tools and tests. Ends with either process.

  It is sent `{:hob_window, window_id, window_pid, what}`, with `what` one of:

    * `{:step, %{events: events, assigns: assigns, tree: tree, menus: menus}}` after a window has
      opened and each time it has handled something: the native events among it, and how the
      window is now. Windows that are open already send one at once.
    * `{:failed, callback, args, failure}` for a callback that raised or returned something wrong.
      `callback` is `:open` for all that runs before the window is shown, and `:render` for
      `menus/1` too. `args` are without the socket. `failure` is `{kind, reason, stacktrace}` or
      `{:bad_return_value, value}`.
    * `{:frame, number, tree}` when the native side has taken a tree, if it numbers them
      (`c:Hob.Native.tool/3`).
    * `{:unhandled, event}` for a UI event no clause of `handle_info/2` matched.
    * `{:tasks_ended, names}` when the window closes and tasks of it were cut off.
    * `{:opened, kind, target}` when a link or a file was handed to the system (`Hob.Socket.open_url/3`).

  `:hob_last_window_closed` each time no window is left, whatever closed the last one.

  And `{:hob_quit_ended, :open}` when a quit was called off, or `{:hob_quit_ended, :quit}` when every
  window is closed and the function in `:on_quit` has run.

  An event with what was typed into a masked field is `{:masked, event}` in all of these: show no one
  its value (`t:Hob.Native.drained/0`). What went wrong in a step comes before the step, and what went
  wrong in `terminate/2` before the process ends. Nothing is redacted: keep it out of logs.
  """
  @spec observe(GenServer.server(), pid()) :: :ok
  def observe(server, pid), do: GenServer.cast(server, {:observe, pid})

  @doc false
  @spec record_restart([integer()], non_neg_integer(), pos_integer(), integer()) ::
          {boolean(), [integer()]}
  def record_restart(restarts, max_restarts, window_ms, now_ms) do
    recent = Enum.filter(restarts, &(now_ms - &1 < window_ms))
    {length(recent) < max_restarts, [now_ms | recent]}
  end

  # ── GenServer callbacks ───────────────────────────────────────────────────

  # An entry in `windows`, by window ID:
  #
  #   * `spec`: what to open it with, again after a crash.
  #   * `status`: `:opening` until its process says it is open, also after a restart, when the
  #     native window is there already;
  #     `:closing` once it is certain to go, `:crashing` once it is to be restarted, while
  #     its terminate/2 runs.
  #   * `opener`: who asked for it, until it is open: `{:call, from}` or `:request`.
  #   * `asks`: the closes waiting for it to answer or go, as `ref => {from | nil, timer}`.
  #   * `waiting`: opens of the same name that came while it was not settled, newest first,
  #     as `{id, spec, opener, closes}`. The ID is for the window it will be if this one
  #     goes. `closes` are the asks that came after it and are about it too: if one of them
  #     is what makes this window go, it won't be one.
  #   * `restarts`: when it was restarted, newest first.
  #   * `kill_timer`: set while its process is ending, unless it may take for ever.
  #   * `crash`: why it is `:crashing`. It may have to be killed, and `:killed` says little.

  @impl GenServer
  def init(opts) do
    Process.flag(:trap_exit, true)
    native = Keyword.fetch!(opts, :native)
    state = new(native, opts)
    CrashReport.show_reasons(state.dev_warnings)

    scale = opts |> Keyword.get(:ui_scale, :system) |> ui_scale!()

    with :ok <- native.follow_focus(self()),
         :ok <- native.set_theme(state.appearance, state.theme_colors),
         :ok <- native.set_ui_scale(scale) do
      Running.enter()
      identify(opts[:app], state)
      {:ok, inspected_from_the_start(state)}
    else
      {:error, reason} -> {:stop, not_followed(reason)}
    end
  end

  # Before the first window opens: on Linux a window has the app's ID from then on.
  defp identify(nil, _state), do: :ok

  defp identify(module, state) do
    app = App.of(module)
    if is_nil(app.id) and state.dev_warnings and mix_env() != :test, do: log_no_id(app)

    with true <- function_exported?(state.native, :identify, 1),
         {:error, reason} <- state.native.identify(Map.take(app, [:module, :name, :id, :icon])),
         do: log_reason("[hob] the system wasn't told who the app is: ", reason)
  end

  defp log_no_id(app) do
    Logger.warning(
      "[hob] #{inspect(app.module)} has no id, so the system can't tell your app from others. Add one: " <>
        App.line_with_id(app) <> "\n" <> App.id_advice()
    )
  end

  defp inspected_from_the_start(state),
    do: if(Hob.Inspector.Server.enabled?(), do: inspected(state), else: state)

  defp log_reason(what, reason) do
    {reason, metadata} = CrashReport.report(fn -> CrashReport.format(reason) end)
    Logger.error(what <> reason, metadata)
  end

  defp not_followed(reason) do
    returned = CrashReport.returned(reason)

    if CrashReport.reasons_shown?() and returned != reason,
      do: log_reason("[hob] Hob.Windows did not start: ", reason)

    returned
  end

  defp new(native, opts) do
    %__MODULE__{
      native: native,
      max_restarts: Keyword.get(opts, :max_restarts, @default_max_restarts),
      restart_window_ms: Keyword.get(opts, :restart_window_ms, @default_restart_window_ms),
      close_timeout: Keyword.get(opts, :close_timeout, @default_close_timeout_ms),
      on_quit: Keyword.get_lazy(opts, :on_quit, &default_on_quit/0),
      on_last_window_closed: Keyword.get(opts, :on_last_window_closed, :system),
      app: opts[:app],
      app_name: app_name(opts),
      first: opts[:open],
      starting: opts[:open] != [],
      tasks_of: Keyword.get_lazy(opts, :tasks_of, &make_ref/0),
      read_menus: Keyword.get(opts, :read_menus, menu_reader(opts)),
      appearance: Keyword.get(opts, :appearance, :system),
      theme_colors: theme_colors!(opts),
      dev_warnings: Keyword.get_lazy(opts, :dev_warnings, &dev_warnings?/0)
    }
  end

  defp menu_reader(opts) do
    menu_opts = if name = app_name(opts), do: [app_name: name], else: []
    &Hob.Menu.normalize(&1, menu_opts)
  end

  defp app_name(opts) do
    Keyword.get_lazy(opts, :app_name, fn -> if opts[:app], do: App.of(opts[:app]).name end)
  end

  # As in the window's process: a failure here is redacted before OTP logs it, because its
  # stacktrace can hold this process's state.
  @impl GenServer
  def handle_call(request, from, state) do
    answer_call(request, from, state)
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  @impl GenServer
  def handle_info(message, state) do
    {:noreply, handle_message(message, state)}
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  @impl GenServer
  def handle_cast({:observe, pid}, state) do
    if pid in state.observers do
      {:noreply, state}
    else
      Process.monitor(pid)
      {:noreply, observed_by([pid | state.observers], state)}
    end
  end

  def handle_cast(:reopen, state), do: {:noreply, reopen_first(state)}

  def handle_cast(request, state) do
    log_unknown("cast", request)
    {:noreply, state}
  end

  # Unlike mob's router, which leaves its screens to the exit signal: whatever stops this
  # process stops the native side next, and then the VM. A window's terminate/2 has to be
  # done by then.
  @impl GenServer
  def terminate(reason, state) do
    monitors =
      Map.new(state.windows, fn {_id, entry} ->
        monitor = Process.monitor(entry.pid)
        Process.exit(entry.pid, :shutdown)
        {monitor, entry}
      end)

    timer = start_timer(:stop_windows_timeout, state.close_timeout)
    await_windows(monitors, state.native)
    cancel_timer(timer)

    # What the tasks need, such as a repo, stops after this. If this is a crash, the next Hob.Windows
    # finds them.
    if CrashReport.stopped?(reason),
      do: state.tasks_of |> Finishing.running() |> Finishing.await(answer_time(state))
  catch
    kind, reason -> CrashReport.reraise(kind, reason, __STACKTRACE__)
  end

  @impl GenServer
  def format_status(status), do: CrashReport.format_status(status, summary(status[:state]))

  # Arguments and options are the app's.
  defp summary(%__MODULE__{} = state) do
    windows =
      Map.new(state.windows, fn {id, entry} ->
        name = CrashReport.name(entry.spec.name)
        {id, %{name: name, module: entry.spec.module, status: entry.status}}
      end)

    %{windows: windows}
  end

  defp summary(_state), do: %{}

  # ── Calls ─────────────────────────────────────────────────────────────────

  defp answer_call({:open, spec}, {pid, _tag} = from, state) do
    entry = named(state, spec.name)

    if entry != nil and entry.pid == pid and not settled?(entry),
      do: {:reply, {:error, :own_window}, state},
      else: {:noreply, request_open(state, spec, {:call, from})}
  end

  defp answer_call({:set_ui_scale, scale}, _from, state),
    do: {:reply, state.native.set_ui_scale(scale), state}

  defp answer_call({:focus, target}, _from, state) do
    case move_focus(state, target) do
      nil -> {:reply, {:error, :not_found}, state}
      state -> {:reply, :ok, state}
    end
  end

  defp answer_call({:close, target, force?, timeout}, {pid, _tag} = from, state) do
    timeout = if timeout == :default, do: state.close_timeout, else: timeout

    case find(state, target) do
      nil -> {:reply, {:error, :not_found}, state}
      %{pid: ^pid} -> {:reply, {:error, :own_window}, state}
      entry -> {:noreply, close_window(state, entry, target, {force?, timeout}, from)}
    end
  end

  defp answer_call({:set_appearance, appearance}, _from, state) do
    case state.native.set_theme(appearance, state.theme_colors) do
      :ok -> {:reply, :ok, %{state | appearance: appearance}}
      {:error, _reason} = error -> {:reply, error, state}
    end
  end

  defp answer_call(:appearance, _from, state) do
    {:reply, %{chosen: state.appearance, drawn: state.native.appearance()}, state}
  end

  defp answer_call({:unfinished, window}, _from, state),
    do: {:reply, Finishing.running(state.tasks_of, window), state}

  defp answer_call({:whereis, target}, _from, state) do
    entry = find(state, target)
    {:reply, if(entry != nil and entry.status != :closing, do: entry.pid), state}
  end

  defp answer_call(:list, _from, state) do
    windows =
      for {id, entry} <- Enum.sort(state.windows), entry.status != :closing do
        %{
          id: id,
          name: entry.spec.name,
          title: entry.spec.options.title,
          module: entry.spec.module,
          pid: entry.pid,
          focused: state.focused == id,
          status: listed_status(entry)
        }
      end

    {:reply, windows, state}
  end

  # `Hob.Inspector` asks as it asks a `Hob.Runtime`. Crashing on any other call would take every
  # window down.
  defp answer_call(request, from, state) do
    if Hob.Inspector.Windows.answers?(request) do
      state = inspected(state)
      Hob.Inspector.Windows.forward(state.inspector, request, from)
      {:noreply, state}
    else
      log_unknown("call", request)
      {:noreply, state}
    end
  end

  defp listed_status(%{status: :open, unanswered: :asked}), do: :not_responding
  defp listed_status(%{status: :open}), do: :ok
  # Nobody waits for it to open: it was open before.
  defp listed_status(%{opener: nil}), do: :restarting
  defp listed_status(_entry), do: :opening

  defp inspected(%{inspector: nil} = state) do
    {:registered_name, name} = Process.info(self(), :registered_name)
    app = if name == [], do: __MODULE__, else: name
    {:ok, pid} = Hob.Inspector.Windows.start(state.native, app, state.dev_warnings)
    Process.monitor(pid)
    %{state | inspector: pid}
  end

  defp inspected(state), do: state

  defp log_unknown(kind, request) do
    Logger.error(
      "[hob] Hob.Windows was sent a #{kind} it doesn't know: " <>
        inspect(CrashReport.message(request))
    )
  end

  # ── Messages ──────────────────────────────────────────────────────────────

  defp handle_message({:hob_window_request, {:open_window, name, module, args, options}}, state) do
    request_open(state, spec(name, module, args, options), :request)
  end

  defp handle_message({:hob_window_request, {:focus_window, target}}, state) do
    move_focus(state, target) || state
  end

  defp handle_message({:hob_window_request, {:close_window, target}}, state) do
    entry = find(state, target)
    if entry, do: close_window(state, entry, target, {false, :infinity}, nil), else: state
  end

  defp handle_message({:hob_window_opened, id, pid}, state) do
    with_entry(state, id, pid, &opened(state, &1))
  end

  defp handle_message({:hob_window_failed, id, pid, reason}, state) do
    with_entry(state, id, pid, &open_failed(state, &1, reason))
  end

  defp handle_message({:hob_window_closed, id, pid}, state) do
    with_entry(state, id, pid, &ends_itself(state, &1, :closing))
  end

  defp handle_message({:hob_window_crashed, id, pid, reason}, state) do
    with_entry(state, id, pid, &ends_itself(state, %{&1 | crash: reason}, :crashing))
  end

  # The user closed a window whose process had died.
  defp handle_message({:hob_close_request, id}, state) do
    case state.windows do
      # The next one isn't there yet, and may be stuck in mount/2. A window must always close: it
      # does as soon as that process has ended.
      %{^id => %{status: :opening} = entry} ->
        Process.exit(entry.pid, :kill)
        put(state, %{entry | status: :closing})

      %{^id => entry} ->
        close_window(state, entry, id, {false, :infinity}, nil)

      _gone ->
        state
    end
  end

  defp handle_message({:hob_focus, id}, state) do
    with %{^id => entry} <- state.windows, do: send(entry.pid, {:window, :focus})
    %{state | focused: id}
  end

  defp handle_message({:hob_close_asked, id, pid, ref}, state) do
    with_entry(state, id, pid, &put(state, add_ask(&1, ref, nil, nil)))
  end

  defp handle_message({:hob_close_refused, id, pid, ref}, state) do
    with_entry(state, id, pid, &refused(state, &1, ref))
  end

  # The window hears of it from its own queue, and answers as any time it is asked.
  defp handle_message({:hob_close_clicked, id}, state) do
    case state.windows do
      %{^id => %{status: :open, unanswered: nil} = entry} ->
        ref = make_ref()
        timer = start_timer({:unanswered, id, ref}, answer_time(state))
        put(state, %{entry | unanswered: {ref, timer}})

      _asked_or_closing ->
        state
    end
  end

  defp handle_message({:unanswered, id, ref}, state) do
    case state.windows do
      %{^id => %{unanswered: {^ref, _timer}} = entry} -> ask_user(state, entry)
      _answered -> state
    end
  end

  defp handle_message({:hob_question_answered, id, answer}, state) do
    case {state.windows, answer} do
      {%{^id => %{unanswered: :asked} = entry}, :wait} -> put(state, %{entry | unanswered: nil})
      {%{^id => %{unanswered: :asked} = entry}, :close} -> close_unanswered(state, entry)
      _answered_meanwhile -> state
    end
  end

  # From `start_link/1`, once the first windows are open.
  defp handle_message(:hob_started, state), do: last_closed(%{state | starting: false})

  # From the native side: a click on the Dock while no window is to be seen. One that is minimized the
  # system shows by itself.
  defp handle_message(:hob_reopen, state),
    do: if(state.windows == %{}, do: reopen_first(state), else: state)

  # From the native side, or `quit/1`.
  defp handle_message({:hob_quit, :user}, %{quit: nil} = state), do: ask_next(state, [])
  defp handle_message({:hob_quit, :user}, state), do: state

  # It takes over a quit of the user's that is under way.
  defp handle_message({:hob_quit, :system, within_ms}, state) do
    state = %{state | system_waits_until: now() + within_ms}

    case state.quit do
      nil -> ask_next(state, [])
      {:asking, asked} -> put_in(state.quit, {:asking, start_ask_timer(asked, state)})
      {:closing, _ids} -> state
      {:finishing, finishing} -> put_in(state.quit, {:finishing, hurry(finishing, state)})
    end
  end

  defp handle_message({:hob_quit_answer, id, pid, ref, answer}, state) do
    with_entry(state, id, pid, &quit_answered(state, &1, ref, answer))
  end

  defp handle_message(
         {:quit_timeout, ref},
         %{quit: {:asking, %{ref: ref, id: id} = asked}, system_waits_until: until} = state
       )
       when until != nil do
    entry = Map.fetch!(state.windows, id)
    Logger.warning("[hob] window #{describe(entry)} did not answer before the session ends")
    state |> take_ask(entry, ref) |> ask_next([id | asked.agreed])
  end

  defp handle_message({:quit_timeout, ref}, %{quit: {:asking, %{ref: ref, id: id}}} = state) do
    entry = Map.fetch!(state.windows, id)

    Logger.warning(
      "[hob] window #{describe(entry)} did not answer in time whether the app may quit, so it goes " <>
        "on; if it still hasn't when the user quits again, it is closed without an answer"
    )

    state = take_ask(state, entry, ref)
    call_off(%{state | silent: MapSet.put(state.silent, id)}, id)
  end

  defp handle_message(:quit_waits, %{quit: {:closing, [_ | _] = ids}} = state) do
    names = Enum.map_join(ids, ", ", &describe(Map.fetch!(state.windows, &1)))

    Logger.warning(
      "[hob] the app can't quit yet: terminate/2 has been running for over " <>
        "#{div(@quit_patience_ms, 1_000)} s in #{names}"
    )

    %{state | quit_patience: nil}
  end

  # They end now, which is heard as `:DOWN`.
  defp handle_message({:finish_timeout, ref}, %{quit: {:finishing, %{ref: ref} = tasks}} = state) do
    for {_monitor, queue} <- tasks.queues, do: Finishing.stop(queue)
    state
  end

  defp handle_message({:hob_tasks_ended, window, names}, state) do
    Enum.reduce(names, state, &warn_of_ended(&1, window, &2))
  end

  defp handle_message({:close_timeout, id, pid, ref}, state) do
    with_entry(state, id, pid, &close_timeout(state, &1, ref))
  end

  defp handle_message({:kill, id, pid}, state), do: with_entry(state, id, pid, &kill(state, &1))

  defp handle_message({:EXIT, pid, reason}, state) do
    case Enum.find(state.windows, fn {_id, entry} -> entry.pid == pid end) do
      nil -> state
      {_id, entry} -> ended(state, entry, reason)
    end
  end

  defp handle_message(
         {:DOWN, monitor, :process, _pid, _reason},
         %{quit: {:finishing, %{queues: queues} = tasks}} = state
       )
       when is_map_key(queues, monitor) do
    wait_for_tasks(state, %{tasks | queues: Map.delete(queues, monitor)})
  end

  defp handle_message({:DOWN, monitor, :process, pid, reason}, %{inspector: pid} = state),
    do: handle_message({:DOWN, monitor, :process, pid, reason}, %{state | inspector: nil})

  defp handle_message({:DOWN, _monitor, :process, pid, _reason}, state),
    do: observed_by(List.delete(state.observers, pid), state)

  defp handle_message(_message, state), do: state

  # For some tasks it is right, so it is said once for each name.
  defp warn_of_ended(name, window, state) do
    ended = {window, name}

    if state.dev_warnings and ended not in state.ended_tasks do
      Logger.warning(
        "[hob] window #{inspect(window)} closed while its task #{inspect(name)} was running, so that was " <>
          "ended. If it writes something, give start_async/4 on_close: :finish"
      )

      %{state | ended_tasks: MapSet.put(state.ended_tasks, ended)}
    else
      state
    end
  end

  defp observed_by(observers, state) do
    for {_id, entry} <- state.windows, do: Server.observed_by(entry.pid, observers)
    %{state | observers: observers}
  end

  # ── Opening ───────────────────────────────────────────────────────────────

  defp spec(name, module, args, options) do
    %{name: name, module: module, args: args, options: options}
  end

  defp request_open(state, spec, opener) do
    # Unique across restarts of this process too: a window that outlived the last one must
    # not close a new window with the same ID.
    id = System.unique_integer([:positive, :monotonic])
    open_window(%{state | wanted: [id | state.wanted]}, {id, spec, opener, []})
  end

  # While the app closes its windows, or saves, none opens. It may go on after that (`:stay_running`).
  defp reopen_first(%{quit: {step, _left}} = state) when step in [:closing, :finishing],
    do: %{state | reopen: true}

  defp reopen_first(state), do: open_missing(state)

  # A name whose window is closing waits for it to be gone.
  defp open_missing(state) do
    state.first
    |> Enum.reject(fn spec ->
      entry = named(state, spec.name)
      entry != nil and entry.status != :closing
    end)
    |> Enum.reduce(state, &request_open(&2, &1, :request))
  end

  # Nobody would ask it, and the app stops as soon as the others are gone.
  defp open_window(%{quit: {step, _left}} = state, {id, spec, opener, _closes})
       when step in [:closing, :finishing] do
    if opener == :request and CrashReport.reasons_shown?() do
      Logger.warning(
        "[hob] window #{describe(%{id: id, spec: spec})} did not open: the app is quitting"
      )
    end

    answer(opener, %{id: id, spec: spec}, {:error, :closed})
    %{state | wanted: List.delete(state.wanted, id)}
  end

  # `id` is the window's if there is none of that name yet.
  defp open_window(state, {id, spec, opener, _closes} = request) do
    entry = named(state, spec.name)

    cond do
      is_nil(entry) ->
        put(state, %{
          id: id,
          spec: spec,
          pid: start_window(state, id, spec),
          status: :opening,
          opener: opener,
          asks: %{},
          waiting: [],
          restarts: [],
          kill_timer: nil,
          crash: nil,
          # Whether its close button waits for an answer: `nil`, `{ref, timer}`, or `:asked` once the
          # user has been asked what to do.
          unanswered: nil
        })

      # Dead, with its exit still in the mailbox: it is about to be restarted.
      settled?(entry) and Process.alive?(entry.pid) ->
        state = give_wanted(state, id, entry.id)
        answer(opener, entry, {:ok, entry.id, entry.pid})
        state

      true ->
        put(state, %{entry | waiting: [request | entry.waiting]})
    end
  end

  defp settled?(entry), do: entry.status == :open and entry.asks == %{}

  defp start_window(state, id, spec) do
    {:ok, pid} =
      Server.start_link(
        window_id: id,
        name: spec.name,
        module: spec.module,
        args: spec.args,
        options: spec.options,
        native: state.native,
        coordinator: self(),
        app: state.tasks_of,
        read_menus: state.read_menus,
        dev_warnings: state.dev_warnings,
        follows_system?: state.appearance == :system,
        observers: state.observers
      )

    pid
  end

  defp opened(state, entry) do
    status = if entry.status == :opening, do: :open, else: entry.status
    # One that was closed meanwhile takes no other window's turn.
    state = if status == :open, do: give_wanted(state, entry.id, entry.id), else: state
    answer(entry.opener, entry, {:ok, entry.id, entry.pid})
    run_waiting(%{state | shown: true}, %{entry | status: status, opener: nil})
  end

  # As in mob, a window that crashed and can't be mounted again is given up on.
  defp open_failed(state, entry, reason) do
    # `Hob.Native.open/4` may have been cut short with the window already there, or the window is
    # still the one of the process before.
    call_native(state.native, :close, entry.id)

    if is_nil(entry.opener) do
      log_reason("[hob] window #{describe(entry)} could not be restarted: ", reason)
    end

    answer(entry.opener, entry, {:error, reason})
    gone(state, %{entry | opener: nil}, if(entry.opener, do: 0, else: 1))
  end

  defp answer(nil, _entry, _result), do: :ok

  defp answer({:call, from}, entry, {:error, reason}) do
    returned = CrashReport.returned(reason)
    # The caller isn't told all, and in development whoever looks for the mistake should be.
    if CrashReport.reasons_shown?() and returned != reason, do: log_not_opened(entry, reason)
    GenServer.reply(from, {:error, returned})
  end

  defp answer({:call, from}, _entry, result), do: GenServer.reply(from, result)
  defp answer(:request, _entry, {:ok, _id, _pid}), do: :ok
  # That was someone's decision, not a failure.
  defp answer(:request, _entry, {:error, :closed}), do: :ok
  defp answer(:request, entry, {:error, reason}), do: log_not_opened(entry, reason)

  defp log_not_opened(entry, reason) do
    log_reason("[hob] window #{describe(entry)} did not open: ", reason)
  end

  # Opens that waited for the window to settle: they focus it now, or, once it is gone, the
  # first of them opens a new one.
  defp run_waiting(state, entry) do
    if settled?(entry) do
      open_all(put(state, %{entry | waiting: []}), entry.waiting)
    else
      put(state, entry)
    end
  end

  defp open_all(state, waiting) do
    waiting |> Enum.reverse() |> Enum.reduce(state, &open_window(&2, &1))
  end

  # ── Focus ─────────────────────────────────────────────────────────────────

  # Returns nil if there is no such window.
  defp move_focus(state, target) do
    case find(state, target) do
      nil ->
        nil

      # The name goes to the window that is waiting to be opened.
      %{waiting: [{id, _spec, _opener, _closes} | _older]} when not is_integer(target) ->
        want(state, id)

      %{status: :closing} ->
        nil

      %{status: :open, id: id} ->
        call_native(state.native, :focus, id)
        %{state | wanted: []}

      entry ->
        want(state, entry.id)
    end
  end

  defp want(state, id), do: %{state | wanted: [id | List.delete(state.wanted, id)]}

  # Gives window `id` the focus if `wanted_id`, which stood for it, still has its turn.
  defp give_wanted(state, wanted_id, id) do
    case Enum.split_while(state.wanted, &(&1 != wanted_id)) do
      {_wanted, []} ->
        state

      {newer, _it_and_older} ->
        call_native(state.native, :focus, id)
        %{state | wanted: newer}
    end
  end

  # ── Closing ───────────────────────────────────────────────────────────────

  defp close_window(state, entry, target, how, from) do
    ref = make_ref()

    # By name it is also about the windows of that name asked for before, by ID it isn't.
    waiting =
      if is_integer(target),
        do: entry.waiting,
        else:
          for({id, spec, opener, closes} <- entry.waiting, do: {id, spec, opener, [ref | closes]})

    close_entry(state, %{entry | waiting: waiting}, how, ref, from)
  end

  defp close_entry(state, entry, {true, timeout}, ref, from) do
    unless entry.status == :closing, do: Process.exit(entry.pid, :shutdown)
    ending(state, add_ask(entry, ref, from, nil), :closing, timeout)
  end

  defp close_entry(state, entry, {false, timeout}, ref, from) do
    unless entry.status == :closing, do: Server.ask_to_close(entry.pid, ref)
    timer = start_timer({:close_timeout, entry.id, entry.pid, ref}, timeout)
    put(state, add_ask(entry, ref, from, timer))
  end

  defp add_ask(entry, ref, from, timer), do: put_in(entry.asks[ref], {from, timer})

  # Its own news of ending doesn't change what a close/3 before it allowed.
  defp ends_itself(state, entry, status) do
    if entry.status == :closing,
      do: state,
      else: ending(state, entry, status, state.close_timeout)
  end

  # Its process gets `timeout` from now to end, or less if it was given less before.
  defp ending(state, entry, status, timeout) do
    entry = heard_from(state, entry)

    if sooner?(timeout, entry.kill_timer) do
      cancel_timer(entry.kill_timer)
      timer = start_timer({:kill, entry.id, entry.pid}, timeout)
      put(state, %{entry | status: status, kill_timer: timer})
    else
      put(state, %{entry | status: status})
    end
  end

  defp sooner?(:infinity, _timer), do: false
  defp sooner?(_timeout, nil), do: true
  defp sooner?(timeout, timer), do: timeout < (Process.read_timer(timer) || 0)

  # ── A window that doesn't answer ──────────────────────────────────────────

  defp ask_user(state, entry) do
    name = state.app_name || entry.spec.options.title || "The window"

    texts = %{
      title: "#{name} isn't responding",
      text: "If you close it, what you haven't saved is lost.",
      wait: "Wait",
      close: "Close"
    }

    case call_native(state.native, :ask_unanswered, entry.id, [texts]) do
      :ok -> put(state, %{entry | unanswered: :asked})
      _not_shown -> put(state, %{entry | unanswered: nil})
    end
  end

  # It answered, or it has ended.
  defp heard_from(state, %{unanswered: :asked} = entry) do
    call_native(state.native, :ask_unanswered, entry.id, [nil])
    %{entry | unanswered: nil}
  end

  defp heard_from(_state, %{unanswered: {_ref, timer}} = entry) do
    cancel_timer(timer)
    %{entry | unanswered: nil}
  end

  defp heard_from(_state, entry), do: entry

  # Off the screen at once, as the user said so. The rest follows when the process has ended.
  defp close_unanswered(state, entry) do
    Logger.warning(
      "[hob] window #{describe(entry)} didn't answer its close button, and the user closed it; " <>
        "killing its process, without terminate/2"
    )

    Process.exit(entry.pid, :kill)
    call_native(state.native, :close, entry.id)
    put(state, %{entry | status: :closing, unanswered: nil})
  end

  defp refused(state, entry, ref) do
    entry = heard_from(state, entry)
    {{from, timer}, asks} = Map.pop!(entry.asks, ref)
    cancel_timer(timer)
    if from, do: GenServer.reply(from, {:error, :refused})

    waiting =
      for {id, spec, opener, closes} <- entry.waiting, do: {id, spec, opener, closes -- [ref]}

    run_waiting(state, %{entry | asks: asks, waiting: waiting})
  end

  # ── Quitting ──────────────────────────────────────────────────────────────

  # Asks the first window that hasn't agreed yet. One that is closing has nothing left to say.
  defp ask_next(state, agreed) do
    left = for {id, entry} <- state.windows, entry.status != :closing, id not in agreed, do: id

    cond do
      left == [] ->
        close_all(state)

      Enum.min(left) in state.silent ->
        ask_next(state, [Enum.min(left) | agreed])

      true ->
        entry = Map.fetch!(state.windows, Enum.min(left))
        ref = make_ref()
        Server.ask_to_quit(entry.pid, ref)
        asked = %{id: entry.id, ref: ref, timer: nil, agreed: agreed, left: length(left)}
        asked = start_ask_timer(asked, state)
        # Among its other asks: if its process dies of this one it stays closed.
        put(%{state | quit: {:asking, asked}}, add_ask(entry, ref, nil, nil))
    end
  end

  # For the system half of the time is for the answers, and each window that is left gets the same of
  # it: one that is stuck mustn't take away the others' say.
  defp start_ask_timer(asked, state) do
    cancel_timer(asked.timer)

    timeout =
      if state.system_waits_until,
        do: div(time_left(state), 2 * asked.left),
        else: answer_time(state)

    %{asked | timer: start_timer({:quit_timeout, asked.ref}, timeout)}
  end

  defp answer_time(%{close_timeout: :infinity}), do: @quit_answer_ms
  defp answer_time(state), do: state.close_timeout

  defp time_left(state), do: max(state.system_waits_until - now(), 0)
  defp now, do: System.monotonic_time(:millisecond)

  defp quit_answered(state, entry, ref, answer) do
    state = %{state | silent: MapSet.delete(state.silent, entry.id)}

    case state.quit do
      {:asking, %{ref: ^ref} = asked} ->
        cancel_timer(asked.timer)
        state = take_ask(state, entry, ref)

        if answer == :agreed,
          do: ask_next(state, [entry.id | asked.agreed]),
          else: call_off(state, entry.id)

      # Too late for the quit that asked.
      _other ->
        state
    end
  end

  # The opens that waited for the answer go on.
  defp take_ask(state, entry, ref),
    do: run_waiting(state, %{entry | asks: Map.delete(entry.asks, ref)})

  # It probably shows a question now.
  defp call_off(state, id) do
    if state.system_waits_until, do: state.native.quit_answer(:no)
    tell_quit(state.observers, :open)
    state = %{state | quit: nil, system_waits_until: nil}
    move_focus(state, id) || state
  end

  defp close_all(state) do
    ids = Map.keys(state.windows)
    # A timeout can be `:infinity`, which is more than any number.
    timeout =
      if state.system_waits_until,
        do: min(state.close_timeout, time_left(state)),
        else: state.close_timeout

    # Before that the log says which one is killed.
    patience = if timeout > @quit_patience_ms, do: start_timer(:quit_waits, @quit_patience_ms)

    Enum.reduce(ids, %{state | quit: {:closing, ids}, quit_patience: patience}, fn id, state ->
      # One that didn't answer is stuck, and won't end by itself.
      timeout = if id in state.silent, do: min(timeout, answer_time(state)), else: timeout
      close_entry(state, state.windows[id], {true, timeout}, make_ref(), nil)
    end)
    |> stop_if_closed()
  end

  defp stop_if_closed(%{quit: {:closing, []}} = state) do
    state = none_left(state)
    cancel_timer(state.quit_patience)
    queues = Map.new(Finishing.running(state.tasks_of), &{Process.monitor(&1), &1})
    tasks = %{queues: queues, ref: nil, timer: nil}
    wait_for_tasks(%{state | quit_patience: nil}, hurry(tasks, state))
  end

  defp stop_if_closed(state), do: state

  defp wait_for_tasks(state, %{queues: queues} = tasks) when queues == %{} do
    cancel_timer(tasks.timer)
    stop_app(%{state | quit: {:finishing, tasks}})
  end

  defp wait_for_tasks(state, tasks), do: %{state | quit: {:finishing, tasks}}

  # From now on they have as long as a window has, or what the system leaves.
  defp hurry(tasks, state) do
    timeout =
      if state.system_waits_until,
        do: min(answer_time(state), time_left(state)),
        else: answer_time(state)

    cancel_timer(tasks.timer)
    ref = make_ref()
    %{tasks | ref: ref, timer: start_timer({:finish_timeout, ref}, timeout)}
  end

  defp stop_app(state) do
    # The answer to the system can end the VM at once. If the app stops by itself its end is the answer,
    # and what else the app has to save is saved.
    %{system_waits_until: until, native: native, observers: observers} = state

    answer = fn ->
      tell_quit(observers, :quit)
      if until, do: native.quit_answer(:yes)
    end

    how = how_to_stop(state)
    on_quit(how, answer, state)
    state = %{state | system_waits_until: nil}

    cond do
      # While the app stops no window opens any more.
      how == :stop -> state
      state.reopen -> open_missing(%{state | quit: nil, reopen: false})
      true -> %{state | quit: nil}
    end
  end

  defp tell_quit(observers, outcome),
    do: for(pid <- observers, do: send(pid, {:hob_quit_ended, outcome}))

  # A window that is gone counts as agreed.
  defp quit_without(%{quit: {:asking, %{id: id} = asked}} = state, id) do
    cancel_timer(asked.timer)
    ask_next(state, asked.agreed)
  end

  defp quit_without(%{quit: {:closing, ids}} = state, id),
    do: stop_if_closed(%{state | quit: {:closing, List.delete(ids, id)}})

  defp quit_without(state, _id), do: state

  defp how_to_stop(state) do
    cond do
      Application.get_env(:hob, :stay_running) == true -> :stay_running
      state.on_quit == :stop and tests?() -> :log
      true -> state.on_quit
    end
  end

  defp on_quit(:stop, _answer, state), do: System.stop(state.exit_status)
  defp on_quit(:log, answer, state), do: goes_on(answer, state, "in iex and in tests")

  defp on_quit(:stay_running, answer, state),
    do: goes_on(answer, state, "with config :hob, :stay_running, true")

  # Not in this process, which the function may want to stop.
  defp on_quit(fun, answer, _state) do
    spawn(fn ->
      try do
        fun.()
      after
        answer.()
      end
    end)
  end

  defp goes_on(answer, state, when_so) do
    reopen =
      if state.first != [],
        do: ". #{inspect(state.app || __MODULE__)}.reopen() opens the first windows again",
        else: ""

    Logger.info("[hob] every window is closed, which ends the app, but not #{when_so}" <> reopen)

    answer.()
  end

  defp default_on_quit, do: if(iex?(), do: :log, else: :stop)

  # Asked as it happens: `mix test` starts the app before ExUnit.
  defp when_last_closed(%{on_last_window_closed: :system}),
    do: if(tests?() or match?({:unix, :darwin}, :os.type()), do: :stay, else: :quit)

  defp when_last_closed(state), do: state.on_last_window_closed

  # Tests of a window on the screen may run in a Mix environment of their own. A test run that ends with
  # its first window would look like one that passed.
  defp tests? do
    mix_env() == :test or List.keymember?(Application.started_applications(), :ex_unit, 0)
  end

  defp iex?, do: List.keymember?(Application.started_applications(), :iex, 0)

  # The caller stops waiting. The window has still been asked, so what depends on its answer
  # goes on waiting for it.
  defp close_timeout(state, entry, ref) do
    case entry.asks do
      %{^ref => {from, _timer}} ->
        GenServer.reply(from, {:error, :timeout})
        put(state, add_ask(entry, ref, nil, nil))

      _answered ->
        put(state, entry)
    end
  end

  defp kill(state, entry) do
    Logger.warning("[hob] window #{describe(entry)} did not end in time; killing its process")
    Process.exit(entry.pid, :kill)
    put(state, entry)
  end

  # For a window whose process has ended, or never opened a native window.
  defp gone(state, entry, exit_status \\ 0) do
    cancel_timer(entry.kill_timer)
    answer(entry.opener, entry, {:error, :closed})

    for {_ref, {from, timer}} <- entry.asks do
      cancel_timer(timer)
      if from, do: GenServer.reply(from, :ok)
    end

    {given_up, waiting} = Enum.split_with(entry.waiting, fn {_, _, _, closes} -> closes != [] end)

    for {id, spec, opener, _} <- given_up,
        do: answer(opener, %{id: id, spec: spec}, {:error, :closed})

    ids = [entry.id | Enum.map(given_up, &elem(&1, 0))]

    %{
      state
      | windows: Map.delete(state.windows, entry.id),
        wanted: state.wanted -- ids,
        silent: MapSet.delete(state.silent, entry.id),
        exit_status: exit_status
    }
    |> open_all(waiting)
    |> quit_without(entry.id)
    |> last_closed()
  end

  # Once for each time there is no window left, for whatever reason. What a quit closes is its own.
  defp last_closed(%{windows: windows, shown: true, starting: false, quit: nil} = state)
       when windows == %{} do
    case when_last_closed(state) do
      :quit ->
        stop_if_closed(%{state | quit: {:closing, []}})

      :stay ->
        none_left(state)

      # Not in this process, which the function may ask for something.
      fun ->
        spawn(fun)
        none_left(state)
    end
  end

  defp last_closed(state), do: state

  defp none_left(%{shown: false} = state), do: state

  defp none_left(state) do
    for pid <- state.observers, do: send(pid, :hob_last_window_closed)
    %{state | shown: false}
  end

  # ── Ending and restarting ─────────────────────────────────────────────────

  defp ended(state, entry, reason) do
    entry = heard_from(state, entry)

    cond do
      entry.status == :closing or CrashReport.stopped?(reason) ->
        call_native(state.native, :close, entry.id)
        gone(state, entry)

      entry.asks != %{} ->
        call_native(state.native, :close, entry.id)

        log_reason(
          "[hob] window #{describe(entry)} crashed while it was asked to close, and stays " <>
            "closed. Reason: ",
          entry.crash || reason
        )

        gone(state, entry)

      # It never opened.
      entry.opener ->
        open_failed(state, entry, CrashReport.reason(reason))

      true ->
        restart(state, entry, reason)
    end
  end

  # A window that is unknown was closed already, as by a process that stopped on purpose. Raising
  # here would end every other window too.
  defp call_native(native, function, id, more \\ []) do
    called = "#{function}/#{length(more) + 1}"

    case apply(native, function, [id | more]) do
      {:error, reason} when reason != :unknown_window ->
        native_failed(called, id, fn -> CrashReport.format(reason) end)

      {:error, :unknown_window} ->
        :unknown_window

      _done ->
        :ok
    end
  catch
    kind, reason ->
      stacktrace = __STACKTRACE__

      native_failed("#{function}/#{length(more) + 1}", id, fn ->
        CrashReport.format_caught(kind, reason, stacktrace)
      end)
  end

  defp native_failed(called, id, failure) do
    {failure, metadata} = CrashReport.report(failure)

    Logger.error(
      "[hob] Hob.Native.#{called} failed for window #{id}: " <> failure,
      metadata
    )

    :failed
  end

  defp restart(state, entry, reason) do
    cancel_timer(entry.kill_timer)
    reason = entry.crash || reason
    now = System.monotonic_time(:millisecond)

    {allowed?, restarts} =
      record_restart(entry.restarts, state.max_restarts, state.restart_window_ms, now)

    if allowed? do
      log_reason(
        "[hob] window #{describe(entry)} crashed and is being restarted; its assigns are lost. " <>
          "Reason: ",
        reason
      )

      kept = call_native(state.native, :keep, entry.id)
      # One that can't be kept is opened anew.
      if kept == :failed, do: call_native(state.native, :close, entry.id)
      pid = start_window(state, entry.id, entry.spec)
      state = keep_focus(state, entry.id, pid, kept)

      put(state, %{
        entry
        | pid: pid,
          status: :opening,
          restarts: restarts,
          kill_timer: nil,
          crash: nil
      })
    else
      log_reason(
        "[hob] window #{describe(entry)} crashed after #{state.max_restarts} restarts in " <>
          "#{state.restart_window_ms} ms and is being given up on. Reason: ",
        reason
      )

      call_native(state.native, :close, entry.id)
      gone(state, entry, 1)
    end
  end

  # A window that was kept has the focus all along, and its new process doesn't know. A new window
  # has to be given it.
  defp keep_focus(%{focused: id} = state, id, pid, :ok) do
    send(pid, {:window, :focus})
    state
  end

  defp keep_focus(%{focused: id} = state, id, _pid, _not_kept),
    do: %{state | focused: nil, wanted: List.delete(state.wanted, id) ++ [id]}

  defp keep_focus(state, _id, _pid, _kept), do: state

  defp await_windows(monitors, _native) when monitors == %{}, do: :ok

  defp await_windows(monitors, native) do
    receive do
      {:DOWN, monitor, :process, _pid, _reason} when is_map_key(monitors, monitor) ->
        {entry, monitors} = Map.pop!(monitors, monitor)
        call_native(native, :close, entry.id)
        await_windows(monitors, native)

      :stop_windows_timeout ->
        for {_monitor, entry} <- monitors, do: Process.exit(entry.pid, :kill)
        await_windows(monitors, native)
    end
  end

  # ── Bookkeeping ───────────────────────────────────────────────────────────

  defp put(state, entry), do: %{state | windows: Map.put(state.windows, entry.id, entry)}

  # Messages about a process the window no longer has are out of date.
  defp with_entry(state, id, pid, fun) do
    case state.windows do
      %{^id => %{pid: ^pid} = entry} -> fun.(entry)
      _other -> state
    end
  end

  defp find(state, id) when is_integer(id), do: state.windows[id]
  defp find(state, name), do: named(state, name)

  defp named(state, name) do
    Enum.find_value(state.windows, fn {_id, entry} -> entry.spec.name === name && entry end)
  end

  defp describe(entry),
    do:
      "#{inspect(CrashReport.name(entry.spec.name))} (#{entry.id}, #{inspect(entry.spec.module)})"

  defp start_timer(_message, :infinity), do: nil
  defp start_timer(message, timeout), do: Process.send_after(self(), message, timeout)

  defp cancel_timer(nil), do: :ok
  defp cancel_timer(timer), do: Process.cancel_timer(timer)

  defp dev_warnings?,
    do: boolean!(Application.get_env(:hob, :dev_warnings, mix_env() not in [nil, :prod]))

  # Mix runs in development and tests. A release doesn't have it, and a script may have it and not
  # run it.
  defp mix_env do
    if List.keymember?(Application.started_applications(), :mix, 0), do: Mix.env()
  end
end
