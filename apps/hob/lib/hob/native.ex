defmodule Hob.Native do
  @moduledoc """
  The one seam between the window core (`Hob.Window`, `Hob.Windows`) and the native side.

  `Hob.Native.GPUI`, in the package `hob_native`, is the one that shows windows. hob's tests have a
  stand-in. `Hob.Runtime` and `Hob.Display.Native` use functions of their own in the same native
  library, and don't go through this behaviour.

  ## Trees and events

  A frame's shortcuts are in force as soon as its tree is taken. They leave a text field that has the
  focus every key that types or edits.

  A tree is what `Hob.Element.to_payload/1` makes. What waits for a click or an edit has its tag in
  it (`Hob.Event.Tag`): any term, which comes back as it was.

  Each window has a queue of its own, and a count of the events drained from it. A frame given
  to `c:update/2` counts as drawn after every event drained up to that call: the native side
  reads the count as the call comes in, not when it draws. The window's process keeps its part
  by handling all it drained before it sends a frame.

  A native control that holds back an edit until the app has seen it, such as a text field,
  shows the frame's value once the frame counts the edit's event. After an edit a frame always
  comes, even an unchanged one: that is how an app refuses the edit. Only controls that report
  with `{:change, tag, value}` may hold anything back. No other event is sure to be answered.

  A queue has no limit. A click or an edit that was left out would be lost without a word, so a
  window that is slow gets every one of them, late. Only a move may take the place of an older one
  that is still waiting, as of a pointer or something dragged; none of the events below is one.

  ## Events in the queue

  These, exactly.

  ### From an element

    * `{:click, tag, %{modifiers: modifiers}}` - a click on an element, a menu item chosen, or a
      shortcut pressed. `tag` is the term the frame gave it, a list of the keys held is always
      there, and `[]` is a plain click. The keys are `:primary` (Command on a Mac, Ctrl
      elsewhere), `:ctrl` (on a Mac only), `:alt` and `:shift`. Those of a shortcut aren't held
      beside it, so a shortcut always has `[]`. `repeat: true` is there too if a shortcut's key
      is held down and this isn't the first time.
    * `{:change, tag, value}` - the user edited a control. `value` is the new value. A dialog's
      open state is a value like any other: closing one is `{:change, tag, false}`, and it waits
      for the answer.

  ### From a dialog for files

    * `{:open_files, tag, answer}`, `{:open_folders, tag, answer}` and `{:save_file, tag, answer}` - the
      answer to `c:ask_for_paths/4`: `{:ok, paths}`, `:cancelled` or `{:error, reason}`. Paths are
      binaries and needn't be UTF-8. Every dialog gets one, unless the window closes first or another
      process has it by then.

  ### About the window

    * `{:window, :close_request}` - the user asked to close the window: its close button, the menu
      item Close or its shortcut, or the system's own way. The window stays until `c:close/1`.
    * `{:window, :appearance, appearance}` - the system is `:light` or `:dark`.
    * `{:window, :state, state}` - whether it is minimized, maximized or fullscreen, and the scale.
    * `{:window, :place, placement}` - where it is and how large (`Hob.WindowPlacement`): the
      corner of its frame, the size of its contents, its display and whether it is maximized.
      While it is, or is minimized or fullscreen, the place is the one it returns to.

    * `{:window, :focus_missed, id}` - the answer to a `c:focus_element/2` for an element that isn't
      in the window, or can't take the focus. The window's process logs it; the app isn't told.

  Appearance, state and place are told to a window's process once its first frame is on the screen, to the next
  process too, and then with each change. An older one that still waits gives way to a newer one.

  ## Menu items with an `os_action`

  The native side does what a menu item's `os_action` says (`t:Hob.Menu.os_action/0`). An editing
  action goes to the text field that has the focus, and `{:click, tag, info}` is queued only if no
  field took it. Items without one, such as About and Settings, are only clicks.

  Two of them are questions to the app, and no click:

    * **Close** (`:close_window`) is the same as the close button. The window that has the focus
      gets `{:window, :close_request}`, and decides.
    * **Quit** (`:quit`) is told to `Hob.Windows`, as `{:hob_quit, :user}` ("Quitting" below).

  ## Quitting

  The native side asks no window and closes none. It tells the process given to `c:follow_focus/1`,
  which asks the windows and stops the app if they agree:

    * `{:hob_quit, :user}` - the user chose Quit in a menu, or pressed its key.
    * `{:hob_quit, :system, within_ms}` - the session ends: the user logs out, or the system shuts
      down. `within_ms` is how long the native side can hold the system back. It differs: Windows wants
      an answer on the window's thread within about 5 seconds, so there it is 3,000.

  To the second one `c:quit_answer/1` is the reply. `:no` comes as soon as one window stays. `:yes` comes
  when every window is closed and its process has ended, and what `:on_quit` does is done. The native
  side may end the VM at once then, as macOS does. With `on_quit: :stop`, the default of a release,
  no `:yes` comes: the VM ends by itself, after everything else in the app has stopped. That is the
  yes. With no answer in time the native side stops holding the system back.

  If no such process is alive, the native side keeps the message for the next one, and says yes to the
  system when the time is over.

  ## The notice

  When a queue goes from empty to not empty, `notify` is sent `{:hob_events, window_id}`, once.
  `c:drain/1` takes everything and arms the next notice. Queueing an event and seeing that the
  queue was empty is one step under the queue's lock, and so is draining and arming. The
  message itself may go out after the lock is released, so it can come late, even after the
  window has closed. A notice that finds nothing to drain does no harm. A missing one leaves the
  window deaf.

  ## When the process dies

  The window outlives it. `Hob.Windows` calls `c:keep/1`, and the window stays where it is, with its
  size, the focus and its last picture. The next process that calls `c:open/4` with its ID gets
  that window, and shows its first frame in it. Until that frame is on the screen, what the user does
  was meant for a picture the new process doesn't know: it is dropped and counted. After that
  events are queued as ever, and nothing older gets in.

  What is native in the window stays, as the focus and the caret in a text field that is in the new
  tree too. What a field shows doesn't: the first frame counts every edit there was, so the field
  shows that frame's value. What was typed and not handled is lost. A new process can't tell whose
  text it was.

  The close button always works. Until the next process has called `c:open/4`, it is told to the
  one that called `c:keep/1`, as `{:hob_close_request, window_id}`.

  ## A window the system closes

  A window the system took away, without asking, is unknown from then on. One more notice makes its
  process look: `c:drain/1` answers `{:error, :unknown_window}`.

  ## The focus

  It isn't an event in a window's queue: a busy window would tell of it too late, and one that
  dies never. The process given to `c:follow_focus/1` is sent `{:hob_focus, window_id}` each time
  another window gets the focus, whatever the cause: the user, `c:focus/1`, or the system, as when
  the window that had it closed. A window that was closed and opened again counts as another, with
  the same ID. One that a new process took over doesn't: it had the focus all along.

  When none of the app's windows has it any more, because the user went to another app or the last
  one closed, `{:hob_focus, nil}` is sent. That one comes a moment late: between two windows there is
  a time when none has it, which isn't told. The messages come in the order it happened.

  `c:open/4` doesn't ask for the focus. On Linux the window manager may give it to a new window all
  the same, and then that is told like any other.

  ## Who calls what, on which thread

    * **The window's own process**, which is its `notify`, calls `c:open/4`, `c:update/2` and
      `c:drain/1`, one at a time, and may call `c:close/1`. None of these may raise for a tree it
      can't show: that would cost the window its state.
    * **`Hob.Windows`** calls `c:follow_focus/1` once, `c:focus/1`, `c:keep/1` for a window whose
      process has died, and `c:close/1` for one that is given up on or failed to open. Those can
      come in beside a call from the window's process, also from one that is dead.
    * All of these run on threads of the BEAM. Only `c:open/4` may wait for the UI thread. The
      others take a lock at most, and hand the UI thread a command: `Hob.Windows` waiting would
      hold up every window. As NIFs, `c:open/4` belongs on a dirty IO scheduler, and
      `c:update/2`, which decodes a whole tree, on a dirty CPU one. `c:drain/1` also copies what
      waited, and each edit is the field's whole text. That is far below a millisecond, but for a
      window that is slow over a very long text: 300 edits of 216 KB took 31 ms of a scheduler.
    * **The UI thread** carries out commands in the order they were given, over all windows. It
      queues the events and sends the messages. It never waits for the BEAM. A window has at most
      one frame waiting for it, the newest, so one that updates in a tight loop doesn't bury it.
    * In Rust, the UI thread sends with `OwnedEnv::send_and_clear`, which panics on a thread of
      the BEAM. A NIF that queues an event sends with its own `Env::send`.

  ## When a process is killed inside a call

  A window's process can be killed at any time, and a NIF it is in runs on. `Hob.Windows` then
  calls `c:keep/1` or `c:close/1`, and may open the same ID again with a new process. So that the
  old call leaves no window behind and does nothing to the next process's:

    * `c:open/4` notes the ID and makes sure that `notify` is alive in one step under the lock,
      before it hands the UI thread anything. If it isn't alive nothing is noted, and there is no
      window.
    * `c:close/1` also ends an `c:open/4` that is still under way for the ID.
    * `c:update/2` and `c:drain/1` are only for the process that is the window's `notify` now. For
      any other the window is unknown. An update that was still decoding its tree when the window
      closed or was kept is refused.
  """

  alias Hob.Native.Backend

  @type window_id :: pos_integer()

  @typedoc """
  What a window shows, and the keys it hears. `menus` are the plain maps `Hob.Menu.normalize/2`
  makes; its docs say what is in them. `shortcuts` are the window's own, and no two have the same
  key, nor one that a menu item has.
  """
  @type frame :: %{tree: term(), menus: [map()], shortcuts: [Hob.Window.Shortcuts.shortcut()]}

  @typedoc """
  How a window is opened; `Hob.Window.Options` says what each means. All of them are always there,
  and checked. A `place` counts instead of `size`, and says where to open and whether maximized; it
  is on one of the `c:displays/0`. `nil` for `size` leaves it to the native side, and for `min_size` means none. Sizes
  are in points before the UI scale.
  """
  @type options :: %{
          title: String.t(),
          size: {pos_integer(), pos_integer()} | nil,
          min_size: {pos_integer(), pos_integer()} | nil,
          resizable: boolean(),
          chrome: :system | :content,
          place: Hob.WindowPlacement.t() | nil
        }

  @type modifier :: :primary | :ctrl | :alt | :shift

  @type event :: element_event() | paths_event() | window_event()

  @type paths_kind :: :open_files | :open_folders | :save_file
  @type paths_event ::
          {paths_kind(), tag :: term(),
           {:ok, [binary()]} | :cancelled | {:error, reason :: String.t()}}

  @typedoc """
  `multiple` and `button`, the text of the button, are for opening; `directory`, where the dialog
  starts, and `name`, which it suggests, for saving. `nil` leaves it to the native side.
  """
  @type paths_options :: %{
          multiple: boolean(),
          button: String.t() | nil,
          directory: binary() | nil,
          name: String.t() | nil
        }

  @type element_event ::
          {:click, tag :: term(), %{:modifiers => [modifier()], optional(:repeat) => true}}
          | {:change, tag :: term(), value :: term()}

  @type window_event ::
          {:window, :close_request}
          | {:window, :appearance, :light | :dark}
          | {:window, :state, window_state()}
          | {:window, :place, Hob.WindowPlacement.t()}
          | {:window, :focus_missed, id :: String.t()}

  @typedoc "`minimized` is `nil` where the system doesn't tell, and `scale` that of the display."
  @type window_state :: %{
          minimized: boolean() | nil,
          maximized: boolean(),
          fullscreen: boolean(),
          scale: float()
        }

  @typedoc "`:unknown_window` means that no window with this ID is open for the caller."
  @type error :: {:error, :unknown_window | term()}

  @doc """
  Whether the native library was loaded.

  It comes with the `hob_native` package. Without it `Hob.Native.GPUI`, `Hob.Runtime`, `Hob.Image`
  and `Hob.Text.Buffer` return `{:error, :native_backend_unavailable}`.
  """
  @spec available?() :: boolean()
  def available?, do: Backend.available?()

  @doc """
  Opens a window showing `frame`, without asking for the focus, and returns once it is there.
  `notify` is the calling process and gets the notices.

  If `c:keep/1` kept a window for this ID, that one becomes the caller's, and `options` change
  nothing about it.

  An ID can be opened again once it was closed, with a new, empty queue. One that
  is open and not kept gives `{:error, :already_open}`, also if its process is dead. After any other
  error there is no window, but for a kept one, which stays until `c:close/1`. The app gets the
  error, and a window that was being restarted is given up.
  """
  @callback open(window_id(), options(), frame(), notify :: pid()) :: :ok | error()

  @doc """
  The displays there are now, the primary one first, by IDs that stay the same after a restart.

  It is called by the process of a window that is about to open, and like `c:open/4` it may start
  what draws and wait for it.
  """
  @callback displays() :: {:ok, [Hob.WindowPlacement.display()]} | error()

  @doc """
  Keeps the window of a process that has died, for the next one to take over with `c:open/4`.

  From now on the calling process is told if the user asks to close it. Nothing else the user does
  is heard, and what was still queued is dropped and counted.

  `{:error, :process_is_alive}` if the window's process hasn't died. A window that is kept already
  can be kept again, and so can one whose next process has died too. After an error the window is
  closed, and opened anew.
  """
  @callback keep(window_id()) :: :ok | error()

  @doc """
  Replaces what the window shows.

  It returns once the frame is decoded and handed over, not once it is drawn. One that wasn't
  drawn yet may be skipped for a newer one.

  After an error the window goes on showing the frame before. It is tried again for about three
  seconds, so an error may be something that passes. After `:unknown_window` the window's process
  ends, and a new window is opened, without the state.
  """
  @callback update(window_id(), frame()) :: :ok | error()

  @doc """
  Takes the window's queued events, oldest first.

  Any error ends the window's process, which loses the user's unsaved work: the notice is used up,
  so the window would never hear another event. A lock that is held is to be waited for.
  """
  @callback drain(window_id()) :: {:ok, [event()]} | error()

  @doc """
  Brings the window to the front and asks the system to give it the focus.

  The system may refuse, and nothing tells of that. `:ok` only says that it was asked. An error is
  logged, except `:unknown_window`: the window may have closed meanwhile.
  """
  @callback focus(window_id()) :: :ok | error()

  @doc """
  Gives the element with this ID the focus, once the newest frame is on the screen. The window itself
  isn't brought to the front.

  `:ok` only says that it was asked. If the element isn't there by then, or can't take the focus,
  `{:window, :focus_missed, id}` is queued. Only the window's own process calls it.
  """
  @callback focus_element(window_id(), id :: String.t()) :: :ok | error()

  @doc """
  From now on `pid` is told which window gets the focus. Which one has it already is not told.

  It is a new `Hob.Windows` that calls this. Windows that an earlier one left behind without a
  process are closed: nobody else could. While that earlier one lives this is refused with
  `{:error, :already_followed}`, for the two would take the focus and the windows from each other.
  """
  @callback follow_focus(pid()) :: :ok | error()

  @doc """
  Shows the system's dialog to choose files or folders, or where to save one. It returns at once: the
  dialog can be open for minutes. The answer is an event with `tag`. Several can be open.
  """
  @callback ask_for_paths(window_id(), paths_kind(), tag :: term(), paths_options()) ::
              :ok | error()

  @doc """
  Has screen readers say `text`: when they have finished with `:polite`, at once with `:assertive`.
  """
  @callback announce(window_id(), text :: String.t(), :polite | :assertive) :: :ok | error()

  @doc """
  Answers `{:hob_quit, :system, within_ms}`: whether the app lets the session end. `:yes` can end the VM
  before it returns. It does nothing if the system isn't waiting.
  """
  @callback quit_answer(:yes | :no) :: :ok

  @doc """
  Closes the window. Its queued events are dropped and counted, and so are those that still come for
  it: a window that is opened again with the same ID never gets them.

  From the moment it returns the ID is unknown and can be opened again. The window itself may take
  a little longer to disappear. An error is logged, except `:unknown_window`: the window may have
  been closed already.
  """
  @callback close(window_id()) :: :ok | error()
end
