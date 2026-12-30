defmodule Hob.Native.StreamE2ETest do
  # Streamed image resources (`Hob.Stream`) drawn by a real window, checked in its
  # screenshots.
  use ExUnit.Case, async: false

  alias Hob.Inspector

  @moduletag :e2e
  @moduletag timeout: 180_000

  @width 64
  @height 48
  @jpeg Path.expand("../../../support/fixtures/stream_quadrants.jpg", __DIR__)

  defmodule CameraView do
    use Hob.View

    @impl Hob.View
    def render(%{showing: false} = assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full p-[10px] bg-[#202020]">
        <text id="status">{assigns.status}</text>
      </div>
      """
    end

    def render(%{sized: false} = assigns) do
      ~HOB"""
      <div class="flex flex-col items-start w-full h-full p-[10px] bg-[#202020]">
        <div id="camera" class="flex">
          <img raster={Hob.ResourceRef.new("camera", :raster)} label="Camera" />
        </div>
        <text id="status">{assigns.status}</text>
      </div>
      """
    end

    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full p-[10px] bg-[#202020]">
        <div id="camera" class="w-[64px] h-[48px]">
          <img raster={Hob.ResourceRef.new("camera", :raster)} label="Camera" class="w-[64px] h-[48px]" />
        </div>
        <text id="status">{assigns.status}</text>
      </div>
      """
    end

    @impl Hob.View
    def handle_info(:show, assigns), do: {:noreply, %{assigns | showing: true}}
  end

  defmodule CameraApp do
    use Hob.Application

    @impl Hob.Application
    def mount(opts) do
      {:ok,
       [
         window "Hob Stream E2E #{System.unique_integer([:positive])}" do
           size(240, 160)
           root(CameraView, Keyword.merge([showing: true, sized: true, status: "Live"], opts))
         end
       ]}
    end
  end

  defp start_runtime!(opts \\ [], display_opts \\ []) do
    runtime =
      start_supervised!(
        {Hob.Runtime,
         app: CameraApp, args: opts, display: Hob.Display.Native, display_opts: display_opts}
      )

    [%{id: window_id}] = Hob.Runtime.snapshot!(runtime).windows
    {runtime, window_id}
  end

  # A solid BGRA frame of the camera's size.
  defp bgra({r, g, b}), do: :binary.copy(<<b, g, r, 255>>, @width * @height)

  # Frame `index` of a sequence: a colour of its own.
  defp colour(index), do: {rem(index * 8, 256), 255 - rem(index * 8, 256), 128}

  test "the latest frame pushed is drawn in place, in order, without a view update" do
    {runtime, window_id} = start_runtime!(showing: false)

    assert {:ok, %Hob.Stream{id: "camera"} = camera} =
             Hob.Runtime.stream_resource(runtime, :camera,
               format: :bgra,
               width: @width,
               height: @height
             )

    assert Hob.Stream.ref(camera) == Hob.ResourceRef.new("camera", :raster)
    {:ok, _snapshot} = Hob.Runtime.send_view(runtime, window_id, :show)
    revision = Hob.Runtime.info(runtime).revision

    seqs = for index <- 1..30, do: Hob.Stream.push(camera, bgra(colour(index)))
    assert seqs == Enum.map(1..30, &{:ok, &1})
    assert :ok = Hob.Stream.await_presented(camera, 30)

    assert_frame(runtime, colour(30))

    assert {:ok, %{pushed: 30, presented: presented, dropped: dropped, failed: 0} = stats} =
             Hob.Stream.stats(camera)

    assert presented + dropped == 30
    assert %{shown: 30, width: @width, height: @height, last_error: nil} = stats

    # No view rendered and nothing was synchronized for the frames.
    assert Hob.Runtime.info(runtime).revision == revision
  end

  test "a display that isn't drawing the stream drops its frames instead of queueing them" do
    {runtime, window_id} = start_runtime!(showing: false)

    {:ok, camera} =
      Hob.Runtime.stream_resource(runtime, "camera",
        format: :bgra,
        width: @width,
        height: @height
      )

    for index <- 1..20, do: {:ok, ^index} = Hob.Stream.push(camera, bgra(colour(index)))
    assert {:ok, %{pushed: 20, presented: 0, shown: nil}} = Hob.Stream.stats(camera)

    {:ok, _snapshot} = Hob.Runtime.send_view(runtime, window_id, :show)
    assert :ok = Hob.Stream.await_presented(camera, 20)

    assert_frame(runtime, colour(20))
    # The window drew the latest frame, and at most the ones still on their way when it
    # first drew (one ready, one decoding, one waiting): the rest were dropped.
    assert {:ok, %{pushed: 20, presented: presented, dropped: dropped, shown: 20}} =
             Hob.Stream.stats(camera)

    assert presented in 1..3 and presented + dropped == 20
  end

  test "JPEG, NV12 and YUY2 frames are decoded to their colours" do
    {runtime, _window_id} = start_runtime!()
    {:ok, camera} = Hob.Runtime.stream_resource(runtime, "camera")

    # Red, green, blue and white quadrants.
    {:ok, seq} = Hob.Stream.push(camera, File.read!(@jpeg))
    assert :ok = Hob.Stream.await_presented(camera, seq)
    image = capture(runtime)

    for {{x, y}, rgb} <- [
          {{16, 12}, {255, 0, 0}},
          {{48, 12}, {0, 255, 0}},
          {{16, 36}, {0, 0, 255}},
          {{48, 36}, {255, 255, 255}}
        ],
        do: assert_pixel(image, {x, y}, rgb)

    # Green in BT.601 limited-range Y, U, V.
    {y, u, v} = {145, 54, 34}
    luma = :binary.copy(<<y>>, @width * @height)
    nv12 = luma <> :binary.copy(<<u, v>>, div(@width * @height, 4))
    yuy2 = :binary.copy(<<y, u, y, v>>, div(@width * @height, 2))

    for {format, frame} <- [nv12: nv12, yuy2: yuy2] do
      {:ok, seq} = Hob.Stream.push(camera, frame, format: format, width: @width, height: @height)
      assert :ok = Hob.Stream.await_presented(camera, seq)
      assert_frame(runtime, {0, 255, 0})
    end

    # A frame that doesn't fit its layout is refused; one that doesn't decode is counted.
    assert {:error, :frame_data_too_short} =
             Hob.Stream.push(camera, luma, format: :nv12, width: @width, height: @height)

    assert {:error, :invalid_jpeg} = Hob.Stream.push(camera, "not a jpeg")
    {:ok, seq} = Hob.Stream.push(camera, <<0xFF, 0xD8, 0xFF, 0>>)
    assert {:error, :invalid_jpeg} = Hob.Stream.await_presented(camera, seq)
    assert {:ok, %{failed: 1, last_error: :invalid_jpeg}} = Hob.Stream.stats(camera)
    assert_frame(runtime, {0, 255, 0})
  end

  test "an unsized image shows the frame at the display's UI scale" do
    {runtime, _window_id} = start_runtime!([sized: false], ui_scale: 1.5)

    {:ok, camera} =
      Hob.Runtime.stream_resource(runtime, "camera",
        format: :rgba,
        width: @width,
        height: @height
      )

    {:ok, seq} = Hob.Stream.push(camera, :binary.copy(<<255, 0, 0, 255>>, @width * @height))
    assert :ok = Hob.Stream.await_presented(camera, seq)

    assert %{width: 96.0, height: 72.0} = element(runtime, "camera")
    assert_frame(runtime, {255, 0, 0})
  end

  test "an image with no frame yet draws nothing, before and after its stream opens" do
    {runtime, _window_id} = start_runtime!()
    background = {32, 32, 32}

    # No stream and no resource of the id yet: the window's background shows through,
    # and the display reports the missing resource.
    image = capture(runtime)
    for point <- [{32, 24}, {2, 2}, {61, 45}], do: assert_pixel(image, point, background)

    assert {:ok, _events} = Hob.Runtime.drain_events(runtime)

    assert Enum.any?(
             Hob.Runtime.events(runtime),
             &match?(%{type: :missing_resource, id: "camera"}, &1)
           )

    {:ok, camera} =
      Hob.Runtime.stream_resource(runtime, "camera",
        format: :bgra,
        width: @width,
        height: @height
      )

    image = capture(runtime)
    for point <- [{32, 24}, {2, 2}, {61, 45}], do: assert_pixel(image, point, background)

    {:ok, seq} = Hob.Stream.push(camera, bgra({255, 0, 0}))
    assert :ok = Hob.Stream.await_presented(camera, seq)
    assert_frame(runtime, {255, 0, 0})
  end

  test "closing the stream takes its frame off the window and refuses frames" do
    {runtime, _window_id} = start_runtime!()

    {:ok, camera} =
      Hob.Runtime.stream_resource(runtime, "camera",
        format: :bgra,
        width: @width,
        height: @height
      )

    {:ok, seq} = Hob.Stream.push(camera, bgra({255, 0, 0}))
    assert :ok = Hob.Stream.await_presented(camera, seq)

    assert :ok = Hob.Stream.close(camera)
    assert {:error, :closed} = Hob.Stream.push(camera, bgra({0, 255, 0}))

    # A new stream of the id takes its place.
    {:ok, camera} =
      Hob.Runtime.stream_resource(runtime, "camera",
        format: :bgra,
        width: @width,
        height: @height
      )

    {:ok, seq} = Hob.Stream.push(camera, bgra({0, 0, 255}))
    assert :ok = Hob.Stream.await_presented(camera, seq)
    assert_frame(runtime, {0, 0, 255})
  end

  test "closed streams are let go of, so a long-lived owner can open and close many" do
    {runtime, _window_id} = start_runtime!()
    {:monitored_by, watchers} = Process.info(self(), :monitored_by)

    for round <- 1..20 do
      {:ok, stream} = Hob.Runtime.stream_resource(runtime, "clip-#{round}")
      {:ok, _replacement} = Hob.Runtime.stream_resource(runtime, "clip-#{round}")
      assert :ok = Hob.Stream.close(stream)
    end

    # Each replacement still watches its owner until closed; closing lets go of it.
    {:monitored_by, open} = Process.info(self(), :monitored_by)
    assert length(open) == length(watchers) + 20

    for round <- 1..20 do
      {:ok, stream} = Hob.Runtime.stream_resource(runtime, "clip-#{round}")
      assert :ok = Hob.Stream.close(stream)
      assert {:error, :closed} = Hob.Stream.push(stream, File.read!(@jpeg))
    end

    assert {:monitored_by, ^watchers} = Process.info(self(), :monitored_by)
  end

  test "the stream closes when its owner exits" do
    {runtime, _window_id} = start_runtime!()
    test = self()

    # Nothing shows "hidden": its frame stays on its way until the stream closes, which
    # its owner's exit, right after the push, does.
    spawn(fn ->
      {:ok, hidden} = Hob.Runtime.stream_resource(runtime, "hidden")
      {:ok, seq} = Hob.Stream.push(hidden, File.read!(@jpeg))
      send(test, {:hidden, hidden, seq})
    end)

    assert_receive {:hidden, hidden, seq}, 5_000
    assert {:error, :closed} = Hob.Stream.await_presented(hidden, seq)
    assert {:error, :closed} = Hob.Stream.push(hidden, File.read!(@jpeg))
  end

  test "streaming full-size frames at 30 fps doesn't grow memory" do
    {runtime, window_id} = start_runtime!(sized: true)
    {width, height} = {1280, 720}

    {:ok, camera} =
      Hob.Runtime.stream_resource(runtime, "camera", format: :bgra, width: width, height: height)

    frames =
      for value <- [40, 120, 200], do: :binary.copy(<<value, value, value, 255>>, width * height)

    # A camera's pace: a frame every 33 ms.
    stream = fn count ->
      for index <- 1..count do
        {:ok, seq} = Hob.Stream.push(camera, Enum.at(frames, rem(index, 3)))
        :ok = Hob.Stream.await_presented(camera, seq)
        Process.sleep(33)
      end
    end

    stream.(30)
    before = memory(runtime, window_id)
    stream.(150)
    later = memory(runtime, window_id)

    assert {:ok, %{presented: 180, dropped: 0}} = Hob.Stream.stats(camera)

    # 150 frames of 3.6 MB each, had they stayed, would be 550 MB (and their textures more).
    assert later.resident - before.resident < 64 * 1024 * 1024,
           "resident memory grew #{div(later.resident - before.resident, 1024 * 1024)} MB"

    assert later.binary - before.binary < 16 * 1024 * 1024
  end

  defp memory(runtime, window_id) do
    :erlang.garbage_collect()
    {:ok, %{resident_bytes: resident}} = Hob.Runtime.frame_times(runtime, window_id)
    %{resident: resident, binary: :erlang.memory(:binary)}
  end

  defp element(runtime, id),
    do: runtime |> Inspector.layout() |> Map.fetch!(:elements) |> Enum.find(&(&1[:id] == id))

  # The camera element's pixels: `{width, scale, rgba}`.
  defp capture(runtime) do
    %{png: png, width: width, height: height} =
      Inspector.screenshot(runtime, nil, target: "camera")

    {:ok, ^width, ^height, pixels} = Hob.Native.Backend.decode_image(png)
    {width, width / @width, pixels}
  end

  # The frame fills the camera element: its centre and corners are `rgb`.
  defp assert_frame(runtime, rgb) do
    image = capture(runtime)

    for point <- [{32, 24}, {2, 2}, {61, 45}],
        do: assert_pixel(image, point, rgb)
  end

  # The pixel at a point in the camera element (points).
  defp assert_pixel({width, scale, pixels}, {x, y}, {r, g, b}) do
    {px, py} = {trunc(x * scale), trunc(y * scale)}
    <<pr, pg, pb>> = binary_part(pixels, (py * width + px) * 4, 3)

    assert Enum.all?(Enum.zip([pr, pg, pb], [r, g, b]), fn {got, want} -> abs(got - want) <= 4 end),
           "expected #{inspect({r, g, b})} at #{inspect({x, y})}, got #{inspect({pr, pg, pb})}"
  end
end
