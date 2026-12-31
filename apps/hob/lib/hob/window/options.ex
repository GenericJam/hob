defmodule Hob.Window.Options do
  @moduledoc """
  The options a window is opened with, as the app gives them and as `c:Hob.Native.open/4` gets
  them.

  The one place where they are put together: what `Hob.Windows.open/5` gets wins over what follows
  `use Hob.Window`, and that over the defaults here. The names and meanings are those of
  `Hob.WindowSpec`. They hold from when the window is opened, again after a crash too.
  """

  @max_title_bytes 512

  @defaults [title: "", size: nil, min_size: nil, resizable: true, chrome: :system] ++
              [place: nil, remember: nil]

  @doc """
  Checks the app's options and adds the defaults.

    * `:title` - text for the title bar and the system's window lists, at most 512 bytes. Empty
      by default. What isn't UTF-8 in it is shown as `\uFFFD`.
    * `:size` - `{width, height}`, whole numbers of points before the UI scale. By default the
      native side chooses.
    * `:min_size` - the smallest size the user can make it, in the same way. None by default.
    * `:resizable` - `true` by default.
    * `:remember` - a name under which the window's size and place are kept, any term that can name
      a window, as `{:note, 7}` (`Hob.WindowPlacement` has the exceptions).
      It is kept until `Hob.WindowPlacement.forget/1`.
      It opens where it was when it was last closed, on the displays there are now
      (`Hob.WindowPlacement`). The first time it has the `:size`. Two windows need two names.
    * `:place` - a `Hob.WindowPlacement` to open at, for an app that keeps places itself. Its size
      counts instead of `:size`, and a place that `:remember` finds instead of both. On Wayland
      the system places windows, and only the size and whether it was maximized are of use.
    * `:chrome` - `:system`, the default, for the system's title bar, or `:content` to have the
      app draw there.

  Raises `ArgumentError` for any other option or value. The message doesn't quote the value: a
  title can come from the assigns.
  """
  @spec new!(keyword()) :: map()
  def new!(opts) do
    :ok = check_names!(opts, Keyword.keys(@defaults))
    options = shown_title(Map.new(@defaults ++ opts))

    for {name, value} <- options, not valid?(name, value) do
      raise ArgumentError, "the window option #{inspect(name)} must be #{expected(name)}"
    end

    options
  end

  defp shown_title(%{title: title} = options) when is_binary(title),
    do: %{options | title: String.replace_invalid(title)}

  defp shown_title(options), do: options

  @doc "As `new!/1`, with the options after `module`'s `use Hob.Window` for defaults."
  @spec new!(module(), keyword()) :: Hob.Native.options()
  def new!(module, opts) do
    # What the app got wrong is told first, and by itself.
    _valid = new!(opts)
    given = given(module)
    _valid = new!(given)
    new!(Keyword.merge(given, opts))
  end

  @doc """
  Raises `ArgumentError` unless a window's arguments are a map. A keyword list there is most often
  meant as options, which would be lost in the assigns.
  """
  @spec check_args!(term()) :: :ok
  def check_args!(args) when is_map(args), do: :ok

  def check_args!(_args) do
    raise ArgumentError,
          "a window's arguments are a map, as in %{title: ...}. Its options come after them, as in " <>
            "%{}, title: \"To-do\", or in use Hob.Window"
  end

  # A window need not `use Hob.Window`. What isn't a module at all is refused elsewhere.
  defp given(module) do
    if is_atom(module) and Code.ensure_loaded?(module) and
         function_exported?(module, :__hob_window_options__, 0),
       do: module.__hob_window_options__(),
       else: []
  end

  @doc """
  Raises `ArgumentError` unless `opts` is a keyword list with only `allowed` names, each once.

  Unlike `Keyword.validate!/2` it names the names only. The values can be the app's.
  """
  @spec check_names!(term(), [atom()]) :: :ok
  def check_names!(opts, allowed) do
    unless Keyword.keyword?(opts), do: raise(ArgumentError, "options must be a keyword list")

    names = Keyword.keys(opts)

    with [_ | _] = unknown <- names |> Enum.uniq() |> Enum.reject(&(&1 in allowed)) do
      raise ArgumentError,
            "unknown options #{inspect(unknown)}; the options are #{inspect(allowed)}" <>
              if(:size in allowed and Enum.any?(unknown, &(&1 in [:width, :height])),
                do: ". Width and height are one option: size: {480, 600}",
                else: ""
              )
    end

    with [_ | _] = repeated <- Enum.uniq(names -- Enum.uniq(names)) do
      raise ArgumentError, "options given more than once: #{inspect(repeated)}"
    end

    :ok
  end

  defp valid?(:title, title),
    do: is_binary(title) and byte_size(title) <= @max_title_bytes

  defp valid?(name, nil) when name in [:size, :min_size], do: true

  defp valid?(name, {width, height}) when name in [:size, :min_size],
    do: is_integer(width) and width > 0 and is_integer(height) and height > 0

  defp valid?(:place, nil), do: true

  defp valid?(:place, %Hob.WindowPlacement{} = place) do
    numbers = [place.x, place.y, place.width, place.height]
    Enum.all?(numbers, &is_number/1) and is_boolean(place.maximized)
  end

  defp valid?(:remember, nil), do: true
  # Not a name: whoever writes `remember: true` means something else.
  defp valid?(:remember, name) when is_boolean(name), do: false
  defp valid?(:remember, name), do: Hob.WindowPlacement.valid_name?(name)

  defp valid?(:resizable, resizable), do: is_boolean(resizable)
  defp valid?(:chrome, chrome), do: chrome in [:system, :content]
  defp valid?(_name, _value), do: false

  defp expected(:title), do: "text of at most #{@max_title_bytes} bytes"
  defp expected(:resizable), do: "a boolean"
  defp expected(:place), do: "a Hob.WindowPlacement with numbers for its place and size"

  defp expected(:remember),
    do: "a name, any term a window's name can be, without a process or function in it"

  defp expected(:chrome), do: ":system or :content"
  defp expected(_size), do: "{width, height}, both positive integers"
end
