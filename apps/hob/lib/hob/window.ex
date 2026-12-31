defmodule Hob.Window do
  @moduledoc """
  What an app author writes: one window, run in a process of its own.

  `Hob.Windows` opens it, and `Hob.Native.GPUI` shows it; its docs say what is still missing there
  that a `Hob.View` in `Hob.Runtime` has. The menus of `c:menus/1` are the largest piece.
  `Hob.Test.open_window!/3` opens it in a test, without a screen.

  Only `render/1` is required. Three things differ from LiveView:

    * Native input arrives in `handle_info/2`, as `{:click, tag, info}`,
      `{:change, tag, value}` and so on, beside ordinary messages. There is no
      `handle_event/3`. `info` is always a map, with the keys held in `:modifiers`:
      `%{modifiers: []}` for a plain click, `%{modifiers: [:shift]}` with Shift held. The
      others are `:primary` (Command on a Mac, Ctrl elsewhere), `:alt`, and `:ctrl` on a Mac.
    * A callback that raises doesn't stop the window. It keeps the state it had before the
      callback, and the error is logged. The same goes for a state `render/1` or `menus/1`
      raises on.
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
  Handles native input or any other message.

  `{:window, :focus}` says that this window got the focus. It needs no clause.
  """
  @callback handle_info(message :: term(), socket()) :: {:noreply, socket()}

  @doc "Handles the end of a `Hob.Socket.start_async/3` task."
  @callback handle_async(name :: term(), {:ok, term()} | {:exit, term()}, socket()) ::
              {:noreply, socket()}

  @doc """
  Answers a request to close the window, from its close button (the native event
  `{:window, :close_request}`), `Hob.Windows.close/3` or another window. Without it the
  window closes. If it raises, the window stays open. If the window's process dies of it, the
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
