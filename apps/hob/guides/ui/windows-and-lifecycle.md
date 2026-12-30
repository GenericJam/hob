# Windows and lifecycle

Window topology remains application-owned. Window specifications declare
platform constraints, while optional view callbacks decide how lifecycle
requests affect application state.

## Window lifecycle

Window declarations contain only declarative platform constraints:

```elixir
window "Workspace" do
  size 1100, 720
  min_size 760, 480
  resizable true
  chrome :content
  root WorkspaceView
end
```

Views opt into lifecycle handling through an idiomatic optional behaviour
callback rather than arbitrary routing strings:

```elixir
def handle_window_event(:close_request, _event, assigns) do
  {:noreply, %{assigns | close_dialog_open: true}}
end

def handle_window_event(:focus, _event, assigns) do
  {:noreply, %{assigns | window_active: true}}
end

def handle_window_event(:blur, _event, assigns) do
  {:noreply, %{assigns | window_active: false}}
end

def handle_window_event(:appearance, %{value: mode}, assigns) do
  {:noreply, %{assigns | os_appearance: mode}}
end
```

`:appearance` reports the operating system's light or dark setting (`:light` or
`:dark`) when the window opens and again whenever the user changes it, so a view
can follow the system theme live while still offering its own override.

Exporting `handle_window_event/3` enables interception and activation delivery
for the view's window. A close request remains asynchronous. Return
`{:noreply, assigns}` to keep the window open—for example while rendering an
application-owned confirmation dialog—or `{:close, assigns}` to approve closure.
Ordinary `handle_event/3` handlers may also return `{:close, assigns}` after a
confirmation action.
If `handle_window_event/3` raises, the error is logged and the window stays open with
the state it had, also on a close request.

`min_size`, `resizable`, and `chrome` are declarative creation options interpreted by the
native display. `chrome :system` is the default; `chrome :content` extends
application content into native chrome and enables ordinary containers marked
with `window_control="drag|close|maximize|minimize"`. Creation-option changes
reopen the native window while retaining its session ID. See
[Decision: declarative native window chrome](window-chrome.html)
for platform behavior and fallback rules. The existing `:window_closed` event remains an internal final
notification after a window actually closes. Window `:focus` and `:blur`
callbacks report native activation and are separate from element focus.

## While no window can be seen

macOS slows an app down while its windows are covered, hidden or minimized (App Nap). For a
hob app that would be the whole Erlang VM: timers seconds late, also those that keep a
connection alive or save the user's work. hob tells macOS not to. The Mac still goes to sleep
by itself, and covered windows still aren't drawn.

An app that has nothing to do while nobody looks at it can let macOS slow it down:

```elixir
config :hob, app_nap: true
```

`HOB_APP_NAP=1` does the same for one start. It is read when the app starts.
