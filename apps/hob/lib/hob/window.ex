defmodule Hob.Window do
  @moduledoc """
  What an app author writes: one window, run in a process of its own.

  `Hob.Windows` opens it, and `Hob.Native.GPUI` shows it; its docs say what is still missing there
  that a `Hob.View` in `Hob.Runtime` has.
  `Hob.Test.open_window!/3` opens it in a test, without a screen.

      defmodule MyApp.Todo do
        use Hob.Window, title: "To-do", size: {420, 560}

        def mount(_args, socket), do: {:ok, assign(socket, done: false)}

        def render(assigns) do
          ~HOB|<Hob.UI.button id="done" label="Done" disabled={@done} on_click={:done} />|
        end

        def handle_info({:click, :done, _info}, socket), do: {:noreply, assign(socket, done: true)}
      end

  The options after `use Hob.Window` are those of `Hob.Window.Options`. They hold unless the window
  is opened with others. It also imports `~HOB` and what `Hob.Socket` has for a socket: `assign`,
  `update`, `assign_new`, `start_async`, `cancel_async`, `focus`, `open_window`, `focus_window` and
  `close_window`. Two libraries have functions of the same names, and the compiler refuses a call that
  could mean either. Leave theirs out:

      import Ecto.Query, except: [update: 3]
      import Phoenix.Component, except: [assign: 2, assign: 3, assign_new: 3, update: 3]

  `from(..., update: ...)` and `Ecto.Query.update/3` with its module's name still work.

  Only `render/1` is required. Four things differ from LiveView:

    * `mount/2` takes the map the window is opened with, and the socket. A window has no session, and
      `mount/3` is a compile error.
    * Native input arrives in `handle_info/2`, as `{:click, tag, info}`,
      `{:change, tag, value}` and so on, beside ordinary messages. There is no
      `handle_event/3`, and defining one is a compile error. `info` is always a map, with the keys held in `:modifiers`:
      `%{modifiers: []}` for a plain click, `%{modifiers: [:shift]}` with Shift held. The
      others are `:primary` (Command on a Mac, Ctrl elsewhere), `:alt`, and `:ctrl` on a Mac.
    * A callback that raises doesn't stop the window. It keeps the state it had before the
      callback, and the error is logged. The same goes for a state `render/1`, `menus/1` or
      `shortcuts/1` raises on.
    * `use Hob.Window` adds no default `handle_info/2`. A UI event no clause matches is
      ignored, with a warning in development. A catch-all clause would hide a mistyped tag.
  """

  @type socket :: Hob.Socket.t()
  @type tree :: term()
  @type menus :: term()

  @doc """
  Prepares the window, in its own process, before it is shown. Without it the window's
  arguments become its assigns. Runs again if the window's process has to be restarted; the window
  shows its last picture until then.
  """
  @callback mount(args :: map(), socket()) :: {:ok, socket()} | {:error, term()}

  @doc """
  The window's contents, in `~HOB`. `on_click={tag}` on an element that can be clicked, such as a
  `<div>` or a `<button>`, `on_change={tag}` on a control and so on say what `c:handle_info/2` hears,
  with any term as the tag: `on_submit={tag}` is `{:submit, tag, value}`. `t:Hob.Native.element_event/0`
  has them all. A tree that waits for one that never comes fails to render, and so does one with a
  control that would look alive and do nothing, as a dropdown menu with items and no `on_select`. The
  log says which it was (`Hob.Element.RefusedError`).
  """
  @callback render(assigns :: map()) :: tree()

  @doc """
  The window's menus, as `Hob.Menu` describes them. In development each problem with them is
  logged once.
  """
  @callback menus(assigns :: map()) :: menus()

  @doc """
  The window's shortcuts: `{key, tag}` or `{key, tag, options}` for each. Pressing one sends
  `{:click, tag, info}`, as a button with that tag does.

      def shortcuts(assigns) do
        [
          {"primary-r", :refresh},
          {"delete", :trash},
          {"space", :mark, priority: :window},
          {[macos: "primary-[", other: "alt-left"], :back}
        ] ++ if(assigns.asking, do: [{"y", {:answer, true}}, {"n", {:answer, false}}], else: [])
      end

  The shortcut of a menu item needs no entry here, and wins over one with the same key. Keys are
  written as in `Hob.Menu.item/3`, and a key that types or edits stays with the text field that has the
  focus: `{"x", :cut}` only works while none has. F1 and the other function keys always work.

  A key goes first to the control with the focus, so a list keeps its arrows and a button its Space, then to
  the app's menu items and shortcuts, and only then does it scroll what is around the focus.

  `:priority` and `:repeat` are those of `Hob.Command`. A key that is held down and repeats
  sends more clicks, with `repeat: true` in `info`. In development each problem is logged once.
  """
  @callback shortcuts(assigns :: map()) :: [
              {key :: String.t() | keyword(), tag :: term()}
              | {key :: String.t() | keyword(), tag :: term(), options :: keyword()}
            ]

  @doc """
  Handles native input or any other message.

  These say something about the window itself, and need no clause:

    * `{:window, :focus}` - it got the focus.
    * `{:window, :ui_scale, scale}` - windows are drawn at another UI scale
      (`Hob.Windows.set_ui_scale/2`).
    * `{:window, :appearance, :light}` or `:dark` - how the app is drawn (`Hob.Windows`, "Light and dark").
    * `{:window, :state, state}` - a map with `:minimized`, `:maximized`, `:fullscreen` and `:scale`.
    * `{:window, :place, placement}` - where it is, as a `Hob.WindowPlacement`. An app that only
      wants its window back where it was opens it with `:remember` (`Hob.Window.Options`).

  The last three come once the window is on the screen, and then with each change.
  """
  @callback handle_info(message :: term(), socket()) :: {:noreply, socket()}

  @doc "Handles the end of a `Hob.Socket.start_async/4` task."
  @callback handle_async(name :: term(), {:ok, term()} | {:exit, term()}, socket()) ::
              {:noreply, socket()}

  @doc """
  Answers a request to close the window, from its close button (the native event
  `{:window, :close_request}`), `Hob.Windows.close/3` or another window. Without it the
  window closes. When the app is to quit every window is asked too. Then one that answers `:close` stays
  until all have agreed, and may be asked again. If it raises, the window stays open. If the window's process dies of it, the
  window stays closed.
  """
  @callback handle_close(socket()) :: {:close, socket()} | {:stay, socket()}

  @doc """
  Cleans up as the window's process ends. The native window is closed first, unless the process
  crashed: then it stays for the next one, which starts once this is done. Doesn't run if
  the window was never shown, or if its process was killed.

  It has the `:close_timeout` of `Hob.Windows.start_link/1`, 5 seconds by default, and is killed after
  that; when the system ends the session it may have less. Work that takes longer belongs in another
  process, which the app's supervisor waits for.
  """
  @callback terminate(reason :: term(), socket()) :: term()

  @optional_callbacks mount: 2,
                      menus: 1,
                      shortcuts: 1,
                      handle_info: 2,
                      handle_async: 3,
                      handle_close: 1,
                      terminate: 2

  # Callbacks of LiveView, GenServer and Hob.View. A window that defines one would wait for ever.
  @never_called [
    {{:mount, 3},
     """
     There is no session. What the window needs comes in the map it is opened with:

         def mount(args, socket)
     """},
    {{:handle_event, 3},
     """
     A window hears of clicks, edits and all else in handle_info/2, by the tag in the template:

         def handle_info({:click, :save, _info}, socket)
         def handle_info({:change, :name, value}, socket)
     """},
    {{:handle_window_event, 3},
     """
     The close button asks handle_close/1, and the focus comes to handle_info/2:

         def handle_close(socket)
         def handle_info({:window, :focus}, socket)
     """},
    {{:handle_params, 3},
     "A window has no URL. What it is opened with comes to mount/2 as its first argument.\n"},
    {{:handle_call, 3},
     """
     Send the window a message with send/2. It comes to handle_info/2, with the pid to answer if
     you put it in:

         def handle_info({:tasks, from}, socket)
     """},
    {{:handle_cast, 2},
     """
     Send the window a message with send/2. It comes to handle_info/2:

         def handle_info(:refresh, socket)
     """},
    {{:handle_continue, 2},
     """
     Send the window a message from mount/2, with send(self(), :load). It comes to handle_info/2
     once the window is shown:

         def handle_info(:load, socket)
     """}
  ]

  @doc false
  defmacro __using__(opts) do
    quote do
      @behaviour Hob.Window
      @before_compile Hob.Window

      import Hob.Socket,
        only: [
          announce: 2,
          announce: 3,
          assign: 2,
          assign: 3,
          assign_new: 3,
          cancel_async: 2,
          cancel_async: 3,
          close_window: 1,
          close_window: 2,
          focus: 2,
          focus_window: 2,
          open_file: 2,
          open_file: 3,
          open_files: 2,
          open_files: 3,
          open_folders: 2,
          open_folders: 3,
          open_url: 2,
          open_url: 3,
          open_window: 3,
          open_window: 4,
          open_window: 5,
          save_file: 2,
          save_file: 3,
          show_file: 2,
          show_file: 3,
          start_async: 3,
          start_async: 4,
          update: 3
        ]

      import Hob.Template, only: [sigil_HOB: 2]

      @hob_window_options unquote(opts)
      _valid = Hob.Window.Options.new!(@hob_window_options)

      @doc false
      def __hob_window_options__, do: @hob_window_options
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    # A private function is the author's own, whatever its name, and so is what another behaviour of
    # the module asks for.
    for {{name, arity} = callback, instead} <- @never_called,
        Module.defines?(env.module, callback, :def),
        not declared_elsewhere?(env.module, callback) do
      {:v1, :def, meta, _clauses} = Module.get_definition(env.module, callback)

      raise CompileError,
        file: env.file,
        line: meta[:line],
        description: "a Hob.Window has no #{name}/#{arity}, so nothing would call it. " <> instead
    end

    nil
  end

  # Not by GenServer: the window's process is one, but not with this module.
  defp declared_elsewhere?(module, callback) do
    behaviours = Module.get_attribute(module, :behaviour, []) -- [Hob.Window, GenServer]

    Enum.any?(behaviours, fn behaviour ->
      match?({:module, _}, Code.ensure_compiled(behaviour)) and
        function_exported?(behaviour, :behaviour_info, 1) and
        callback in behaviour.behaviour_info(:callbacks)
    end)
  end
end
