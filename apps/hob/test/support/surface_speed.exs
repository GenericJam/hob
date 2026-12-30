# How many frames a surface takes from Python, and what that costs. Linux only (/proc):
#
#     MIX_ENV=test mix run apps/hob/test/support/surface_speed.exs [python]
#
# Frames are taken by a function that does nothing, so the display's own work isn't in here.
# CPU is in percent of one core.

alias Hob.Surface
alias Hob.Surface.Program

python = List.first(System.argv()) || "python3"
script = Path.expand("programs/speed.py", __DIR__)
seconds = 5

# User and system time of a process, in seconds.
cpu = fn os_pid ->
  [_name, fields] = "/proc/#{os_pid}/stat" |> File.read!() |> String.split(") ", parts: 2)
  fields = String.split(fields)
  (String.to_integer(Enum.at(fields, 11)) + String.to_integer(Enum.at(fields, 12))) / 100
end

for {width, height} <- [{1280, 720}, {1920, 1080}, {3840, 2160}], fps <- [60, 0] do
  {:ok, surface} =
    Program.start_link(
      script: script,
      args: ["#{fps}"],
      python: python,
      label: "Speed",
      to: fn _data, _layout -> :ok end
    )

  Program.tell(surface, {:resize, Surface.geometry(width, height)})
  Process.sleep(1_000)

  now = fn ->
    %{frames: frames, os_pid: os_pid} = Program.info(surface)
    {frames, cpu.(System.pid()), cpu.(os_pid), System.monotonic_time(:millisecond)}
  end

  {frames, beam, program, started} = now.()

  binaries =
    for _ <- 1..(seconds * 100) do
      Process.sleep(10)
      :erlang.memory(:binary)
    end

  {frames_after, beam_after, program_after, ended} = now.()
  took = (ended - started) / 1_000
  rate = (frames_after - frames) / took

  IO.puts(
    "#{width}x#{height} asked #{if fps == 0, do: "all", else: fps}: " <>
      "#{Float.round(rate, 1)} frames/s, #{round(rate * width * height * 4 / 1_000_000)} MB/s, " <>
      "BEAM #{round((beam_after - beam) / took * 100)}%, " <>
      "Python #{round((program_after - program) / took * 100)}%, " <>
      "at most #{div(Enum.max(binaries), 1_000_000)} MB of binaries"
  )

  GenServer.stop(surface)
end
