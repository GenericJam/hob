defmodule Hob.Surface.ProgramTest do
  # Not async: it captures the log and measures the BEAM's memory.
  use ExUnit.Case, async: false
  use ExUnitProperties

  import ExUnit.CaptureLog
  import Hob.TestSupport.OSProcesses

  alias Hob.Surface
  alias Hob.Surface.{Program, Protocol, Reader}
  alias Hob.TestSupport.SurfaceGenerators, as: Gen

  @programs Path.expand("../../support/programs", __DIR__)
  @examples Application.app_dir(:hob, "priv/python/examples")
  @runner Application.app_dir(:hob, "priv/python/hob_surface.py")
  @python System.get_env("HOB_TEST_PYTHON", "python3")
  @red <<255, 0, 0, 255>>

  # Never run on Windows: they look at and signal the program from outside.
  @moduletag :unix
  @moduletag :python
  @moduletag :capture_log

  defp start(opts) do
    test = self()

    defaults = [
      label: "Test",
      python: @python,
      to: fn data, layout ->
        send(test, {:frame, data, layout})
        :ok
      end
    ]

    {:ok, surface} = defaults |> Keyword.merge(opts) |> Program.start_link()
    on_exit(fn -> stop(surface) end)
    surface
  end

  defp parrot(opts \\ []), do: start([script: Path.join(@programs, "parrot.py")] ++ opts)

  defp rogue(how, opts \\ []) do
    start(
      Keyword.merge(
        [program: @python, args: [Path.join(@programs, "rogue.py"), how], max_restarts: 0],
        opts
      )
    )
  end

  defp stop(surface) do
    if Process.alive?(surface), do: GenServer.stop(surface)
  catch
    :exit, _already_gone -> :ok
  end

  # Waits for an event for which `match` gives something, and forgets those before it.
  defp await(surface, match) do
    case Enum.find_value(Program.drain(surface), match) do
      nil ->
        assert_receive {:hob_surface, ^surface}, 20_000
        await(surface, match)

      found ->
        found
    end
  end

  defp await_running(surface),
    do: await(surface, &(&1 == {:status, :running})) && Program.info(surface).os_pid

  defp await_stopped(surface) do
    await(surface, fn
      {:status, {:stopped, reason}} -> reason
      _other -> nil
    end)
  end

  defp await_message(surface, fun) do
    await(surface, fn
      {:message, message} -> fun.(message)
      _other -> nil
    end)
  end

  # For a surface with another owner, or something it sends no event for.
  defp wait_until(surface, match),
    do: match.(Program.info(surface)) || (Process.sleep(10) && wait_until(surface, match))

  defp ask(surface, message), do: :ok = Program.send_message(surface, message)

  # Told to end before it hangs, it would simply end.
  defp hang(surface) do
    ask(surface, ["hang"])
    await_hanging(surface)
    Process.sleep(50)
  end

  # By asking again, because the messages about news go to the owner.
  defp await_hanging(surface) do
    unless {:message, "hanging"} in Program.drain(surface) do
      Process.sleep(10)
      await_hanging(surface)
    end
  end

  # The most memory in binaries while `fun` runs, over what there was before.
  defp binary_peak(fun) do
    :erlang.garbage_collect()
    before = :erlang.memory(:binary)
    test = self()

    watcher =
      spawn_link(fn ->
        watch = fn watch, most ->
          receive do
            :stop -> send(test, {:peak, most})
          after
            1 -> watch.(watch, max(most, :erlang.memory(:binary)))
          end
        end

        watch.(watch, 0)
      end)

    fun.()
    send(watcher, :stop)
    assert_receive {:peak, most}
    most - before
  end

  describe "frames and events" do
    test "frames have the surface's size and the right pixels, also after a resize" do
      surface = parrot()
      Program.tell(surface, {:resize, Surface.geometry(30, 20, 2.0)})

      assert_receive {:frame, data, [format: :rgba, width: 60, height: 40, stride: 240]}, 10_000
      assert data == :binary.copy(@red, 60 * 40)

      Program.tell(surface, {:resize, Surface.geometry(7, 5, 1.0)})
      assert_receive {:frame, data, [format: :rgba, width: 7, height: 5, stride: 28]}, 5_000
      assert data == :binary.copy(@red, 35)

      ask(surface, ["colour", 1, 2, 3, 4])
      assert_receive {:frame, data, _layout}, 5_000
      assert data == :binary.copy(<<1, 2, 3, 4>>, 35)
      assert Program.info(surface).frames == 3
    end

    test "nothing is drawn without a size or out of sight" do
      surface = parrot()
      await_running(surface)
      ask(surface, ["echo", 1])
      await_message(surface, &(&1 == 1))
      # A draw asked for by mistake comes after that answer, and before the next.
      ask(surface, ["echo", 1.5])
      await_message(surface, &(&1 == 1.5))
      refute_received {:frame, _data, _layout}

      Program.tell(surface, {:visible, false})
      Program.tell(surface, {:resize, Surface.geometry(2, 2)})
      ask(surface, ["echo", 2])
      await_message(surface, &(&1 == 2))
      refute_received {:frame, _data, _layout}

      Program.tell(surface, {:visible, true})
      assert_receive {:frame, _data, _layout}, 5_000
    end

    test "input reaches the program, in the picture's pixels, and keys only with the focus" do
      surface = parrot()
      Program.tell(surface, {:resize, Surface.geometry(10, 10, 2.0)})
      Program.tell(surface, {:theme, :dark})
      await_running(surface)
      assert await_message(surface, &(&1["type"] == "theme" && &1["theme"])) == "dark"

      Program.tell(surface, {:key, %{phase: :down, key: "lost"}})
      Program.tell(surface, {:pointer, %{phase: :down, x: 3, y: 4.5, button: :left}})

      assert %{"x" => 6.0, "y" => 9.0, "button" => "left", "phase" => "down", "modifiers" => []} =
               await_message(surface, &(&1["type"] in ["key", "pointer"] && &1))

      Program.tell(surface, {:focus, true})
      Program.tell(surface, {:key, %{phase: :down, key: "a", text: "A", modifiers: [:shift]}})

      assert %{"key" => "a", "text" => "A", "modifiers" => ["shift"], "repeat" => false} =
               await_message(surface, &(&1["type"] == "key" && &1))

      Program.tell(surface, {:wheel, %{x: 1, y: 1, dx: 0, dy: -30}})
      assert await_message(surface, &(&1["type"] == "wheel" && &1["dy"])) == -30
    end

    test "a slow display gets the latest picture, and the program isn't held up" do
      test = self()

      surface =
        parrot(
          to: fn data, _layout ->
            Process.sleep(100)
            send(test, {:shown, :binary.first(data)})
          end
        )

      await_running(surface)
      ask(surface, ["burst", 200])
      ask(surface, ["echo", "done"])
      await_message(surface, &(&1 == "done"))
      assert_receive {:shown, 200}, 5_000
      assert Program.info(surface).frames < 20
    end

    test "a display that hangs is given one picture, and the rest stays out of the BEAM" do
      test = self()

      surface =
        start(
          script: Path.join(@programs, "speed.py"),
          args: ["0"],
          to: fn _data, _layout ->
            send(test, {:showing, self()})
            receive do: (:shown -> :ok)
          end
        )

      peak =
        binary_peak(fn ->
          Program.tell(surface, {:resize, Surface.geometry(1000, 1000)})
          assert_receive {:showing, painter}, 10_000
          Process.sleep(500)
          assert Process.info(painter, :message_queue_len) == {:message_queue_len, 0}
          send(painter, :shown)
          assert_receive {:showing, ^painter}, 5_000
          assert Program.info(surface).frames == 1
        end)

      # Four bytes a pixel; one picture shown, one arriving in pieces and those joined.
      assert peak < 4 * 4_000_000
    end

    test "a frame the display refuses is counted, and the next one is still asked for" do
      surface = parrot(to: fn _data, _layout -> {:error, :closed} end)
      await_running(surface)
      ask(surface, ["finish"])
      assert await_stopped(surface) == :finished
      assert %{frames: 2, frames_refused: 2} = Program.info(surface)
    end
  end

  test "a surface whose display function fails ends with it, and so does the program" do
    Process.flag(:trap_exit, true)
    surface = parrot(to: fn _data, _layout -> exit(:display_gone) end)
    os_pid = await_running(surface)
    Program.tell(surface, {:resize, Surface.geometry(2, 2)})
    assert_receive {:EXIT, ^surface, :display_gone}, 5_000
    assert_ends(os_pid)
  end

  describe "messages and words" do
    property "what the app sends comes back from Python as it was" do
      surface = parrot()
      await_running(surface)

      check all(message <- Gen.json()) do
        ask(surface, ["echo", [message]])
        assert [^message] = await_message(surface, &(is_list(&1) && &1))
      end
    end

    test "a surface has a label and a state from the start, in every state" do
      surface = parrot(label: "Before")
      assert Program.describe(surface) == %{label: "Before", state: "Starting."}
      await_running(surface)
      assert Program.describe(surface) == %{label: "Parrot", state: "red"}

      ask(surface, ["colour", 0, 0, 0, 0])
      assert await(surface, &(elem(&1, 0) == :describe && elem(&1, 1).state)) == "another colour"

      ask(surface, ["finish"])
      assert await_stopped(surface) == :finished
      assert Program.describe(surface).state == "Finished. another colour"
      assert Program.send_message(surface, 1) == {:error, :not_running}
    end

    test "the owner hears once, and what it doesn't read is bounded" do
      surface = rogue("chatty")
      assert_receive {:hob_surface, ^surface}, 5_000
      assert wait_until(surface, &(&1.messages_dropped > 1_500))
      refute_received {:hob_surface, ^surface}
      assert Enum.count(Program.drain(surface)) == 1_000
    end

    test "a message that is too long, or one too many, is said to be" do
      surface = parrot(max_message_bytes: 1_000)
      await_running(surface)
      assert Program.send_message(surface, String.duplicate("x", 999)) == {:error, :too_long}

      ask(surface, ["sleep", 1])
      results = for _ <- 1..10, do: Program.send_message(surface, String.duplicate("x", 900))
      assert Enum.uniq(results) == [:ok, {:error, :busy}]
    end

    test "an error the program reports reaches the owner and the log" do
      surface = parrot()
      await_running(surface)

      log =
        capture_log(fn ->
          ask(surface, ["error", "no data"])
          assert await(surface, &(elem(&1, 0) == :error && elem(&1, 1))) == "no data"
        end)

      assert log =~ "[parrot.py] no data"
    end
  end

  test "options that can't work are refused at once" do
    good = [program: "true", label: "Test", to: fn _data, _layout -> :ok end]

    for wrong <- [
          [timeout: -1],
          [timeout: 1.5],
          [start_timeout: 0],
          [close_timeout: :infinity],
          [close_timeout: 2 ** 32],
          [max_restarts: -1],
          [max_frame_bytes: 0],
          [max_message_bytes: -1],
          [args: "nope"],
          [args: ["a\0b"]],
          [args: [1]],
          [env: [{"A", nil}]],
          [env: %{"A" => "b"}],
          [cd: 1],
          [python: :python3],
          [program: ~c"true"],
          [owner: :me],
          [label: " "],
          [to: nil],
          [script: "a.py"],
          [colour: :red]
        ] do
      assert_raise ArgumentError, fn -> Program.start_link(Keyword.merge(good, wrong)) end
    end
  end

  test "the program doesn't find children it never started" do
    surface = parrot()
    await_running(surface)
    ask(surface, ["children"])
    assert await_message(surface, & &1) == "none"
  end

  describe "a program that ends" do
    test "killed by a signal, it starts again and the last picture stays" do
      surface = parrot()
      Program.tell(surface, {:resize, Surface.geometry(2, 2)})
      first = await_running(surface)
      assert_receive {:frame, _data, _layout}, 5_000

      signal(first, "KILL")

      assert await(surface, &(elem(&1, 0) == :status && elem(&1, 1))) ==
               {:restarting, {:signal, 9}}

      assert Program.describe(surface) == %{label: "Parrot", state: "Starting again. red"}
      refute_received {:frame, _data, _layout}

      second = await_running(surface)
      assert second != first
      # It was told the size again.
      assert_receive {:frame, _data, [format: :rgba, width: 2, height: 2, stride: 8]}, 5_000
      assert Program.info(surface).restarts == 1
    end

    test "it isn't started again for ever" do
      surface = parrot(max_restarts: 2)

      for _ <- 1..3 do
        surface |> await_running() |> signal("KILL")
      end

      assert await_stopped(surface) == {:signal, 9}
      assert %{restarts: 2, status: {:stopped, _}, os_pid: nil} = Program.info(surface)
    end

    test "with an exception, which is in the log without the lines of the runner" do
      surface = parrot(max_restarts: 0)
      await_running(surface)

      log =
        capture_log(fn ->
          ask(surface, ["raise", "what a day"])
          assert await_stopped(surface) == {:exit, 1}
          Process.sleep(100)
        end)

      assert log =~ "[parrot.py] RuntimeError: what a day"
      assert log =~ "parrot.py\", line"
      refute log =~ "runpy"
    end

    test "after its last picture, with status 0: that isn't a crash" do
      surface = parrot()
      await_running(surface)
      ask(surface, ["finish"])
      assert await_stopped(surface) == :finished
      # It ended at once after showing two; neither is lost.
      assert_receive {:frame, <<7, _::binary>>, _layout}
      assert_receive {:frame, <<8, _::binary>>, _layout}
      assert Program.info(surface).restarts == 0
    end

    test "isn't taken for crashed when there is something to tell it while it ends" do
      test = self()

      surface =
        rogue("goodbye",
          to: fn _data, _layout ->
            Process.sleep(200)
            send(test, :shown)
          end
        )

      # It would end with status 3 if it were told that the picture is shown.
      assert_receive :shown, 10_000
      assert await_stopped(surface) == :finished
    end

    test "keeps its status and its last words when it is written to as it ends" do
      for {status, reason} <- [{0, :finished}, {4, {:exit, 4}}], _ <- 1..5 do
        surface = rogue("exits#{status}")
        await_running(surface)
        assert await_message(surface, & &1) == "the last"
        assert await_stopped(surface) == reason
      end
    end

    @tag :tmp_dir
    test "keeps its status also with a PATH of its own that has no system directories", %{
      tmp_dir: tmp
    } do
      tmp = own_tmp_dir(tmp)

      log =
        capture_log(fn ->
          surface = rogue("exits4", env: [{"PATH", "/nowhere"}])
          assert await_stopped(surface) == {:exit, 4}
        end)

      refute log =~ "not found"
      assert Enum.filter(File.ls!(tmp), &String.starts_with?(&1, "hob-surface-")) == []
    end

    @tag :tmp_dir
    test "starts though its guard is slow, as after a computer has stood still", %{tmp_dir: tmp} do
      with_mkfifo(tmp, "sleep 6")
      assert parrot(max_restarts: 0) |> await_running()
    end

    @tag :tmp_dir
    test "says so when its guard doesn't answer, and leaves nothing behind", %{tmp_dir: tmp} do
      with_mkfifo(tmp, "sleep 1")
      tmp = own_tmp_dir(tmp)
      Process.flag(:trap_exit, true)
      limits = %{max_frame_bytes: 1_000, max_message_bytes: 1_000}
      reader = Reader.start_link(["true"], [guard_timeout: 100], limits)
      assert_receive {^reader, {:not_started, :guard_timeout}}
      assert_receive {:EXIT, ^reader, :normal}

      # The guard finds its input ended, once it gets there.
      Process.sleep(1_500)
      assert Enum.filter(File.ls!(tmp), &String.starts_with?(&1, "hob-surface-")) == []
    end

    test "is started again when its guard didn't answer" do
      surface = parrot()

      log =
        capture_log(fn ->
          %{reader: reader} = :sys.get_state(surface)
          send(surface, {reader, {:not_started, :guard_timeout}})

          assert await(surface, &(elem(&1, 0) == :status && elem(&1, 1))) ==
                   {:restarting, {:not_started, :guard_timeout}}

          await_running(surface)
        end)

      assert log =~ "the shell that guards it didn't answer. Starting it again"
      assert Program.info(surface).restarts == 1
    end

    @tag :tmp_dir
    test "isn't started again for ever when no guard answers, however far apart that is", %{
      tmp_dir: tmp
    } do
      with_mkfifo(tmp, "sleep 5")
      surface = parrot(max_restarts: 2)

      for _ <- 1..2 do
        no_answer(surface)
        assert await(surface, &(&1 == {:status, :starting}))
        # More than a minute goes by: none of the runs before are recent.
        :sys.replace_state(
          surface,
          &%{&1 | ended_at: Enum.map(&1.ended_at, fn at -> at - 61_000 end)}
        )
      end

      no_answer(surface)
      assert await_stopped(surface) == {:not_started, :guard_timeout}
      assert Program.info(surface).restarts == 2
    end

    @tag :tmp_dir
    test "counts guards that didn't answer from the start when one has", %{tmp_dir: tmp} do
      with_mkfifo(tmp, "sleep 5")
      surface = parrot(max_restarts: 1)
      no_answer(surface)
      assert await(surface, &(&1 == {:status, :starting}))
      :sys.replace_state(surface, &%{&1 | ended_at: []})

      send(surface, {:sys.get_state(surface).reader, {:started, nil}})
      no_answer(surface)
      assert await(surface, &(&1 == {:status, :starting}))
    end

    @tag :tmp_dir
    test "blames the guard when that is what took longer than :start_timeout", %{tmp_dir: tmp} do
      with_mkfifo(tmp, "sleep 5")

      log =
        capture_log(fn ->
          surface = parrot(start_timeout: 200, max_restarts: 1)
          assert await_stopped(surface) == {:not_started, :guard_timeout}
          assert %{restarts: 1} = Program.info(surface)
          assert :sys.get_state(surface).unanswered == 2
        end)

      assert log =~ "the shell that guards it didn't answer"
      refute log =~ "say hello"
    end

    defp no_answer(surface),
      do: send(surface, {:sys.get_state(surface).reader, {:not_started, :guard_timeout}})

    # Guards take `mkfifo` from the PATH. This one does `first` before what it should.
    defp with_mkfifo(tmp, first) do
      path = System.get_env("PATH")
      dir = Path.join(tmp, "bin")
      File.mkdir!(dir)
      on_exit(fn -> System.put_env("PATH", path) end)

      script = "#!/bin/sh\n#{first}\nexec #{System.find_executable("mkfifo")} \"$@\"\n"
      File.write!(Path.join(dir, "mkfifo"), script)
      File.chmod!(Path.join(dir, "mkfifo"), 0o755)
      System.put_env("PATH", dir <> ":" <> path)
    end

    # Where no guard of an earlier test is still ending.
    defp own_tmp_dir(tmp) do
      dir = Path.join(tmp, "own")
      File.mkdir!(dir)
      restore_tmp_dir()
      System.put_env("TMPDIR", dir)
      dir
    end

    defp restore_tmp_dir do
      before = System.get_env("TMPDIR")

      on_exit(fn ->
        if before, do: System.put_env("TMPDIR", before), else: System.delete_env("TMPDIR")
      end)
    end

    test "starts in another directory with a relative TMPDIR too" do
      restore_tmp_dir()
      System.put_env("TMPDIR", "_build")
      assert parrot(cd: @programs, max_restarts: 0) |> await_running()
    end

    test "has been killed when it says bye and then stays" do
      log =
        capture_log(fn ->
          surface = rogue("lingers", close_timeout: 200, max_restarts: 3)
          os_pid = await_running(surface)
          assert await_stopped(surface) == :not_ended
          assert_ends(os_pid)
          assert Program.describe(surface).state =~ "Finished"
        end)

      assert log =~ "had to be killed"
    end

    test "before it could start" do
      log =
        capture_log(fn ->
          surface = start(script: "/nowhere/plot.py", max_restarts: 0)
          assert await_stopped(surface) == {:exit, 1}
          Process.sleep(100)
          surface = start(program: "/nowhere/plot")
          assert await_stopped(surface) == {:not_started, {:not_found, "/nowhere/plot"}}
        end)

      assert log =~ "[plot.py] FileNotFoundError"
    end
  end

  describe "standard error" do
    test "goes to the log, and so does what the script prints" do
      surface = parrot()
      await_running(surface)

      log =
        capture_log(fn ->
          ask(surface, ["print", "to out", "to err"])
          ask(surface, ["echo", 1])
          await_message(surface, &(&1 == 1))
          Process.sleep(100)
        end)

      assert log =~ "[parrot.py] to out"
      assert log =~ "[parrot.py] to err"
    end

    test "is sent as packets where the runner is told to, as on Windows" do
      script = Path.join(@programs, "parrot.py")
      args = ["-B", "-u", @runner, "--send-stderr", script]

      log =
        capture_log(fn ->
          surface = start(program: @python, args: args, max_restarts: 0)
          await_running(surface)
          ask(surface, ["print", "to out", "to err"])
          ask(surface, ["raise", "what a day"])
          assert await_stopped(surface) == {:exit, 1}
        end)

      for text <- ["to out", "to err", "RuntimeError: what a day"], do: assert(log =~ text)
    end

    test "that the runner sends is left out when there is too much, and the program goes on" do
      args = ["-u", @runner, "--send-stderr", Path.join(@programs, "noisy.py")]

      log =
        capture_log(fn ->
          peak =
            binary_peak(fn ->
              surface = start(program: @python, args: args, max_restarts: 0)
              assert await_stopped(surface) == :finished
            end)

          assert peak < 20_000_000
        end)

      assert log =~ "yyy"
      assert log =~ "bytes left out here"
    end

    test "in more packets than can be read is refused, and costs little memory" do
      peak =
        binary_peak(fn ->
          surface = rogue("tiny", max_frame_bytes: 1_000_000)
          await_running(surface)
          assert await_stopped(surface) == {:refused, :too_much_at_once}
        end)

      assert peak < 40_000_000
    end

    test "can't write anything into the log but its lines" do
      surface = parrot()
      await_running(surface)
      text = "a\e[31mb\tc\nd \u009B é"

      log =
        capture_log([colors: [enabled: false]], fn ->
          ask(surface, ["error", text])
          ask(surface, ["print", "", text])
          ask(surface, ["echo", 1])
          await_message(surface, &(&1 == 1))
          Process.sleep(100)
        end)

      assert log =~ "[error] [parrot.py] a\\x1B[31mb\tc\\x0Ad \\x9B é"
      assert log =~ "[info] [parrot.py] a\\x1B[31mb\tc\n"
      assert log =~ "[info] [parrot.py] d \\x9B é"
      refute log =~ "\e"
    end

    test "without end costs neither the log nor the memory much" do
      log =
        capture_log(fn ->
          peak =
            binary_peak(fn ->
              surface = rogue("stderr")
              await_running(surface)
              Process.sleep(1_000)
              assert Program.info(surface).status == :running
              stop(surface)
            end)

          assert peak < 20_000_000
        end)

      assert log |> String.split("[info]") |> Enum.count() < 500
    end
  end

  describe "a program that misbehaves" do
    for {how, reason} <- [
          {"garbage", :not_a_packet},
          {"early", :frame_not_asked_for},
          {"frames", :frame_not_asked_for},
          {"messages", :too_much_at_once},
          {"long", {:too_long, 5, 2 ** 31}},
          {"deaf", :done_out_of_turn}
        ] do
      test "is killed for #{how}, and costs little memory" do
        reason = unquote(Macro.escape(reason))

        peak =
          binary_peak(fn ->
            surface = rogue(unquote(how))
            assert await_stopped(surface) == {:refused, reason}
            # The surface is as good as new.
            assert %{status: {:stopped, _}} = Program.info(surface)
          end)

        assert peak < 20_000_000
      end
    end

    test "is told apart when it speaks another version" do
      surface = rogue("version", max_restarts: 3)
      assert await_stopped(surface) == {:unsupported_versions, [7, 8]}
    end

    test "is noticed when it hangs, even with the interpreter's lock" do
      surface = parrot(timeout: 500, max_restarts: 0)
      os_pid = await_running(surface)
      ask(surface, ["hang"])
      assert await_stopped(surface) == :hung
      assert_ends(os_pid)
    end

    test "is noticed when it hangs with nothing asked of it, in the middle of a frame" do
      surface = rogue("partial", timeout: 500)
      os_pid = await_running(surface)
      assert await_stopped(surface) == :hung
      assert_ends(os_pid)
    end

    test "is noticed when it never says hello" do
      surface = rogue("silent", start_timeout: 2_000)
      os_pid = wait_until(surface, & &1.os_pid)
      assert await_stopped(surface) == :no_hello
      assert_ends(os_pid)
    end

    test "but not for the time in which the whole computer stood still" do
      surface = parrot(timeout: 1_000, max_restarts: 0)
      os_pid = await_running(surface)
      signal(-os_pid, "STOP")
      ask(surface, ["echo", 1])
      :sys.get_state(surface)

      # The clock goes on. Then the surface runs again a little before its program does.
      :sys.suspend(surface)
      Process.sleep(1_500)
      :sys.resume(surface)
      Process.sleep(200)
      signal(-os_pid, "CONT")
      await_message(surface, &(&1 == 1))
      assert Program.info(surface).status == :running
    end

    test "but not for being busy a while" do
      surface = parrot(timeout: 1_000, max_restarts: 0)
      await_running(surface)
      ask(surface, ["sleep", 0.7])
      ask(surface, ["echo", 1])
      await_message(surface, &(&1 == 1))
      # And several checks later.
      Process.sleep(1_500)
      assert Program.info(surface).status == :running
    end
  end

  describe "the end of the window" do
    @tag :tmp_dir
    test "doesn't wait for a program that hasn't started", %{tmp_dir: tmp} do
      with_mkfifo(tmp, "sleep 3")
      surface = parrot(close_timeout: 20_000)
      :sys.get_state(surface)
      {took, :ok} = :timer.tc(fn -> GenServer.stop(surface) end, :millisecond)
      assert took < 2_000
    end

    test "ends the program and what it started, asking first" do
      surface = parrot()
      await_running(surface)
      ask(surface, ["child"])
      %{"child" => child, "self" => os_pid} = await_message(surface, &(&1["child"] && &1))
      assert alive?(child)

      GenServer.stop(surface)
      assert_ends(os_pid)
      assert_ends(child)
    end

    test "ends a program that hangs, also when the window crashes" do
      test = self()

      owner =
        spawn(fn ->
          {:ok, surface} =
            Program.start_link(
              script: Path.join(@programs, "parrot.py"),
              python: @python,
              label: "Test",
              close_timeout: 200,
              to: fn _data, _layout -> :ok end
            )

          assert_receive {:hob_surface, ^surface}, 5_000
          send(test, {:surface, surface})
          Process.sleep(:infinity)
        end)

      assert_receive {:surface, surface}, 5_000
      os_pid = wait_until(surface, &(&1.status == :running && &1.os_pid))
      hang(surface)
      monitor = Process.monitor(surface)
      Process.exit(owner, :kill)
      assert_ends(os_pid)
      assert_receive {:DOWN, ^monitor, :process, ^surface, :killed}, 5_000
    end

    test "ends a program that hangs when the surface is stopped" do
      surface = parrot(close_timeout: 200)
      os_pid = await_running(surface)
      hang(surface)
      GenServer.stop(surface)
      assert_ends(os_pid)
    end

    test "ends a program that hangs when the window ends normally, as starter or as owner" do
      for as <- [:starter, :owner] do
        test = self()

        window =
          spawn(fn ->
            if as == :starter, do: send(test, {:surface, parrot_of(self())})
            receive do: (:close -> :ok)
          end)

        if as == :owner, do: send(test, {:surface, parrot_of(window)})
        assert_receive {:surface, surface}, 5_000
        os_pid = wait_until(surface, &(&1.status == :running && &1.os_pid))
        hang(surface)
        monitor = Process.monitor(surface)
        send(window, :close)
        assert_receive {:DOWN, ^monitor, :process, ^surface, :normal}, 5_000
        assert_ends(os_pid)
      end
    end

    defp parrot_of(owner) do
      {:ok, surface} =
        Program.start_link(
          script: Path.join(@programs, "parrot.py"),
          python: @python,
          label: "Test",
          owner: owner,
          close_timeout: 200,
          to: fn _data, _layout -> :ok end
        )

      surface
    end

    test "ends it when the surface itself is killed" do
      surface = parrot()
      Process.unlink(surface)
      os_pid = await_running(surface)
      hang(surface)
      Process.exit(surface, :kill)
      assert_ends(os_pid)
    end

    test "ends a script that doesn't look, without any help from a guard" do
      args = [@runner, Path.join(@programs, "stubborn.py")]
      python = System.find_executable(@python)
      port = Port.open({:spawn_executable, python}, [:binary, args: args])
      assert_receive {^port, {:data, "HBS1" <> _hello}}, 10_000
      Port.command(port, Protocol.hello(%{max_frame_bytes: 1, max_message_bytes: 1}))
      {:os_pid, os_pid} = Port.info(port, :os_pid)
      Process.sleep(200)
      assert alive?(os_pid)

      Port.close(port)
      assert_ends(os_pid)
    end

    test "ends it when the BEAM is killed, though it hangs" do
      code = """
      {:ok, surface} = Hob.Surface.Program.start_link(
        script: #{inspect(Path.join(@programs, "parrot.py"))}, python: #{inspect(@python)},
        label: "Test", to: fn _, _ -> :ok end)
      running = fn running ->
        info = Hob.Surface.Program.info(surface)
        if info.status == :running, do: info.os_pid, else: Process.sleep(20) && running.(running)
      end
      os_pid = running.(running)
      :ok = Hob.Surface.Program.send_message(surface, ["child"])
      Process.sleep(300)
      [child] = for {:message, %{"child" => child}} <- Hob.Surface.Program.drain(surface), do: child
      :ok = Hob.Surface.Program.send_message(surface, ["hang"])
      Process.sleep(300)
      true = {:message, "hanging"} in Hob.Surface.Program.drain(surface)
      IO.puts("\#{System.pid()} \#{os_pid} \#{child}")
      Process.sleep(:infinity)
      """

      args = ["-pa", Path.dirname(to_string(:code.which(Program))), "-e", code]

      port =
        Port.open({:spawn_executable, System.find_executable("elixir")}, [
          :binary,
          :stderr_to_stdout,
          line: 200,
          args: args
        ])

      assert_receive {^port, {:data, {:eol, line}}}, 20_000
      [beam, os_pid, child] = String.split(line)
      assert alive?(os_pid) and alive?(child)

      signal(beam, "KILL")
      assert_ends(os_pid)
      assert_ends(child)
    end
  end

  describe "the examples" do
    test "the test picture moves, and shows the pointer" do
      surface = start(script: Path.join(@examples, "test_picture.py"))
      Program.tell(surface, {:resize, Surface.geometry(70, 4)})
      assert_receive {:frame, first, [format: :rgba, width: 70, height: 4, stride: 280]}, 5_000
      assert_receive {:frame, second, _layout}, 5_000
      assert first != second

      Program.tell(surface, {:pointer, %{phase: :move, x: 5, y: 2}})
      white = :binary.copy("\xFF", 280)

      assert_white = fn assert_white ->
        assert_receive {:frame, data, _layout}, 5_000
        binary_part(data, 560, 280) == white or assert_white.(assert_white)
      end

      assert assert_white.(assert_white)
    end

    @tag :matplotlib
    @tag timeout: 120_000
    test "the plot is drawn at the surface's size, scale and theme, and says what it shows" do
      surface = start(script: Path.join(@examples, "live_plot.py"))
      Program.tell(surface, {:resize, Surface.geometry(333, 111, 1.5)})
      await_running(surface)
      for value <- [1, 5, 3.5], do: ask(surface, value)

      assert await(surface, fn
               {:describe, %{state: "3 values" <> _ = state}} -> state
               _other -> nil
             end) == "3 values, the last 3.5, the highest 5"

      assert_receive {:frame, data, [format: :rgba, width: 500, height: 167, stride: 2000]},
                     20_000

      assert binary_part(data, 0, 4) == <<255, 255, 255, 255>>

      Program.tell(surface, {:theme, :dark})

      dark = fn dark ->
        assert_receive {:frame, data, _layout}, 20_000
        binary_part(data, 0, 4) == <<0, 0, 0, 255>> or dark.(dark)
      end

      assert dark.(dark)
    end

    @tag :matplotlib
    test "numpy arrays are shown as pictures" do
      script = Path.join(@programs, "arrays.py")
      start(script: script)

      for expected <- [
            {2, 1, <<0, 0, 0, 255, 9, 9, 9, 255>>},
            {1, 2, <<1, 2, 3, 255, 4, 5, 6, 255>>},
            {1, 1, <<255, 128, 0, 0>>},
            {2, 2, :binary.copy(<<7>>, 16)}
          ] do
        {width, height, pixels} = expected
        assert_receive {:frame, data, layout}, 20_000
        assert {layout[:width], layout[:height], data} == {width, height, pixels}
      end
    end
  end
end
