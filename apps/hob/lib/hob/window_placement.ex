defmodule Hob.WindowPlacement do
  @moduledoc """
  Remembers where a window was: its size, position, display and whether it was maximised.

  A `Hob.Window` does this by itself when it is opened with `:remember` (`Hob.Window.Options`). An
  app on `Hob.Runtime` can only use the size.

  It is kept in `Hob.Settings`, so without a repo it is forgotten when the app stops.

  Displays come and go between two starts, so what was saved is not where the window should
  open. `restore/2` works that out from the displays there are now. What may surprise:

    * The placement carries the whole display it was on, not only its ID. When a display is
      moved to another side of the main one, all coordinates on it change, and only the old
      rectangle tells where on the display the window was.
    * All of it is in points of the screen, also the size, whatever the UI scale is
      (`Hob.Windows.set_ui_scale/2`). So a window comes back as large as it was, though its contents may be
      larger now. Give it as a place: `open(windows, :main, MyApp.Main, %{}, place: placement)`. With
      `size: {placement.width, placement.height}` it would be multiplied by the scale, as every `size`.
      If a window's `min_size` has become larger than the place, it wins, and the display wins over both.
    * A display's rectangle is the part windows can use, without menu bar and taskbar. A title
      bar under the menu bar can't be reached.
    * For a maximised window the rectangle is the one it returns to, not the whole screen.
    * The display's ID has to be one that stays the same over restarts.
    * A name can be any term a window's name can be, as `{:note, 7}`, but for one with a process, a
      reference, a port or a function in it: the next start makes others. `:main` and `"main"` are
      one name here.
  """

  alias Hob.Settings

  # A window may stay partly off its display, where the user put it, as long as this much of
  # its title bar is on it. The buttons at the end of a title bar can't be dragged, and on
  # Windows they take 138 points.
  @grab_width 200
  @grab_height 32

  @enforce_keys [:x, :y, :width, :height]
  defstruct [:x, :y, :width, :height, display: nil, maximized: false]

  @type display :: %{
          required(:id) => String.t() | integer(),
          required(:x) => number(),
          required(:y) => number(),
          required(:width) => number(),
          required(:height) => number(),
          optional(:primary) => boolean(),
          optional(atom()) => term()
        }

  @typedoc "In points of the screen. `x` and `y` are in the coordinates all displays share."
  @type t :: %__MODULE__{
          x: number(),
          y: number(),
          width: number(),
          height: number(),
          display: display() | nil,
          maximized: boolean()
        }

  @doc "Whether a placement can be kept under `name`."
  @spec valid_name?(term()) :: boolean()
  def valid_name?(name),
    do: name not in [nil, :self, ""] and not is_integer(name) and lasting?(name)

  @doc "Saves the placement of the window named `name`."
  @spec save(term(), t()) :: :ok | {:error, term()}
  def save(name, %__MODULE__{} = placement),
    do: Settings.put(key(name), Map.from_struct(placement))

  @doc "The placement saved for the window named `name`, as it was. See `restore/2`."
  @spec load(term()) :: {:ok, t()} | :not_found
  def load(name) do
    name = key(name)
    # A window opens somewhere, also when the database can't be used.
    saved = if Settings.loaded?(), do: Settings.get(name)

    if rectangle?(saved) and display?(saved[:display]) and is_boolean(saved[:maximized]),
      do: {:ok, struct(__MODULE__, saved)},
      else: :not_found
  end

  @doc """
  Forgets the placement of the window named `name`, if there is one.

  hob keeps every placement, so an app that remembers a window for each note, with
  `remember: {:note, id}`, calls this when a note is deleted. Close its window first: a window saves
  its place as it closes.
  """
  @spec forget(term()) :: :ok
  def forget(name), do: Settings.delete(key(name))

  @doc """
  Where the window should open on `displays`, the ones there are now.

  On the display it was on, it keeps its place there, and is moved only if too little of its
  title bar could be reached. If that display is gone, it is moved as a whole onto the one it
  overlaps most, or else the primary one, or else the first. It is never larger than the
  display. With no displays at all the placement is returned as it is.
  """
  @spec restore(t(), [display()]) :: t()
  def restore(%__MODULE__{} = placement, []), do: placement

  def restore(%__MODULE__{} = placement, displays) do
    case Enum.find(displays, &(placement.display && &1.id == placement.display.id)) do
      nil ->
        display = nearest(placement, displays)
        fit(placement, display, {placement.x, placement.y}, {placement.width, placement.height})

      display ->
        x = display.x + placement.x - placement.display.x
        y = display.y + placement.y - placement.display.y
        fit(placement, display, {x, y}, {@grab_width, @grab_height})
    end
  end

  # At least `seen_width` by `seen_height` of the window, from its top, stay on the display.
  defp fit(placement, display, {x, y}, {seen_width, seen_height}) do
    width = min(placement.width, display.width)
    height = min(placement.height, display.height)
    seen_width = min(seen_width, width)
    seen_height = min(seen_height, height)
    right = display.x + display.width
    bottom = display.y + display.height

    %{
      placement
      | x: x |> max(display.x + seen_width - width) |> min(right - seen_width),
        y: y |> max(display.y) |> min(bottom - seen_height),
        width: width,
        height: height,
        display: display
    }
  end

  defp nearest(placement, displays) do
    best = Enum.max_by(displays, &overlap(placement, &1))

    if overlap(placement, best) > 0,
      do: best,
      else: Enum.find(displays, hd(displays), & &1[:primary])
  end

  defp overlap(a, b) do
    width = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
    height = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
    max(width, 0) * max(height, 0)
  end

  defp display?(nil), do: true
  defp display?(display), do: rectangle?(display) and is_map_key(display, :id)

  defp rectangle?(%{x: x, y: y, width: width, height: height}),
    do: Enum.all?([x, y, width, height], &is_number/1) and width > 0 and height > 0

  defp rectangle?(_other), do: false

  # The message doesn't quote the name: it can be the path of somebody's file.
  defp key(name) do
    unless valid_name?(name) do
      raise ArgumentError,
            "expected a window's name: any term but nil, :self, an empty string and an integer, " <>
              "with no process, reference, port or function in it"
    end

    "hob.window_placement." <> written(name)
  end

  defp written(name) when is_atom(name), do: Atom.to_string(name)

  defp written(name) do
    if is_binary(name) and String.valid?(name),
      do: name,
      else: "term:" <> (name |> hash() |> Base.encode16(case: :lower))
  end

  # Of the same bytes in every run. A new major version of OTP may write a map in another order: then
  # such a window opens once as if for the first time.
  defp hash(name),
    do: :crypto.hash(:sha256, :erlang.term_to_binary(name, [:deterministic, minor_version: 2]))

  defp lasting?(name) when is_tuple(name), do: name |> Tuple.to_list() |> lasting?()
  defp lasting?(name) when is_map(name), do: name |> :maps.to_list() |> lasting?()
  defp lasting?([first | rest]), do: lasting?(first) and lasting?(rest)

  defp lasting?(name),
    do: not (is_pid(name) or is_reference(name) or is_port(name) or is_function(name))
end
