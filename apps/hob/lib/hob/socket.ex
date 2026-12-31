defmodule Hob.Socket do
  @moduledoc """
  State passed through `Hob.Window` callbacks. A `Hob.View` has no socket, only its assigns.

  Adapted from `Mob.Socket`. What is surprising: nothing here acts at once. `start_async/3`,
  `cancel_async/3`, `focus/2`, `open_files/3`, `announce/3`, `open_window/5`, `focus_window/2` and `close_window/2` only note a request
  in the socket. The window's process carries the requests out, in the order they were made,
  once the callback has returned and what it changed has been rendered. A callback that
  raises, or whose result can't be rendered, therefore leaves nothing behind: no task, no
  window and no state. Only one that closes its own window is not rendered, as there is
  nothing left to show. The tasks it starts are not started.

  `use Hob.Window` imports all of this but `new/2`.
  """

  alias Hob.Window.Options

  @typedoc """
  Any term, as a tag is: `:main`, `"notes"`, `{:details, id}`. But not `nil`, `:self`, an empty string
  or an integer, which is a window's ID.
  """
  @type window_name :: term()
  @type target :: :self | window_name() | Hob.Native.window_id()
  @type request ::
          {:open_window, window_name(), module(), map(), Hob.Native.options()}
          | {:focus, id :: String.t()}
          | {:ask_for_paths, Hob.Native.paths_kind(), tag :: term(), Hob.Native.paths_options()}
          | {:announce, String.t(), :polite | :assertive}
          | {:focus_window, target()}
          | {:close_window, target()}
          | {:start_async, term(), (-> term())}
          | {:cancel_async, term(), term()}

  @type t :: %__MODULE__{
          assigns: map(),
          __hob__: %{
            required(:window) => module() | nil,
            required(:window_id) => Hob.Native.window_id() | nil,
            required(:name) => window_name() | nil,
            required(:requests) => [request()]
          }
        }

  defstruct assigns: %{}, __hob__: %{window: nil, window_id: nil, name: nil, requests: []}

  @doc "Creates a new socket for a window module."
  @spec new(module(), keyword()) :: t()
  def new(window, opts \\ []) when is_atom(window) and is_list(opts) do
    %__MODULE__{
      __hob__: %{
        window: window,
        window_id: Keyword.get(opts, :window_id),
        name: Keyword.get(opts, :name),
        requests: []
      }
    }
  end

  @doc "Assigns one key."
  @spec assign(t(), atom(), term()) :: t()
  def assign(%__MODULE__{assigns: assigns} = socket, key, value) when is_atom(key) do
    %{socket | assigns: Map.put(assigns, key, value)}
  end

  @doc "Assigns every key of a keyword list or map. The keys must be atoms."
  @spec assign(t(), keyword() | map()) :: t()
  def assign(%__MODULE__{assigns: assigns} = socket, attrs)
      when is_list(attrs) or is_map(attrs) do
    attrs = Map.new(attrs)

    # Status reports print the keys of the assigns, so a key can't be data.
    unless Enum.all?(attrs, fn {key, _value} -> is_atom(key) end) do
      raise ArgumentError, "the keys of assigns must be atoms"
    end

    %{socket | assigns: Map.merge(assigns, attrs)}
  end

  @doc "Updates an existing assign with `fun`; raises `KeyError` if it is absent."
  @spec update(t(), atom(), (term() -> term())) :: t()
  def update(%__MODULE__{assigns: assigns} = socket, key, fun)
      when is_atom(key) and is_function(fun, 1) do
    %{socket | assigns: Map.update!(assigns, key, fun)}
  end

  @doc "Assigns the result of `fun` to `key`, calling it only if `key` is absent."
  @spec assign_new(t(), atom(), (-> term())) :: t()
  def assign_new(%__MODULE__{assigns: assigns} = socket, key, fun)
      when is_atom(key) and is_function(fun, 0) do
    case assigns do
      %{^key => _} -> socket
      _ -> %{socket | assigns: Map.put(assigns, key, fun.())}
    end
  end

  @doc """
  Runs `fun` in a task of its own and gives `{:ok, result}` or `{:exit, reason}` to
  `handle_async/3`. Raises if the window doesn't define `handle_async/3`.

  A task already running under `name` is stopped and reports nothing. Tasks stop with their
  window.
  """
  @spec start_async(t(), term(), (-> term())) :: t()
  def start_async(%__MODULE__{} = socket, name, fun) when is_function(fun, 0) do
    ensure_handle_async!(socket.__hob__.window)
    request(socket, {:start_async, name, fun})
  end

  @doc """
  Stops the task running under `name` and gives `{:exit, reason}` to `handle_async/3`. Does
  nothing if no such task runs.
  """
  @spec cancel_async(t(), term(), term()) :: t()
  def cancel_async(%__MODULE__{} = socket, name, reason \\ {:shutdown, :cancel}) do
    request(socket, {:cancel_async, name, reason})
  end

  @doc """
  Asks for a window named `name`, showing `module` mounted with `args`.

  `args` are a map. `opts` are those of `Hob.Window.Options`, and win over what follows the module's
  `use Hob.Window`. If one is open it is focused and keeps its state and its own arguments. To
  replace it, close it first: `socket |> close_window(name) |> open_window(name, module, args)`.
  """
  @spec open_window(t(), window_name(), module(), map(), keyword()) :: t()
  def open_window(%__MODULE__{} = socket, name, module, args \\ %{}, opts \\ [])
      when is_atom(module) do
    :ok = Options.check_args!(args)

    unless valid_name?(name) do
      raise ArgumentError,
            "expected a window name, any term but nil, :self, an empty string and an integer, " <>
              "which is a window's ID, got: #{inspect(name)}"
    end

    request(socket, {:open_window, name, module, args, Options.new!(module, opts)})
  end

  @doc """
  Gives the element with this `id` the focus, as a text field that has just appeared:

      socket |> assign(:editing, true) |> focus("title")

  It happens once what the callback changed is on the screen, so the element may be new. The last
  one asked for has it in the end. In development the log says so if no element has the ID, or if it
  is one that can't have the focus.
  """
  @spec focus(t(), String.t()) :: t()
  def focus(%__MODULE__{} = socket, id) when is_binary(id) and id != "",
    do: request(socket, {:focus, id})

  def focus(%__MODULE__{}, id) do
    raise ArgumentError,
          "expected the id of an element, a string that isn't empty, got: #{inspect(id)}"
  end

  @doc """
  Shows the system's dialog to choose a file. The answer comes as `{:open_files, tag, answer}`:

      def handle_info({:click, :open, _info}, socket),
        do: {:noreply, open_files(socket, :picture, multiple: true)}

      def handle_info({:open_files, :picture, {:ok, paths}}, socket), do: ...
      def handle_info({:open_files, :picture, _cancelled_or_error}, socket), do: {:noreply, socket}

  `answer` is `{:ok, paths}`, always a list, `:cancelled` or `{:error, reason}`, a text for the log. A
  path is a binary and needn't be UTF-8. The window goes on while the dialog is open, also for
  minutes, and more than one can be open: the tag tells them apart. No answer comes if the window
  closes or crashes first.

  Options: `:multiple`, whether more than one file can be chosen, `false` by default, and `:button`, the
  text of the button that opens them.
  """
  @spec open_files(t(), term(), keyword()) :: t()
  def open_files(%__MODULE__{} = socket, tag, opts \\ []),
    do: ask_for_paths(socket, :open_files, tag, opts, [:multiple, :button])

  @doc "As `open_files/3`, for folders. The answer is `{:open_folders, tag, answer}`."
  @spec open_folders(t(), term(), keyword()) :: t()
  def open_folders(%__MODULE__{} = socket, tag, opts \\ []),
    do: ask_for_paths(socket, :open_folders, tag, opts, [:multiple, :button])

  @doc """
  Shows the system's dialog to choose where to save a file. The answer comes as
  `{:save_file, tag, answer}`, as for `open_files/3`, with one path in the list. The system has asked
  already whether to replace a file that is there. Nothing is written: that is for the app.

  Options: `:directory`, where the dialog starts, the user's home by default, and `:name`, the name it
  suggests.
  """
  @spec save_file(t(), term(), keyword()) :: t()
  def save_file(%__MODULE__{} = socket, tag, opts \\ []),
    do: ask_for_paths(socket, :save_file, tag, opts, [:directory, :name])

  @doc """
  Has screen readers say `text`, for what happens without the focus moving there, as "3 files copied".
  They finish what they are saying first; with `:assertive` they are interrupted, for what can't wait.
  Saying the same again is heard again.
  """
  @spec announce(t(), String.t(), :polite | :assertive) :: t()
  def announce(%__MODULE__{} = socket, text, politeness \\ :polite)
      when politeness in [:polite, :assertive] do
    unless is_binary(text) and String.valid?(text) and String.trim(text) != "" do
      raise ArgumentError, "expected a text to announce, UTF-8 and not empty"
    end

    request(socket, {:announce, text, politeness})
  end

  @doc "Asks for the window with this name or ID, or `:self`, to be focused."
  @spec focus_window(t(), target()) :: t()
  def focus_window(%__MODULE__{} = socket, target) do
    request(socket, {:focus_window, valid_target!(target)})
  end

  @doc """
  Asks for a window to be closed: this one by default, or another by name or ID.

  This window closes without its `handle_close/1` being asked, since it decided itself.
  Another window is asked, and stays open if it refuses.
  """
  @spec close_window(t(), target()) :: t()
  def close_window(%__MODULE__{} = socket, target \\ :self) do
    request(socket, {:close_window, valid_target!(target)})
  end

  @doc false
  @spec take_requests(t()) :: {[request()], t()}
  def take_requests(%__MODULE__{__hob__: hob} = socket) do
    {Enum.reverse(hob.requests), %{socket | __hob__: %{hob | requests: []}}}
  end

  # `:self` and an ID are targets, so no window can have one as its name.
  @doc false
  @spec valid_name?(term()) :: boolean()
  def valid_name?(name), do: not is_integer(name) and name not in [nil, :self, ""]

  defp request(%__MODULE__{__hob__: hob} = socket, request) do
    %{socket | __hob__: %{hob | requests: [request | hob.requests]}}
  end

  defp ask_for_paths(_socket, kind, nil, _opts, _names),
    do: raise(ArgumentError, "#{kind}/3 needs a tag to answer with, any term but nil")

  defp ask_for_paths(socket, kind, tag, opts, names) do
    :ok = Options.check_names!(opts, names)
    defaults = %{multiple: false, button: nil, directory: nil, name: nil}
    options = Map.merge(defaults, Map.new(opts))

    # The values aren't quoted: they can come from the assigns.
    for {name, value} <- options, not path_option?(name, value) do
      raise ArgumentError, "the option #{inspect(name)} of #{kind}/3 must be #{expected(name)}"
    end

    request(socket, {:ask_for_paths, kind, tag, options})
  end

  defp path_option?(:multiple, value), do: is_boolean(value)
  defp path_option?(_name, nil), do: true
  defp path_option?(:directory, value), do: is_binary(value) and value != "" and no_nul?(value)

  defp path_option?(_name, value),
    do: is_binary(value) and value != "" and String.valid?(value) and no_nul?(value)

  defp no_nul?(value), do: not String.contains?(value, <<0>>)

  defp expected(:multiple), do: "true or false"
  defp expected(:directory), do: "a path"
  defp expected(_name), do: "UTF-8 text that isn't empty"

  defp valid_target!(target) do
    if target == :self or (is_integer(target) and target > 0) or valid_name?(target) do
      target
    else
      raise ArgumentError, "expected :self, a window name or a window ID, got: #{inspect(target)}"
    end
  end

  defp ensure_handle_async!(window) do
    unless Code.ensure_loaded?(window) and function_exported?(window, :handle_async, 3) do
      raise ArgumentError,
            "start_async/3 gives its result to handle_async/3, which #{inspect(window)} " <>
              "does not define"
    end
  end
end
