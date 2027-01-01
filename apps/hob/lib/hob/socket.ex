defmodule Hob.Socket do
  @moduledoc """
  State passed through `Hob.Window` callbacks. A `Hob.View` has no socket, only its assigns.

  Adapted from `Mob.Socket`. What is surprising: nothing here acts at once. `start_async/4`,
  `cancel_async/3`, `focus/2`, `open_files/3`, `open_url/3`, `announce/3`, `open_window/5`, `focus_window/2` and `close_window/2` only note a request
  in the socket. The window's process carries the requests out, in the order they were made,
  once the callback has returned and what it changed has been rendered. A callback that
  raises, or whose result can't be rendered, therefore leaves nothing behind: no task, no
  window and no state. Only one that closes its own window is not rendered, as there is
  nothing left to show. Of the tasks it starts only those with `on_close: :finish` are started.

  `use Hob.Window` imports all of this but `new/2`.
  """

  alias Hob.Window.External
  alias Hob.Window.Finishing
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
          | {:open_external, External.kind(), binary(), tag :: term(), External.options()}
          | {:announce, String.t(), :polite | :assertive}
          | {:focus_window, target()}
          | {:close_window, target()}
          | {:start_async, term(), (-> term()), on_close :: :stop | :finish}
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

  A task already running under `name` is stopped and reports nothing, and a task stops with its window.
  That is right for a search or a download.

  For a task that writes something give `on_close: :finish`:

      start_async(socket, :save, fn -> Notes.save(text) end, on_close: :finish)

    * It runs to its end when the window closes or crashes, and also when it is started in the same
      callback that closes the window. What it gives then goes into the log.
    * The app stops only when all of them are done, but after the `:close_timeout` of `Hob.Windows` at
      the latest (5 seconds if that is `:infinity`). The log names what was cut off. If the VM is
      killed, or the system ends the session, they end too.
    * Those with the same name run one after the other, in the order they were started, and
      `handle_async/3` gets the outcome of each. So no save overtakes a newer one, but a save for each
      key that is pressed waits in a long queue. Start the next one only when the last has answered:

          def handle_info({:change, :text, text}, socket),
            do: {:noreply, socket |> assign(text: text, changed?: true) |> save()}

          def handle_async(:save, _outcome, socket),
            do: {:noreply, socket |> assign(saving?: false) |> save()}

          defp save(%{assigns: %{changed?: true, saving?: false, text: text}} = socket) do
            socket
            |> assign(changed?: false, saving?: true)
            |> start_async(:save, fn -> Notes.save(text) end, on_close: :finish)
          end

          defp save(socket), do: socket

  A short write to SQLite takes a millisecond or two and needs no task: do it in `handle_info/2`.
  """
  @spec start_async(t(), term(), (-> term()), on_close: :stop | :finish) :: t()
  def start_async(%__MODULE__{} = socket, name, fun, opts \\ []) when is_function(fun, 0) do
    ensure_handle_async!(socket.__hob__.window)
    :ok = Options.check_names!(opts, [:on_close])
    on_close = Keyword.get(opts, :on_close, :stop)

    unless on_close in [:stop, :finish],
      do: raise(ArgumentError, "the option :on_close must be :stop or :finish")

    if on_close == :finish and not Finishing.started?() do
      raise "start_async/4 with on_close: :finish needs hob's application, which isn't started: " <>
              "call Application.ensure_all_started(:hob) first"
    end

    request(socket, {:start_async, name, fun, on_close})
  end

  @doc """
  Stops the task running under `name` and gives `{:exit, reason}` to `handle_async/3`. Does
  nothing if no such task runs. With `on_close: :finish` that is each one this window started under
  the name, also those that wait.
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

  It happens once what the callback changed is on the screen, so the element may be new. What
  scrolls around it scrolls until it is in view. The last one asked for has it in the end. In development the log says so if no element has the ID, or if it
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
  minutes, and more than one can be open: the tag tells them apart. While one with this tag is open,
  another isn't shown. No answer comes if the window closes or crashes first. If something chosen has no
  path on this computer, as a file on a server can, the answer is an error that says how many, and none
  of the others comes.

  Options:

    * `:multiple` - whether more than one file can be chosen, `false` by default.
    * `:types` - the types of file offered, as `[{"Pictures", ["png", "jpg"]}, {"PDF", ["pdf"]}]`. They
      help the person, and check nothing: the system may let any file through, so look at what you got.
      A Mac offers all types together and shows no labels.
    * `:start` - the folder the dialog starts in. Else the system decides.
    * `:button` - the text of the button that opens them.

  The key for it is best a shortcut that doesn't repeat while it is held:
  `{"primary-o", :open, repeat: false}`.
  """
  @spec open_files(t(), term(), keyword()) :: t()
  def open_files(%__MODULE__{} = socket, tag, opts \\ []),
    do: ask_for_paths(socket, :open_files, tag, opts, [:multiple, :types, :start, :button])

  @doc "As `open_files/3`, for folders, without `:types`. The answer is `{:open_folders, tag, answer}`."
  @spec open_folders(t(), term(), keyword()) :: t()
  def open_folders(%__MODULE__{} = socket, tag, opts \\ []),
    do: ask_for_paths(socket, :open_folders, tag, opts, [:multiple, :start, :button])

  @doc """
  Shows the system's dialog to choose where to save a file. The answer comes as
  `{:save_file, tag, answer}`, as for `open_files/3`, with one path in the list. The system has asked
  already whether to replace a file that is there. Nothing is written: that is for the app.

  If your app adds an ending to the name itself, it has to look whether that file is there: the system
  asked about the name it gave you.

  Options: `:name`, the name it suggests, and `:types` and `:start` as for `open_files/3`. The first
  ending is the one a name gets that is typed without one, where the system does that.
  """
  @spec save_file(t(), term(), keyword()) :: t()
  def save_file(%__MODULE__{} = socket, tag, opts \\ []),
    do: ask_for_paths(socket, :save_file, tag, opts, [:name, :types, :start])

  @doc """
  Opens a link in the program the system has for it, the browser for instance:

      open_url(socket, "https://example.com/help")

  Only `https`, `http` and `mailto` are opened. A link can come from outside, as in a text somebody else
  wrote, and other schemes reach other programs on the computer. Name those your app needs, as in
  `schemes: ["tel"]`; `data`, `file`, `javascript` and `vbscript` are never opened.

  With `tag: :help` the answer comes as `{:open_url, :help, answer}`:

    * `:ok` - the system has taken it. Nobody tells whether the page is there. It needs no clause. On a
      Linux desktop without a portal it only says that `xdg-open` was started.
    * `{:error, :scheme_not_allowed}` or `{:error, :invalid_url}` - it wasn't opened.
    * `{:error, text}` - the system couldn't, with its words for the log.

  Without a tag a failure goes into the log. Asked for twice within a second, as by a double click, the
  same opens once, and is answered once.
  """
  @spec open_url(t(), String.t(), tag: term(), schemes: [String.t()]) :: t()
  def open_url(%__MODULE__{} = socket, url, opts \\ []) when is_binary(url),
    do: open_external(socket, :open_url, url, opts, [:schemes])

  @doc """
  Opens a file in the program the system has for it, for instance a PDF your app has written:

      open_file(socket, path, tag: :export)

  `path` is a full path. The answer and `:tag` are as for `open_url/3`, with the name `:open_file`. These
  errors say why hob didn't try: `:not_found`, `:folder` (`show_file/3` shows one), `:not_a_file` for a
  device, and `:program`.

  What can be run isn't opened, unless you say `programs: true`: programs and scripts, installers, and
  what stands for them, as a shortcut. hob goes by the ending of the file the path leads to, and but on
  Windows by how it begins. This keeps a mistake from starting a program. It is no protection against a file
  from somebody who means harm.

  Don't open a path out of a text or a file from outside. On Windows one to a shared folder of another
  computer signs in there with the user's name and a hash of the password, already when hob looks at it.
  """
  @spec open_file(t(), Path.t(), tag: term(), programs: boolean()) :: t()
  def open_file(%__MODULE__{} = socket, path, opts \\ []),
    do: open_external(socket, :open_file, full_path!(path, :open_file), opts, [:programs])

  @doc """
  Shows a file or a folder in the file manager, selected in the folder it is in. Where the desktop can't
  select one, the folder opens.

      show_file(socket, path)

  `path` is a full path. The answer and `:tag` are as for `open_url/3`, with the name `:show_file`; of the
  errors `:not_found` is its own.
  """
  @spec show_file(t(), Path.t(), tag: term()) :: t()
  def show_file(%__MODULE__{} = socket, path, opts \\ []),
    do: open_external(socket, :show_file, full_path!(path, :show_file), opts, [])

  @doc """
  Has screen readers say `text`, for what happens without the focus moving there, as "3 files copied".
  They finish what they are saying first; with `:assertive` they are interrupted, for what can't wait.
  Saying the same again is heard again. Of several from one callback all are said, the assertive ones
  first.

  It is said aloud, and programs that read the screen get it: never a password.
  """
  @spec announce(t(), String.t(), :polite | :assertive) :: t()
  def announce(%__MODULE__{} = socket, text, politeness \\ :polite)
      when politeness in [:polite, :assertive] do
    unless is_binary(text) and text != "" do
      raise ArgumentError, "expected a text to announce that isn't empty"
    end

    request(socket, {:announce, Hob.ShownText.new(text), politeness})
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

  defp open_external(socket, kind, target, opts, names) do
    :ok = Options.check_names!(opts, [:tag | names])
    schemes = Keyword.get(opts, :schemes, [])
    programs? = Keyword.get(opts, :programs, false)

    unless is_list(schemes) and not List.improper?(schemes) and
             Enum.all?(schemes, &External.allowable?/1) do
      raise ArgumentError,
            "the option :schemes of #{kind}/3 must be a list as [\"tel\"], in lower case and without " <>
              "the colon; data, file, javascript and vbscript are never opened"
    end

    unless is_boolean(programs?),
      do: raise(ArgumentError, "the option :programs of #{kind}/3 must be true or false")

    options = %{schemes: ["https", "http", "mailto" | schemes], programs: programs?}
    request(socket, {:open_external, kind, target, opts[:tag], options})
  end

  # What isn't quoted can come from the assigns.
  defp full_path!(path, kind) do
    unless is_binary(path) and no_nul?(path) and Path.type(path) != :relative,
      do: raise(ArgumentError, "#{kind}/3 needs a full path, as Path.expand/1 makes one")

    path
  end

  defp ask_for_paths(_socket, kind, nil, _opts, _names),
    do: raise(ArgumentError, "#{kind}/3 needs a tag to answer with, any term but nil")

  defp ask_for_paths(socket, kind, tag, opts, names) do
    :ok = Options.check_names!(opts, names)
    defaults = %{multiple: false, button: nil, start: nil, name: nil, types: []}
    options = Map.merge(defaults, Map.new(opts))

    # The values aren't quoted: they can come from the assigns.
    for {name, value} <- options, not path_option?(name, value) do
      raise ArgumentError, "the option #{inspect(name)} of #{kind}/3 must be #{expected(name)}"
    end

    request(socket, {:ask_for_paths, kind, tag, options})
  end

  defp path_option?(:multiple, value), do: is_boolean(value)
  defp path_option?(_name, nil), do: true
  defp path_option?(:start, value), do: is_binary(value) and value != "" and no_nul?(value)

  defp path_option?(:types, value),
    do: is_list(value) and not List.improper?(value) and Enum.all?(value, &type_of_file?/1)

  defp path_option?(_name, value), do: short_text?(value)

  defp type_of_file?({label, [_ | _] = endings}),
    do: short_text?(label) and not List.improper?(endings) and Enum.all?(endings, &ending?/1)

  defp type_of_file?(_other), do: false

  # Each system has signs of its own for a pattern.
  defp ending?(ending), do: is_binary(ending) and ending =~ ~r/\A[A-Za-z0-9_+-]+\z/

  defp short_text?(value),
    do: is_binary(value) and value != "" and String.valid?(value) and no_nul?(value)

  defp no_nul?(value), do: not String.contains?(value, <<0>>)

  defp expected(:multiple), do: "true or false"
  defp expected(:start), do: "a path"

  defp expected(:types) do
    "a list of {label, endings}, as in [{\"Pictures\", [\"png\", \"jpg\"]}]; an ending has no dot in it"
  end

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
            "start_async/4 gives its result to handle_async/3, which #{inspect(window)} " <>
              "does not define"
    end
  end
end
