defmodule Hob.Window.ServerTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  import Hob.Menu, only: [item: 3, submenu: 2]

  alias Hob.Element
  alias Hob.Event.Tag
  alias Hob.Menu
  alias Hob.Socket
  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Minimal
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.Windows

  @moduletag :capture_log
  @secret "SECRET-ASSIGN"

  defmodule Titled do
    use Hob.Window

    @impl Hob.Window
    def render(%{typo?: true} = assigns), do: ~HOB(<text>{@titel}</text>)
    def render(assigns), do: ~HOB(<text>{@title}</text>)

    @impl Hob.Window
    def handle_info({:change, :typo?, value}, socket),
      do: {:noreply, Socket.assign(socket, :typo?, value)}
  end

  # `@tag :production` for what may not be in a production log. What is said elsewhere, and that it
  # is, is in Hob.WindowTest.
  setup context do
    start_supervised!({Fake, subscriber: self()})
    production = if context[:production], do: [dev_warnings: false], else: []
    options = [native: Fake, session: %{user: :alice}] ++ production
    %{windows: start_supervised!({Windows, options})}
  end

  describe "opening" do
    test "without mount/3 the arguments become the assigns", %{windows: windows} do
      {id, _pid} = open(windows, Minimal, %{label: "ready"})

      assert_received {:hob_fake, :open, ^id, %{tree: {:minimal, %{label: "ready"}}}, 0}
    end

    test "mount/3 runs in the window's own process, with the session", %{windows: windows} do
      mount = fn session, socket ->
        {:ok, Socket.assign(socket, pid: self(), session: session)}
      end

      {id, pid} = open(windows, Scripted, %{mount: mount})
      assert_received {:hob_fake, :open, ^id, %{tree: %{pid: ^pid, session: %{user: :alice}}}, 0}
    end
  end

  describe "a tree of elements" do
    test "goes to the native side as plain maps", %{windows: windows} do
      {id, _pid} = open(windows, Scripted, %{render: &elements/1, ids: ["a", "b"]})

      assert_received {:hob_fake, :open, ^id, %{tree: %{type: :div, children: [a, _b]}}, 0}
      assert %{type: :button, attrs: %{id: "a", "phx-click": click}} = a
      assert Tag.decode(click) == {:click, {:pick, "a"}}
    end

    test "with a mistake in it counts as a render/1 that raised", %{windows: windows} do
      {id, _pid} = open(windows, Scripted, %{render: &elements/1, ids: ["a"]})

      log =
        capture_log(fn ->
          Fake.push(id, {:change, :ids, ["a", "a"]})
          assert_receive {:hob_fake, :update, ^id, %{tree: %{children: [_only]}}, 1}
        end)

      assert log =~ "render/1, menus/1 or shortcuts/1 failed"
      assert assigns(windows).ids == ["a"]
    end

    test "that waits for an event no window gets is refused by name", %{windows: windows} do
      render = fn _assigns -> %Element{type: :div, attrs: ["phx-scroll": @secret]} end

      assert {:error, {%Hob.Element.RefusedError{message: message}, _stacktrace}} =
               Windows.open(windows, :main, Scripted, %{render: render})

      assert message =~ "phx-scroll on a div"
      refute message =~ @secret
    end

    @tag :production
    test "reads @title from the assigns, and the log names one that isn't there",
         %{windows: windows} do
      {id, _pid} = open(windows, Titled, %{title: @secret})
      assert_received {:hob_fake, :open, ^id, %{tree: %{children: [@secret]}}, 0}

      log =
        capture_log(fn ->
          Fake.push(id, {:change, :typo?, true})
          assert_receive {:hob_fake, :update, ^id, _frame, 1}
        end)

      assert log =~ "render/1, menus/1 or shortcuts/1 failed"
      assert log =~ "@titel"
      assert log =~ "Did you mean @title?"
      refute log =~ @secret
    end

    defp elements(%{ids: ids}) do
      children =
        for id <- ids, do: %Element{type: :button, attrs: [id: id, on_click: {:pick, id}]}

      %Element{type: :div, children: children}
    end
  end

  describe "events" do
    test "everything drained is handled before one tree is sent", %{windows: windows} do
      {id, pid} = open(windows, Scripted, %{count: 0})
      blocked(id, pid)
      Fake.click(id, &count/1)
      Fake.push(id, {:change, :text, "ab"})
      Fake.click(id, &count/1)
      send(pid, :go)

      assert_receive {:hob_fake, :update, ^id, %{tree: %{count: 2, text: "ab"}}, 4}
      refute_received {:hob_fake, :update, ^id, _frame, _drained}
    end

    test "one that arrives during a drain is handled after it", %{windows: windows} do
      {id, _pid} = open(windows, Scripted)
      Fake.inject_on_next_drain(id, [{:change, :text, "during"}])
      Fake.push(id, {:change, :text, "before"})

      assert_receive {:hob_fake, :update, ^id, %{tree: %{text: "before"}}, 1}
      assert_receive {:hob_fake, :update, ^id, %{tree: %{text: "during"}}, 2}
    end

    test "a click arrives with the keys held", %{windows: windows} do
      {id, _pid} = open(windows, Scripted)
      Fake.click(id, :info)
      assert_receive {:hob_fake, :update, ^id, %{tree: %{info: %{modifiers: []}}}, 1}
      Fake.click(id, :info, [:shift])
      assert_receive {:hob_fake, :update, ^id, %{tree: %{info: %{modifiers: [:shift]}}}, 2}
    end

    test "a new UI scale is answered with the tree, also one that nobody handles",
         %{windows: windows} do
      {id, pid} = open(windows, Minimal, %{label: "ready"})

      log =
        capture_log(fn ->
          Fake.scale(id, 1.5)
          assert_receive {:hob_fake, :update, ^id, %{tree: {:minimal, %{label: "ready"}}}, 1}
        end)

      refute log =~ "ui_scale"
      assert Process.alive?(pid)
    end

    test "an unchanged tree is not sent again", %{windows: windows} do
      {id, pid} = open(windows, Scripted, %{size: 1})
      Fake.click(id, & &1)
      send(pid, {:run, & &1})
      assert assigns(windows).size == 1
      refute_received {:hob_fake, :update, ^id, _frame, _drained}

      # 1 == 1.0, but they are drawn differently.
      Fake.click(id, &Socket.assign(&1, :size, 1.0))
      assert_receive {:hob_fake, :update, ^id, %{tree: %{size: 1.0}}, 2}
    end

    test "an edit is answered with a tree even if nothing changed", %{windows: windows} do
      {id, _pid} = open(windows, Scripted, %{text: "12"})
      Fake.push(id, {:change, :text, "12"})
      assert_receive {:hob_fake, :update, ^id, %{tree: %{text: "12"}}, 1}

      # Also when the handler has no clause for it.
      Fake.push(id, {:change, :unknown, "x"})
      assert_receive {:hob_fake, :update, ^id, %{tree: %{text: "12"}}, 2}
    end

    # On a Mac the app menu comes first.
    defp save(menus) do
      menus |> Enum.flat_map(& &1.items) |> Enum.find(&(&1[:tag] == :save))
    end

    test "a change of the menus alone is sent", %{windows: windows} do
      menus = &[{"File", [Menu.item("Save", :save, disabled: not &1.dirty)]}]
      render = fn _assigns -> :same end
      {id, _pid} = open(windows, Scripted, %{menus: menus, render: render, dirty: false})
      Fake.push(id, {:change, :dirty, true})
      assert_receive {:hob_fake, :update, ^id, %{tree: :same, menus: menus}, 1}
      assert %{disabled: false} = save(menus)
    end

    test "a tree the native side refused is sent again by itself, or a newer one", %{
      windows: windows
    } do
      {id, _pid} = open(windows, Scripted, %{count: 0})
      Fake.fail(id, :update, :busy)

      log =
        capture_log(fn ->
          for _click <- 1..3, do: Fake.click(id, &count/1)
          await_drained(windows, id)
          Fake.heal(id, :update)
          assert_receive {:hob_fake, :update, ^id, %{tree: %{count: 3}}, 3}, 1_000
        end)

      # It is up to date: nothing more is sent, though a try may be planned.
      refute_receive {:hob_fake, :update, ^id, _frame, _drained}, 250
      # What came right by itself is no news.
      assert log == ""
    end

    test "a tree sent again is the last that could be drawn, and claims only what was handled", %{
      windows: windows
    } do
      {id, pid} = open(windows, Scripted, %{text: ""})
      Fake.fail_next(id, :update, :busy)
      Fake.push(id, {:change, :text, "typed"})
      await_drained(windows, id)
      # Held up as the new try comes due, with more to drain right after it. Not by a handler:
      # the render after that would send the tree before the new try does.
      :ok = :sys.suspend(pid)
      :erlang.trace(pid, true, [:receive])
      assert_receive {:trace, ^pid, :receive, {:hob_retry_update, _ref}}, 1_000
      Fake.push(id, {:change, :text, "typed on"})
      :ok = :sys.resume(pid)
      assert_receive {:hob_fake, :update, ^id, %{tree: %{text: "typed on"}}, 2}

      sent = for {how, frame, drained} <- Fake.log(id), do: {how, frame.tree.text, drained}
      assert sent == [{:refused, "typed", 1}, {:update, "typed", 1}, {:update, "typed on", 2}]
    end

    test "a change while a new try is planned is tried at once and plans no other", %{
      windows: windows
    } do
      {id, pid} = open(windows, Scripted, %{count: 0})
      Fake.fail(id, :update, :busy)
      Fake.click(id, &count/1)
      await_drained(windows, id)
      %{retry: {ref, _later}} = :sys.get_state(pid)
      # Planned anew by every change, the tries of a busy window would never run out.
      Fake.click(id, &count/1)
      await_drained(windows, id)
      assert %{retry: {^ref, _later}} = :sys.get_state(pid)

      Fake.heal(id, :update)
      :erlang.trace(pid, true, [:receive])
      Fake.click(id, &count/1)
      assert_receive {:hob_fake, :update, ^id, %{tree: %{count: 3}}, 3}
      assert_receive {:trace, ^pid, :receive, {:hob_retry_update, ^ref}}, 1_000
      assert assigns(windows).count == 3
      refute_received {:hob_fake, :update, ^id, _frame, _drained}
    end

    @tag :production
    test "gives up on a native side that goes on refusing, with one line in the log", %{
      windows: windows
    } do
      {id, _pid} = open(windows, Scripted, %{count: 0, secret: @secret})
      Fake.fail(id, :update, {:busy, @secret})

      log =
        capture_log(fn ->
          Fake.click(id, &count/1)
          for _try <- 1..7, do: assert_receive({:hob_fake, :refused, ^id})
          # The next change is worth new tries, but not another line.
          Fake.click(id, &count/1)
          for _try <- 1..7, do: assert_receive({:hob_fake, :refused, ^id})
          await_drained(windows, id)
        end)

      assert [_before, line] = String.split(log, "could not be updated and shows an old state")
      assert line =~ "{:busy, :redacted}"
      refute log =~ @secret

      Fake.heal(id, :update)
      Fake.click(id, & &1)
      assert_receive {:hob_fake, :update, ^id, %{tree: %{count: 2}}, 3}
    end

    test "a window the native side doesn't know is opened again", %{windows: windows} do
      {id, pid} = open(windows, Scripted, %{count: 0})
      # As if the native side had lost it.
      Fake.close(id)
      log = capture_log(fn -> send(pid, {:run, &count/1}) && await_reopened(id) end)
      assert log =~ "{:update_failed, :unknown_window}"
      refute log =~ "did not close"
      # It has no assigns until its new process has opened it.
      await(fn -> match?(%{count: 0}, assigns(windows)) end)
    end

    test "after a refused tree an edit is answered with the state, not with the old tree", %{
      windows: windows
    } do
      {id, _pid} = open(windows, Scripted, %{text: ""})
      Fake.fail_next(id, :update, :busy)
      Fake.push(id, {:change, :text, "typed"})
      await_drained(windows, id)
      Fake.click(id, :unmatched)
      assert_receive {:hob_fake, :update, ^id, %{tree: %{text: "typed"}}, 2}
    end

    test "nothing more runs in a window the native side doesn't know", %{windows: windows} do
      {id, pid} = open(windows, Scripted, %{count: 0})
      test = self()
      Fake.close(id)
      :ok = :sys.suspend(pid)
      :erlang.trace(pid, true, [:receive])

      for n <- 1..3,
          do: send(pid, {:run, fn socket -> send(test, {:ran, n}) && count(socket) end})

      monitor = Process.monitor(pid)
      :ok = :sys.resume(pid)

      assert_receive {:DOWN, ^monitor, :process, ^pid, {:update_failed, :unknown_window}}
      assert_received {:ran, 1}
      refute_received {:ran, _later}
      await(fn -> Windows.whereis(windows, :main) not in [nil, pid] end)
      refute_received {:trace, ^pid, :receive, {:hob_retry_update, _ref}}
    end

    test "requests go out after the tree they were made with", %{windows: windows} do
      {id, pid} = open(windows, Scripted, %{count: 0})
      :erlang.trace(pid, true, [:send])
      Fake.click(id, &(&1 |> count() |> Socket.focus_window(:self)))
      assert_receive {:hob_fake, :update, ^id, %{tree: %{count: 1}}, 1}
      # Answers once it has sent everything.
      assert assigns(windows).count == 1

      assert [{:window, ^id, :drain}, {:window, ^id, {:update, _frame}}, {:focus_window, ^id}] =
               trace_of(pid)
    end

    test "an element gets the focus after the tree it is in", %{windows: windows} do
      {id, pid} = open(windows, Scripted, %{count: 0})
      Fake.click(id, &(&1 |> Socket.focus("field") |> count()))
      assert_receive {:hob_fake, :focus_element, ^id, "field"}
      assert assigns(windows).count == 1

      assert [{:update, %{tree: %{count: 1}}, 1}, {:focus_element, "field"}] =
               id |> Fake.log() |> Enum.take(-2)

      # As it stands in the tree.
      Fake.click(id, &Socket.focus(&1, <<"caf", 233>>))
      assert_receive {:hob_fake, :focus_element, ^id, "\\x:caf\\xE9"}

      log =
        capture_log(fn ->
          Fake.push(id, {:window, :focus_missed, "field"})
          assert assigns(windows).count == 1
        end)

      assert log =~ ~s(asked for the focus for "field")
      assert Windows.whereis(windows, :main) == pid
    end

    test "a dialog and an announcement are asked for after the tree", %{windows: windows} do
      {id, _pid} = open(windows, Scripted, %{count: 0})
      ask = &Socket.save_file(&1, {:copy, 1}, name: "a.txt")
      Fake.click(id, &(&1 |> ask.() |> Socket.announce("Saved", :assertive) |> count()))
      assert assigns(windows).count == 1

      options = %{multiple: false, button: nil, start: nil, name: "a.txt", types: []}

      assert [
               {:update, %{tree: %{count: 1}}, 1},
               {:asked, {:ask_for_paths, :save_file, {:copy, 1}, ^options}},
               {:asked, {:announce, "Saved", :assertive}}
             ] = id |> Fake.log() |> Enum.take(-3)
    end

    test "a second dialog with the kind and tag of an open one isn't shown", %{windows: windows} do
      {id, _pid} = open(windows, Scripted, %{count: 0})
      ask = fn tag -> &Socket.open_files(&1, tag) end
      for tag <- [:a, :b], do: Fake.click(id, ask.(tag))
      Fake.click(id, &Socket.save_file(&1, :a))
      log = capture_log(fn -> Fake.click(id, ask.(:a)) && assigns(windows) end)
      assert log =~ "asked for open_files with the tag :a while one is open"

      asked = fn ->
        for {:asked, {:ask_for_paths, kind, tag, _}} <- Fake.log(id), do: {kind, tag}
      end

      assert asked.() == [open_files: :a, open_files: :b, save_file: :a]

      # It is open until its answer comes, which no clause takes here.
      log =
        capture_log(fn -> Fake.push(id, {:open_files, :a, :cancelled}) && assigns(windows) end)

      assert log =~ "has no handle_info/2 clause for the UI event"
      Fake.click(id, ask.(:a))
      assigns(windows)
      assert List.last(asked.()) == {:open_files, :a}
      assert length(asked.()) == 4
    end

    test "a dialog asked for as the window closes is told, as nobody would hear its answer", %{
      windows: windows
    } do
      closes = &{:close, Socket.open_files(&1, :late)}
      {_id, _pid} = open(windows, Scripted, %{close: closes})
      log = capture_log(fn -> assert Windows.close(windows, :main) == :ok end)
      assert log =~ "asked for open_files with the tag :late as it closed"
    end

    test "a disabled field doesn't get the focus, and the log says so", %{windows: windows} do
      field = &%Element{type: :ui_input, attrs: [id: &1, label: &1, value: "", disabled: &2]}

      render = fn _assigns ->
        %Element{type: :div, children: [field.("on", false), field.("off", true)]}
      end

      {id, _pid} = open(windows, Scripted, %{render: render})

      log =
        capture_log(fn ->
          Fake.click(id, &(&1 |> Socket.focus("off") |> Socket.focus("on")))
          assert_receive {:hob_fake, :focus_element, ^id, "on"}
        end)

      refute_received {:hob_fake, :focus_element, ^id, "off"}
      assert log =~ ~s(asked for the focus for "off")
    end

    test "behind an open dialog the shortcuts and the items that are a click rest", %{
      windows: windows
    } do
      render = fn assigns ->
        content = %Element{type: :ui_dialog_content, children: ["Really?"]}
        attrs = [id: "ask", title: "Delete", open: assigns.asking]
        dialog = %Element{type: :ui_dialog, attrs: attrs, children: [content]}
        %Element{type: :div, children: [%Element{type: :div, children: [dialog]}]}
      end

      items = [
        item("Save", :save, key: "primary-s"),
        submenu("More", [item("Print", :print, []), item("Yes", :yes, in_dialog: true)]),
        item("Take", :take, os_action: :copy)
      ]

      shortcuts = [{"delete", :trash, priority: :window}, {"y", :yes, in_dialog: true}]

      {id, _pid} =
        open(windows, Scripted, %{
          asking: false,
          render: render,
          menus: fn _assigns -> [{"File", items}] end,
          shortcuts: fn _assigns -> shortcuts end
        })

      chosen = fn frame ->
        tags = frame.menus |> Hob.Menu.enabled_items() |> Enum.map(& &1.tag)

        {Enum.map(frame.shortcuts, & &1.tag),
         Enum.filter(tags, &(&1 in ~w(save print yes take)a))}
      end

      for {asking, rest} <- [
            {true, {[:yes], [:yes, :take]}},
            {false, {[:trash, :yes], [:save, :print, :yes, :take]}}
          ] do
        Fake.click(id, &Socket.assign(&1, :asking, asking))
        assert_receive {:hob_fake, :update, ^id, frame, _drained}
        assert chosen.(frame) == rest
      end
    end

    test "a drain that fails restarts the window, which would hear nothing more", %{
      windows: windows
    } do
      {id, _pid} = open(windows, Scripted, %{count: 0})
      Fake.fail_next(id, :drain, :lock_failed)
      Fake.click(id, &count/1)
      await_reopened(id)
      Fake.click(id, &count/1)
      # The first click is lost with the process, and still counts as drained.
      assert_receive {:hob_fake, :update, ^id, %{tree: %{count: 1}}, 2}
    end
  end

  describe "a failure" do
    @tag :production
    test "in handle_info/2 keeps the state, and the log keeps the secret", %{windows: windows} do
      {id, pid} = open(windows, Scripted, %{count: 5, secret: @secret})

      failures = [
        fn socket -> raise "failed with #{socket.assigns.secret}" end,
        fn socket -> Map.fetch!(socket.assigns, :missing) end,
        fn socket -> throw({:thrown, socket.assigns.secret}) end,
        fn socket -> exit({:exited, socket.assigns.secret}) end,
        fn socket -> {:wrong, socket} end,
        fn socket -> only_ok(socket) end
      ]

      for failure <- failures do
        log =
          capture_log(fn ->
            Fake.click(id, failure)
            assert assigns(windows).count == 5
          end)

        assert log =~ "handle_info/2 failed; keeping the state before it"
        refute log =~ @secret
      end

      assert Windows.whereis(windows, :main) == pid
    end

    @tag :production
    test "in what describes the window keeps the state and leaks nothing", %{windows: windows} do
      for callback <- [:render, :menus, :shortcuts] do
        fun = fn assigns -> if assigns.bad, do: raise(assigns.secret), else: [] end
        args = %{callback => fun, bad: false, secret: @secret}
        {:ok, id, _pid} = Windows.open(windows, callback, Scripted, args)

        log =
          capture_log(fn ->
            Fake.click(id, &Socket.assign(&1, :bad, true))
            await_drained(windows, id)
          end)

        assert log =~ "render/1, menus/1 or shortcuts/1 failed; keeping the state before it"
        refute log =~ @secret
        assert %{bad: false} = Enum.find(Windows.list(windows), &(&1.id == id)).assigns
      end
    end

    @tag :production
    test "in handle_async/3 keeps the state, and the task is over", %{windows: windows} do
      async = fn _name, _outcome, socket -> raise socket.assigns.secret end
      {id, _pid} = open(windows, Scripted, %{async: async, secret: @secret, count: 1})

      log =
        capture_log(fn ->
          Fake.click(id, &(&1 |> count() |> Socket.start_async(:work, fn -> :ok end)))

          await(fn ->
            match?([%{async_count: 0, assigns: %{count: 2}}], Windows.list(windows))
          end)
        end)

      assert log =~ "handle_async/3 failed"
      refute log =~ @secret
    end

    @tag :production
    test "in handle_close/1 keeps the window open", %{windows: windows} do
      close = fn socket -> raise socket.assigns.secret end
      {_id, pid} = open(windows, Scripted, %{close: close, secret: @secret})
      log = capture_log(fn -> assert Windows.close(windows, :main) == {:error, :refused} end)
      assert log =~ "handle_close/1 failed"
      refute log =~ @secret
      assert Process.alive?(pid)
    end

    test "at the end of a batch leaves the events before it alone", %{windows: windows} do
      render = fn assigns -> if assigns.bad, do: raise("bad"), else: assigns.text end
      {id, pid} = open(windows, Scripted, %{render: render, bad: false, text: ""})
      blocked(id, pid)
      Fake.push(id, {:change, :text, "typed"})
      Fake.click(id, &Socket.open_window(&1, :kept, Minimal))

      Fake.click(id, &(&1 |> Socket.assign(:bad, true) |> Socket.open_window(:dropped, Minimal)))

      Fake.click(id, &Socket.open_window(&1, :dropped_too, Minimal))
      send(pid, :go)

      assert_receive {:hob_fake, :update, ^id, %{tree: "typed"}, 5}
      assert_receive {:hob_fake, :open, _id, %{tree: {:minimal, _assigns}}, 0}
      assert Enum.map(Windows.list(windows), & &1.name) == [:main, :kept]
    end

    test "is put right before the window is asked to close", %{windows: windows} do
      render = fn assigns -> if assigns[:bad], do: raise("bad"), else: assigns[:text] end
      {id, pid} = open(windows, Scripted, %{render: render, close: &{:stay, &1}})
      blocked(id, pid)
      Fake.click(id, &Socket.assign(&1, :bad, true))
      Fake.push(id, {:window, :close_request})
      Fake.push(id, {:change, :text, "typed on"})
      send(pid, :go)
      assert_receive {:hob_fake, :update, ^id, %{tree: "typed on"}, 4}
    end

    test "is not what a window closes on", %{windows: windows} do
      test = self()
      render = fn assigns -> if assigns.bad, do: raise("bad"), else: assigns.text end
      ruin = &(&1 |> Socket.assign(bad: true, text: "ruined") |> Socket.open_window(:no, Minimal))

      args = %{
        render: render,
        bad: false,
        text: "good",
        close: fn socket -> send(test, {:asked, socket.assigns.text}) && {:close, socket} end,
        terminate: fn _reason, socket -> send(test, {:ended, socket.assigns.text}) end
      }

      {id, pid} = open(windows, Scripted, args)
      blocked(id, pid)
      Fake.click(id, ruin)
      Fake.push(id, {:window, :close_request})
      send(pid, :go)
      assert_receive {:asked, "good"}
      assert_receive {:ended, "good"}

      # A window that closes itself isn't asked, but it ends in the same state.
      {:ok, id, pid} = Windows.open(windows, :other, Scripted, args)
      blocked(id, pid)
      Fake.click(id, ruin)
      Fake.click(id, &(&1 |> Socket.open_window(:built_on_it, Minimal) |> Socket.close_window()))
      send(pid, :go)
      assert_receive {:ended, "good"}
      await(fn -> Windows.list(windows) == [] end)
      refute_received {:hob_fake, :open, _id, %{tree: {:minimal, _assigns}}, 0}
    end

    test "leaves no task behind, and none missing", %{windows: windows} do
      test = self()
      render = fn assigns -> if assigns[:bad], do: raise("bad"), else: assigns[:work] end
      {id, _pid} = open(windows, Scripted, %{render: render})

      work = fn ->
        send(test, {:working, self()})

        receive do
          :go -> :first
        end
      end

      Fake.click(id, &Socket.start_async(&1, :work, work))
      assert_receive {:working, worker}
      intruder = fn -> send(test, :started) end

      for spoil <- [fn _socket -> raise "failed" end, &Socket.assign(&1, :bad, true)],
          touch <- [&Socket.start_async(&1, :work, intruder), &Socket.cancel_async(&1, :work)] do
        Fake.click(id, &(&1 |> touch.() |> spoil.()))
      end

      assert [%{async_count: 1}] = Windows.list(windows)
      send(worker, :go)
      assert_receive {:hob_fake, :update, ^id, %{tree: {:ok, :first}}, _drained}
      refute_received :started
    end

    @tag :production
    test "of the process prints no state, message or mailbox", %{windows: windows} do
      {id, _pid} = open(windows, Scripted, %{secret: @secret})
      Fake.fail_next(id, :drain, {:failed, @secret})

      log =
        capture_log(fn ->
          Fake.push(id, {:change, :password, @secret})
          await_reopened(id)
        end)

      assert log =~ "terminating"
      assert log =~ "drain_failed"
      refute log =~ @secret
    end

    @tag :production
    test "of the native side prints none either", %{windows: windows} do
      # A FunctionClauseError's stacktrace holds the arguments.
      crash = fn -> List.delete([0 | @secret], 1) end

      for {operation, name} <- [drain: :first, update: :second] do
        {:ok, id, pid} = Windows.open(windows, name, Scripted, %{secret: @secret})
        Fake.fail_next(id, operation, crash)

        log =
          capture_log(fn ->
            if operation == :drain,
              do: Fake.push(id, {:change, :password, @secret}),
              else: send(pid, {:change, :password, @secret})

            await_reopened(id)
          end)

        assert log =~ "FunctionClauseError"
        assert log =~ "List.delete/2"
        refute log =~ @secret
      end
    end

    # proc_lib's own report, which Elixir only prints where SASL reports are turned on, reads
    # the mailbox and the process dictionary of the dying process.
    test "of the process prints no mailbox where SASL reports are on", %{windows: windows} do
      sasl_reports()
      {id, pid} = open(windows, Scripted)
      Fake.fail_next(id, :drain, :lock_failed)
      test = self()

      remember = fn socket ->
        Process.put(:typed, @secret)
        block(test, socket)
      end

      log =
        capture_log(fn ->
          send(pid, {:run, remember})
          assert_receive {:blocked, ^pid}
          Fake.click(id, :any)
          send(pid, {:change, :password, @secret})
          send(pid, :go)
          await_reopened(id)
        end)

      assert log =~ "Process #{inspect(pid)} terminating"
      refute log =~ @secret
    end
  end

  describe "shortcuts" do
    test "follow the assigns, and a change of nothing else is a frame", %{windows: windows} do
      shortcuts = &if &1.asking, do: [{"y", {:answer, true}}], else: []
      args = %{shortcuts: shortcuts, asking: false, render: fn _assigns -> :same end}
      {id, _pid} = open(windows, Scripted, args)
      assert_received {:hob_fake, :open, ^id, %{shortcuts: []}, 0}

      Fake.click(id, &Socket.assign(&1, :asking, true))

      assert_receive {:hob_fake, :update, ^id, %{tree: :same, shortcuts: [shortcut]}, 1}
      assert %{key: "y", tag: {:answer, true}} = shortcut
    end

    test "give way to a menu item, also one that comes later", %{windows: windows} do
      menus = &if &1.menu, do: [{"File", [Menu.item("Save", :save, key: "f5")]}], else: []
      args = %{menus: menus, menu: false, shortcuts: fn _assigns -> [{"f5", :refresh}] end}
      {id, _pid} = open(windows, Scripted, args)
      assert_received {:hob_fake, :open, ^id, %{shortcuts: [%{tag: :refresh}]}, 0}

      log =
        capture_log(fn ->
          Fake.click(id, &Socket.assign(&1, :menu, true))
          assert_receive {:hob_fake, :update, ^id, %{shortcuts: [], menus: [_ | _]}, 1}
          Fake.click(id, &Socket.assign(&1, :other, 1))
          await_drained(windows, id)
        end)

      said = "has a problem in shortcuts/1: shortcut_taken, at 0 counted from 0."
      assert [_before, _after] = String.split(log, said)
    end
  end

  describe "menus" do
    @reader_problem "SECRET-LABEL"

    # Stands in for Hob.Menu.normalize/2: every description is {menus, problems}.
    defp reading(options) do
      options =
        [native: Fake, read_menus: fn {menus, problems} -> {menus, problems} end] ++ options

      :ok = stop_supervised(Windows)
      windows = start_supervised!({Windows, options}, id: make_ref())

      args = %{
        menus: & &1.described,
        described: {[%{label: @reader_problem}], [{[1, 0], :no_label}]}
      }

      {id, _pid} = open(windows, Scripted, args)
      {windows, id}
    end

    defp describe_menus(windows, id, described) do
      Fake.click(id, &Socket.assign(&1, :described, described))
      await_drained(windows, id)
    end

    test "reach the native side as they were read" do
      {windows, id} = reading([])
      assert_received {:hob_fake, :open, ^id, %{menus: [%{label: @reader_problem}]}, 0}
      describe_menus(windows, id, {[:read], []})
      assert_received {:hob_fake, :update, ^id, %{menus: [:read]}, 1}
    end

    test "have each of their problems logged once, without a label" do
      log =
        capture_log(fn ->
          {windows, id} = reading([])
          describe_menus(windows, id, {[], [{[1, 0], :no_label}]})
          describe_menus(windows, id, {[], [{[1, 0], :shortcut_taken}, {[], :not_a_list}]})
          describe_menus(windows, id, {[], [{[1, 0], :no_label}, {[], :not_a_list}]})
        end)

      problems =
        for [_, problem] <- Regex.scan(~r/a problem in menus\/1: ([^\e\n]*)/, log), do: problem

      assert problems == [
               "no_label, at 1 > 0 counted from 0. #{Menu.explain(:no_label)}",
               "shortcut_taken, at 1 > 0 counted from 0. #{Menu.explain(:shortcut_taken)}",
               "not_a_list. #{Menu.explain(:not_a_list)}"
             ]

      refute log =~ @reader_problem
    end

    test "have no problems logged outside development" do
      assert capture_log(fn -> reading(dev_warnings: false) end) == ""
    end

    test "whose reader fails keep the ones before" do
      {windows, id} = reading(dev_warnings: false)
      log = capture_log(fn -> describe_menus(windows, id, @reader_problem) end)
      assert log =~ "render/1, menus/1 or shortcuts/1 failed"
      refute log =~ @reader_problem
    end

    test "are shown even if their problems are told wrongly, and no label gets out" do
      {windows, id} = reading([])

      odd = [{[@reader_problem], :odd}, {[0 | @reader_problem], :odd}, {[0], @reader_problem}]

      for problems <-
            [@reader_problem, [@reader_problem], [0 | @reader_problem]] ++ Enum.map(odd, &[&1]) do
        log = capture_log(fn -> describe_menus(windows, id, {[problems], problems}) end)
        assert Fake.windows()[id].frame.menus == [problems]
        refute log =~ @reader_problem
        refute log =~ "failed"
      end
    end
  end

  describe "a UI event no clause matches" do
    test "is named in a warning, without its value", %{windows: windows} do
      {id, _pid} = open(windows, Scripted)

      log =
        capture_log(fn ->
          Fake.click(id, :mistyped)
          Fake.push(id, {:change, :unknown, @secret})
          await_drained(windows, id)
        end)

      assert log =~ "no handle_info/2 clause for the UI event {:click, :mistyped, info}"
      assert log =~ "{:change, :unknown, value}"
      refute log =~ @secret
      refute log =~ "failed"
    end

    test "is a click a window only expects without its info", %{windows: windows} do
      {id, _pid} = open(windows, Scripted)
      log = capture_log(fn -> Fake.click(id, :old_shape) && await_drained(windows, id) end)
      assert log =~ "no handle_info/2 clause for the UI event {:click, :old_shape, info}"
      refute log =~ "failed"
    end

    test "warns in a window without handle_info/2 too", %{windows: windows} do
      {id, _pid} = open(windows, Minimal)
      log = capture_log(fn -> Fake.click(id, :save) && await_drained(windows, id) end)
      assert log =~ "UI event {:click, :save, info}"
    end

    test "is no matter if it is the focus, which every window is told of", %{windows: windows} do
      log =
        capture_log(fn ->
          {_id, pid} = open(windows, Scripted)
          {:ok, _id, minimal} = Windows.open(windows, :minimal, Minimal)
          for pid <- [pid, minimal], do: send(pid, {:window, :focus})
          assert [%{status: :ok}, %{status: :ok}] = Windows.list(windows)
        end)

      assert log == ""
    end

    test "is told from a handler that fails on another event", %{windows: windows} do
      {id, _pid} = open(windows, Scripted)
      log = capture_log(fn -> Fake.click(id, :again) && await_drained(windows, id) end)
      assert log =~ "handle_info/2 failed"
      refute log =~ "no handle_info/2 clause"
    end

    test "is ignored in silence where warnings are off" do
      options = [native: Fake, dev_warnings: false]
      :ok = stop_supervised(Windows)
      windows = start_supervised!({Windows, options}, id: :quiet)
      {id, _pid} = open(windows, Scripted)

      log =
        capture_log(fn -> Fake.click(id, :mistyped) && await_drained(windows, id) end)

      assert log == ""
    end
  end

  describe "closing" do
    test "handle_close/1 answers the close button and Hob.Windows.close/3", %{windows: windows} do
      close = fn socket ->
        if socket.assigns.dirty, do: {:stay, count(socket)}, else: {:close, socket}
      end

      {id, pid} = open(windows, Scripted, %{close: close, dirty: true, count: 0})

      Fake.push(id, {:window, :close_request})
      assert_receive {:hob_fake, :update, ^id, %{tree: %{count: 1}}, 1}
      assert Windows.close(windows, :main) == {:error, :refused}
      assert_received {:hob_fake, :update, ^id, %{tree: %{count: 2}}, 1}
      assert Process.alive?(pid)

      Fake.push(id, {:change, :dirty, false})
      Fake.push(id, {:window, :close_request})
      assert_receive {:hob_fake, :close, ^id, []}
    end

    test "events queued before the window is asked count", %{windows: windows} do
      close = fn socket ->
        if socket.assigns[:text], do: {:stay, socket}, else: {:close, socket}
      end

      {id, pid} = open(windows, Scripted, %{close: close})
      {:ok, _id, other} = Windows.open(windows, :other, Scripted)
      test = self()
      send(pid, {:run, &block(test, &1)})
      assert_receive {:blocked, ^pid}

      # The request is in the window's mailbox before the notice of the typing is.
      send(other, {:run, &Socket.close_window(&1, :main)})
      _synced = [Windows.list(windows, timeout: 20), Windows.whereis(windows, :main)]
      Fake.push(id, {:change, :text, "typed while it was busy"})
      send(pid, :go)

      assert_receive {:hob_fake, :update, ^id, %{tree: %{text: "typed while it was busy"}}, 1}
      assert Windows.whereis(windows, :main) == pid
      refute_received {:hob_fake, :close, ^id, _dropped}
    end

    test "a window that closes itself handles nothing more", %{windows: windows} do
      {id, pid} = open(windows, Scripted, %{close: &{:stay, &1}, count: 0})
      monitor = Process.monitor(pid)
      blocked(id, pid)
      test = self()
      Fake.click(id, &(&1 |> count() |> Socket.close_window()))
      Fake.click(id, fn socket -> send(test, :handled) && socket end)

      log =
        capture_log(fn ->
          send(pid, :go)
          assert_receive {:DOWN, ^monitor, :process, ^pid, :normal}
        end)

      assert log =~ "closed with 1 drained events unhandled"
      refute_received :handled
      refute_received {:hob_fake, :update, ^id, _frame, _drained}
      assert Windows.list(windows) == []
    end

    @tag :production
    test "terminate/2 gets the last state, and its failure changes nothing", %{windows: windows} do
      test = self()
      terminate = fn reason, socket -> send(test, {reason, socket.assigns}) && raise(@secret) end
      {id, pid} = open(windows, Scripted, %{terminate: terminate, count: 0})
      monitor = Process.monitor(pid)

      log =
        capture_log(fn ->
          Fake.click(id, &(&1 |> count() |> Socket.close_window()))
          assert_receive {:DOWN, ^monitor, :process, ^pid, :normal}
          assert Windows.list(windows) == []
        end)

      assert_received {:normal, %{count: 1}}
      assert log =~ "terminate/2 failed"
      refute log =~ @secret
      refute log =~ "restarted"
    end
  end

  describe "async tasks" do
    @tag :production
    test "report every way they can end", %{windows: windows} do
      {id, _pid} = open(windows, Scripted, %{secret: @secret})

      linked = fn ->
        spawn_link(fn -> exit(:linked_failed) end)
        Process.sleep(:infinity)
      end

      functions = [
        returned: fn -> 42 end,
        raised: fn -> raise @secret end,
        thrown: fn -> throw(@secret) end,
        exited: fn -> exit(:reason) end,
        linked: linked
      ]

      log =
        capture_log(fn ->
          for {name, fun} <- functions,
              do: Fake.click(id, &Socket.start_async(&1, name, fun))

          await(fn -> map_size(assigns(windows)) == 1 + length(functions) end)
        end)

      assert %{
               returned: {:ok, 42},
               raised: {:exit, {%RuntimeError{message: @secret}, [_ | _]}},
               thrown: {:exit, {{:nocatch, @secret}, [_ | _]}},
               exited: {:exit, :reason},
               linked: {:exit, :linked_failed}
             } = assigns(windows)

      assert log =~ "a start_async/4 task failed"
      refute log =~ @secret
    end

    test "that are cancelled or replaced stop, whatever they do about it", %{windows: windows} do
      {id, _pid} = open(windows, Scripted)

      for reason <- [:kill, :normal, :changed_my_mind] do
        monitor = start_stubborn(id, reason)
        Fake.click(id, &Socket.cancel_async(&1, reason, reason))
        assert_receive {:DOWN, ^monitor, :process, _pid, :killed}
        await(fn -> assigns(windows)[reason] == {:exit, reason} end)
      end

      monitor = start_stubborn(id, :replaced)
      Fake.click(id, &Socket.start_async(&1, :replaced, fn -> :new end))
      assert_receive {:DOWN, ^monitor, :process, _pid, :killed}
      await(fn -> assigns(windows)[:replaced] == {:ok, :new} end)
    end

    test "are reported when killed from outside", %{windows: windows} do
      {id, _pid} = open(windows, Scripted)
      test = self()

      work = fn ->
        send(test, {:runner, hd(Process.get(:"$ancestors"))})
        Process.sleep(:infinity)
      end

      Fake.click(id, &Socket.start_async(&1, :work, work))
      assert_receive {:runner, runner}
      Process.exit(runner, :kill)
      await(fn -> assigns(windows)[:work] == {:exit, :killed} end)
    end

    test "are not started by a callback that closes the window", %{windows: windows} do
      test = self()
      start = fn socket -> Socket.start_async(socket, :work, fn -> send(test, :started) end) end
      mount = fn _session, socket -> {:ok, socket |> start.() |> Socket.close_window()} end
      assert Windows.open(windows, :a, Scripted, %{mount: mount}) == {:error, :closed}

      {id, pid} = open(windows, Scripted)
      monitor = Process.monitor(pid)
      # An end slow enough for a task to be seen in it.
      end_slowly = fn _reason, _socket -> Process.sleep(30) end

      Fake.click(
        id,
        &(&1 |> Socket.assign(:terminate, end_slowly) |> start.() |> Socket.close_window())
      )

      assert_receive {:DOWN, ^monitor, :process, ^pid, :normal}
      refute_received :started
    end

    test "have stopped before terminate/2 runs, however the window ends", %{windows: windows} do
      test = self()

      for ending <- [:close, :itself, :force, :crash] do
        terminate = fn _reason, socket ->
          with %{worker: worker} <- socket.assigns,
               do: send(test, {ending, Process.alive?(worker)})
        end

        {:ok, id, _pid} = Windows.open(windows, ending, Scripted, %{terminate: terminate})
        {worker, monitor} = start_stubborn_worker(id, :work)
        Fake.push(id, {:change, :worker, worker})
        await(fn -> Fake.windows()[id].frame.tree[:worker] == worker end)

        case ending do
          :close -> :ok = Windows.close(windows, ending)
          :itself -> Fake.click(id, &Socket.close_window/1)
          :force -> :ok = Windows.close(windows, ending, force: true)
          :crash -> Fake.fail_next(id, :drain, :lock_failed) && Fake.click(id, :any)
        end

        assert_receive {^ending, false}
        assert_receive {:DOWN, ^monitor, :process, ^worker, :killed}
      end
    end

    test "stop with their window, however it ends", %{windows: windows} do
      for ending <- [:close, :force, :kill] do
        {:ok, id, pid} = Windows.open(windows, ending, Scripted)
        monitor = start_stubborn(id, :work)

        case ending do
          :close -> :ok = Windows.close(windows, ending)
          :force -> :ok = Windows.close(windows, ending, force: true)
          :kill -> Process.exit(pid, :kill)
        end

        assert_receive {:DOWN, ^monitor, :process, _pid, :killed}
      end
    end
  end

  describe "other messages" do
    test "a call or cast the window doesn't know is logged and costs it nothing", %{
      windows: windows
    } do
      {_id, pid} = open(windows, Scripted, %{count: 1})

      log =
        capture_log(fn ->
          assert catch_exit(GenServer.call(pid, {:get, @secret}, 20))
          GenServer.cast(pid, {:set, @secret})
          assert assigns(windows).count == 1
        end)

      assert log =~ "a call it doesn't know, {:get, :redacted}"
      assert log =~ "a cast it doesn't know, {:set, :redacted}"
      refute log =~ @secret
    end

    @tag :production
    test "the exit of a linked process is a message, not a crash", %{windows: windows} do
      {_id, pid} = open(windows, Scripted, %{count: 1})

      log =
        capture_log(fn ->
          test = self()
          send(pid, {:run, &link_failing(test, &1)})
          assert_receive :linked
          await(fn -> Process.info(pid, :links) == {:links, [windows]} end)
          assert assigns(windows).count == 1
        end)

      assert log =~ "exited: {:failed, :redacted}"
      refute log =~ @secret
      refute log =~ "handle_info/2 failed"
    end

    # The exit reason of a process whose GenServer.call ended with an exception.
    @tag :production
    test "a linked process that ends oddly costs the window nothing", %{windows: windows} do
      {_id, pid} = open(windows, Scripted, %{count: 1})
      reason = {%RuntimeError{message: @secret}, {GenServer, :call, [@secret, 1]}}

      log =
        capture_log(fn ->
          send(pid, {:EXIT, self(), reason})
          assert assigns(windows).count == 1
        end)

      assert log =~ "RuntimeError"
      refute log =~ @secret
      assert Windows.whereis(windows, :main) == pid
    end

    test "what OTP prints of a window holds no assigns", %{windows: windows} do
      {_id, pid} = open(windows, Scripted, %{secret: @secret, tree: @secret})

      {:status, _pid, _module, [_dictionary, _status, _parent, _debug, formatted]} =
        :sys.get_status(pid)

      assert inspect(formatted) =~ "secret: :redacted"
      refute inspect(formatted, limit: :infinity) =~ @secret
    end
  end

  # ── Helpers ───────────────────────────────────────────────────────────────

  defp open(windows, module, args \\ %{}) do
    {:ok, id, pid} = Windows.open(windows, :main, module, args)
    {id, pid}
  end

  defp assigns(windows) do
    Enum.find(Windows.list(windows), &(&1.name == :main)).assigns
  end

  defp count(socket), do: Socket.update(socket, :count, &(&1 + 1))
  defp only_ok(:ok), do: :ok

  # What `config :logger, handle_sasl_reports: true` sets as Logger starts.
  defp sasl_reports do
    %{filters: filters} = :logger.get_primary_config()
    {_id, {fun, config}} = List.keyfind(filters, :logger_translator, 0)
    put = &:logger.add_primary_filter(:logger_translator, {fun, &1})
    :logger.remove_primary_filter(:logger_translator)
    put.(%{config | sasl: true})

    on_exit(fn ->
      :logger.remove_primary_filter(:logger_translator)
      put.(config)
    end)
  end

  defp link_failing(test, socket) do
    spawn_link(fn -> exit({:failed, @secret}) end)
    send(test, :linked)
    socket
  end

  # Holds the window in a handler until it is sent `:go`, so events pile up behind it.
  defp blocked(id, pid) do
    test = self()
    Fake.click(id, &block(test, &1))
    assert_receive {:blocked, ^pid}
  end

  defp block(test, socket) do
    send(test, {:blocked, self()})

    receive do
      :go -> socket
    end
  end

  # Starts a task that ignores exit signals and never ends, and monitors it.
  defp start_stubborn(id, name), do: id |> start_stubborn_worker(name) |> elem(1)

  defp start_stubborn_worker(id, name) do
    test = self()

    work = fn ->
      Process.flag(:trap_exit, true)
      send(test, {:working, name, self()})
      Process.sleep(:infinity)
    end

    Fake.click(id, &Socket.start_async(&1, name, work))
    assert_receive {:working, ^name, pid}
    {pid, Process.monitor(pid)}
  end

  # A window answers after the notices it was sent before.
  defp await_drained(windows, id) do
    await(fn -> Windows.list(windows) != [] and Fake.windows()[id].queued == 0 end)
    Windows.list(windows)
  end

  # What the process has asked of the native side and the coordinator since it is traced,
  # oldest first.
  defp trace_of(pid) do
    receive do
      {:trace, ^pid, :send, {:"$gen_call", _from, {:window, _id, _request} = request}, _to} ->
        [request | trace_of(pid)]

      {:trace, ^pid, :send, {:hob_window_request, request}, _to} ->
        [request | trace_of(pid)]
    after
      0 -> []
    end
  end

  defp await_reopened(id) do
    await(fn ->
      Enum.count(Fake.log(id), &(is_tuple(&1) and elem(&1, 0) in [:open, :take_over])) == 2
    end)
  end

  defp await(condition, tries \\ 100_000) do
    cond do
      condition.() -> :ok
      tries == 0 -> flunk("it never happened")
      true -> await(condition, tries - 1)
    end
  end
end
