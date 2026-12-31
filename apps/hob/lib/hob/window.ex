defmodule Hob.Window do
  @moduledoc """
  What an app author writes: one window, run in a process of its own.

  `Hob.Windows` opens it, and `Hob.Native.GPUI` shows it; its docs say what is still missing there
  that a `Hob.View` in `Hob.Runtime` has. The menus of `c:menus/1` are the largest piece.

  Only `render/1` is required. Three things differ from LiveView:

    * Native input arrives in `handle_info/2`, as `{:click, tag, info}`,
      `{:change, tag, value}` and so on, beside ordinary messages. There is no
      `handle_event/3`. `info` is always a map, with the keys held in `:modifiers`:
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
  @callback mount(args :: map(), session :: map(), socket()) :: {:ok, socket()} | {:error, term()}

  @doc """
  The window's contents, in `~HOB`. `on_click={tag}` on an element that can be clicked, such as a
  `<div>` or a `<button>`, and `on_change={tag}` on a control say what `c:handle_info/2` hears, with
  any term as the tag. No other event reaches a window yet. A tree that waits for one that never
  comes fails to render, and so does one with a control that would look alive and do nothing, as a
  dropdown menu with items to choose. The log says which it was (`Hob.Element.RefusedError`).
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
  written as in `Hob.Menu.item/3`, and a key that types stays with the text field that has the
  focus. `:priority` and `:repeat` are those of `Hob.Command`. A key that is held down and repeats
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
    * `{:window, :appearance, :light}` or `:dark` - what the system is set to.
    * `{:window, :state, state}` - a map with `:minimized`, `:maximized`, `:fullscreen` and `:scale`.
    * `{:window, :place, placement}` - where it is, as a `Hob.WindowPlacement`. An app that only
      wants its window back where it was opens it with `:remember` (`Hob.Window.Options`).

  The last three come once the window is on the screen, and then with each change.
  """
  @callback handle_info(message :: term(), socket()) :: {:noreply, socket()}

  @doc "Handles the end of a `Hob.Socket.start_async/3` task."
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
  the window was never shown, or if its process was killed, as it is when it takes longer
  than the `:close_timeout` of `Hob.Windows.start_link/1`.
  """
  @callback terminate(reason :: term(), socket()) :: term()

  @optional_callbacks mount: 3,
                      menus: 1,
                      shortcuts: 1,
                      handle_info: 2,
                      handle_async: 3,
                      handle_close: 1,
                      terminate: 2

  @doc false
  defmacro __using__(_opts) do
    quote do
      @behaviour Hob.Window

      import Hob.Template, only: [sigil_HOB: 2]
    end
  end
end
