defmodule Hob.Surface do
  @moduledoc """
  What fills a region of a window with something hob doesn't draw itself: an outside program
  (`Hob.Surface.Program`), a 3D engine, a video decoder.

  A surface is a process. The window tells it what happens to its region with `c:tell/2` and
  never waits for it to draw. Where the pictures go is up to the surface.

  Things that may surprise you:

  - Nothing outside the surface can see what is in its pixels, so it has to say it in words:
    `c:describe/1` gives a label and a readable state, for screen readers and for agents.
  - Pointer positions are in logical points from the region's top left corner. A picture is
    drawn in device pixels: multiply by the geometry's `scale`.
  - Keys belong to the surface only while it has the focus. A surface ignores keys it is told
    about at other times.
  - A region that hasn't been laid out yet, or is collapsed, has a size of 0.
  """

  @modifiers [:ctrl, :alt, :shift, :cmd, :fn]
  @buttons [:left, :right, :middle, :back, :forward]
  @pointer_phases [:move, :down, :up, :enter, :leave]

  @typedoc "Size in logical points, the same in device pixels, and device pixels to a point."
  @type geometry :: %{
          width: float(),
          height: float(),
          pixel_width: non_neg_integer(),
          pixel_height: non_neg_integer(),
          scale: float()
        }

  @type theme :: :light | :dark
  @type modifier :: :ctrl | :alt | :shift | :cmd | :fn
  @type button :: :left | :right | :middle | :back | :forward

  @type pointer :: %{
          required(:phase) => :move | :down | :up | :enter | :leave,
          required(:x) => number(),
          required(:y) => number(),
          optional(:button) => button() | nil,
          optional(:modifiers) => [modifier()]
        }

  @typedoc "Positive `dx` and `dy` move the content right and down."
  @type wheel :: %{
          required(:x) => number(),
          required(:y) => number(),
          required(:dx) => number(),
          required(:dy) => number(),
          optional(:modifiers) => [modifier()]
        }

  @type key :: %{
          required(:phase) => :down | :up,
          required(:key) => String.t(),
          optional(:text) => String.t() | nil,
          optional(:repeat) => boolean(),
          optional(:modifiers) => [modifier()]
        }

  @type event ::
          {:resize, geometry()}
          | {:visible, boolean()}
          | {:theme, theme()}
          | {:focus, boolean()}
          | {:pointer, pointer()}
          | {:wheel, wheel()}
          | {:key, key()}

  @type description :: %{label: String.t(), state: String.t()}

  @doc "Starts the surface, linked to the caller."
  @callback start_link(options :: keyword()) :: GenServer.on_start()

  @doc "Tells the surface what happened to its region. Returns at once."
  @callback tell(surface :: pid(), event()) :: :ok

  @doc "The surface's name and what it shows now, in words."
  @callback describe(surface :: pid()) :: description()

  @doc "The geometry of a region of `width` by `height` logical points at `scale`."
  @spec geometry(number(), number(), number()) :: geometry()
  def geometry(width, height, scale \\ 1.0)
      when is_number(width) and width >= 0 and is_number(height) and height >= 0 and
             is_number(scale) and scale > 0 do
    %{
      width: width / 1,
      height: height / 1,
      pixel_width: round(width * scale),
      pixel_height: round(height * scale),
      scale: scale / 1
    }
  end

  defguardp is_points(size) when is_number(size) and size >= 0
  defguardp is_pixels(size) when is_integer(size) and size >= 0

  @doc """
  Fills in what `event` leaves out, so a surface always gets every key; raises
  `ArgumentError` when it isn't a `t:event/0`. For the modules that implement `c:tell/2`.
  """
  @spec event!(event()) :: event()
  def event!(
        {:resize, %{width: w, height: h, pixel_width: pw, pixel_height: ph, scale: s}} = event
      )
      when is_points(w) and is_points(h) and is_pixels(pw) and is_pixels(ph) and
             is_number(s) and s > 0,
      do: event

  def event!({kind, on?} = event) when kind in [:visible, :focus] and is_boolean(on?), do: event
  def event!({:theme, theme} = event) when theme in [:light, :dark], do: event

  def event!({:pointer, %{phase: phase, x: x, y: y} = pointer} = event)
      when phase in @pointer_phases and is_number(x) and is_number(y) do
    pointer = fill_in!(pointer, %{phase: nil, x: nil, y: nil, button: nil, modifiers: []}, event)
    if pointer.button in [nil | @buttons], do: {:pointer, pointer}, else: invalid!(event)
  end

  def event!({:wheel, %{x: x, y: y, dx: dx, dy: dy} = wheel} = event)
      when is_number(x) and is_number(y) and is_number(dx) and is_number(dy) do
    {:wheel, fill_in!(wheel, %{x: nil, y: nil, dx: nil, dy: nil, modifiers: []}, event)}
  end

  def event!({:key, %{phase: phase, key: name} = key} = event)
      when phase in [:down, :up] and is_binary(name) do
    defaults = %{phase: nil, key: nil, text: nil, repeat: false, modifiers: []}
    key = fill_in!(key, defaults, event)

    if (is_nil(key.text) or is_binary(key.text)) and is_boolean(key.repeat),
      do: {:key, key},
      else: invalid!(event)
  end

  def event!(event), do: invalid!(event)

  defp fill_in!(given, defaults, event) do
    filled = Map.merge(defaults, given)

    if map_size(filled) == map_size(defaults) and is_list(filled.modifiers) and
         Enum.all?(filled.modifiers, &(&1 in @modifiers)),
       do: filled,
       else: invalid!(event)
  end

  @spec invalid!(term()) :: no_return()
  defp invalid!(event), do: raise(ArgumentError, "not a surface event: #{inspect(event)}")
end
