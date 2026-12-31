defmodule Hob.Window.Options do
  @moduledoc """
  The options a window is opened with, as the app gives them and as `c:Hob.Native.open/4` gets
  them.

  The one place where they are put together. The names and meanings are those of
  `Hob.WindowSpec`. They hold from when the window is opened, again after a crash too.
  """

  @max_title_bytes 512

  @defaults [title: "", size: nil, min_size: nil, resizable: true, chrome: :system]

  @doc """
  Checks the app's options and adds the defaults.

    * `:title` - text for the title bar and the system's window lists, at most 512 bytes. Empty
      by default. What isn't UTF-8 in it is shown as `\uFFFD`.
    * `:size` - `{width, height}`, whole numbers of points before the UI scale. By default the
      native side chooses.
    * `:min_size` - the smallest size the user can make it, in the same way. None by default.
    * `:resizable` - `true` by default.
    * `:chrome` - `:system`, the default, for the system's title bar, or `:content` to have the
      app draw there.

  Raises `ArgumentError` for any other option or value. The message doesn't quote the value: a
  title can come from the assigns.
  """
  @spec new!(keyword()) :: Hob.Native.options()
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
            "unknown options #{inspect(unknown)}; the options are #{inspect(allowed)}"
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

  defp valid?(:resizable, resizable), do: is_boolean(resizable)
  defp valid?(:chrome, chrome), do: chrome in [:system, :content]
  defp valid?(_name, _value), do: false

  defp expected(:title), do: "text of at most #{@max_title_bytes} bytes"
  defp expected(:resizable), do: "a boolean"
  defp expected(:chrome), do: ":system or :content"
  defp expected(_size), do: "{width, height}, both positive integers"
end
