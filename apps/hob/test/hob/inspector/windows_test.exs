defmodule Hob.Inspector.WindowsTest do
  use Hob.Test, async: false

  import ExUnit.CaptureLog

  alias Hob.Inspector
  alias Hob.Inspector.Client
  alias Hob.Inspector.Coverage
  alias Hob.Inspector.Diagnostics
  alias Hob.Inspector.Flow
  alias Hob.Inspector.Trace
  alias Hob.Runtime
  alias Hob.Socket
  alias Hob.Windows

  @moduletag :capture_log

  defmodule MenuBar do
    @moduledoc false
    use Hob.Window

    import Hob.Menu, only: [item: 3, submenu: 2]

    @impl Hob.Window
    def render(_assigns), do: ~HOB|<text>Bar</text>|

    @impl Hob.Window
    def menus(_assigns) do
      open = item("Open", {:open, 1}, key: "primary-o", checked: true)
      [{"File", [open, submenu("Export", [item("PDF", :pdf, disabled: true)])]}, :edit]
    end
  end

  defmodule Files do
    @moduledoc false
    use Hob.Window

    import Hob.Menu, only: [item: 3]

    @impl Hob.Window
    def mount(args, socket) do
      if args[:registered], do: Process.register(self(), __MODULE__)
      if fun = Application.get_env(:hob, :files_mount), do: fun.()
      socket = Socket.assign(socket, answers: [])
      {:ok, if(args[:at_once], do: Socket.open_files(socket, :first), else: socket)}
    end

    @impl Hob.Window
    def render(assigns), do: ~HOB|<text id="answers">{inspect(@answers)}</text>|

    @impl Hob.Window
    def menus(_assigns), do: [{"File", [item("Shut", :shut, [])]}]

    @impl Hob.Window
    def terminate(_reason, _socket),
      do: Process.sleep(Application.get_env(:hob, :files_end_after, 0))

    @impl Hob.Window
    def handle_info({:ask_twice, tag}, socket),
      do: {:noreply, socket |> Socket.open_files(tag) |> Socket.open_files(tag)}

    def handle_info({:ask, kind, tag, opts}, socket),
      do: {:noreply, apply(Socket, kind, [socket, tag, opts])}

    def handle_info({:click, :shut, _info}, socket) do
      case Application.get_env(:hob, __MODULE__) do
        nil ->
          {:noreply, Socket.close_window(socket)}

        :crash ->
          Process.exit(self(), :kill)
          {:noreply, socket}

        {:kill, pid} ->
          Process.exit(pid, :kill)
          {:noreply, socket}

        {:run, fun} ->
          fun.()
          {:noreply, socket}
      end
    end

    def handle_info({kind, tag, answer}, socket),
      do: {:noreply, Socket.update(socket, :answers, &(&1 ++ [{kind, tag, answer}]))}
  end

  # The stand-in for a screen, where a menu item can be chosen too.
  defmodule MenuNative do
    @moduledoc false
    for {name, arity} <- Hob.Test.Native.__info__(:functions),
        {name, arity} in Hob.Native.behaviour_info(:callbacks) do
      arguments = Macro.generate_arguments(arity, __MODULE__)
      defdelegate unquote(name)(unquote_splicing(arguments)), to: Hob.Test.Native
    end

    def tool(_id, :inject_event, [%{type: type}])
        when type in [:command, :window_close_request] do
      send(Hob.Inspector.WindowsTest.Files, {:click, :shut, %{modifiers: []}})
      {:ok, 1}
    end

    def tool(_id, _request, _args), do: {:error, :unsupported}
  end

  defmodule Login do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def mount(args, socket) do
      defaults = %{name: "", secret: "", tries: 0, wait: nil, colour: "bg-white"}
      {:ok, Socket.assign(socket, Map.merge(defaults, args))}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="login" class={@colour}>
        <Hob.UI.input id="name" label="Name" value={@name} on_change={:name} />
        <Hob.UI.input id="secret" label="Password" masked={true} value={@secret} on_change={{:secret, 1}} />
        <Hob.UI.button id="enter" label="Enter" on_click={{:enter, @name}} />
        <div id="raise" on_click={:raise}><text>Raise</text></div>
        <div id="nobody" on_click={:nobody}><text>Nobody</text></div>
        <div id="tries" accessibility_role="status" accessibility_live="polite"><text>Tries: {@tries}</text></div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:change, :name, name}, socket),
      do: {:noreply, Socket.assign(socket, :name, name)}

    def handle_info({:open, url}, socket), do: {:noreply, Socket.open_url(socket, url)}

    def handle_info({:change, {:secret, 1}, secret}, socket),
      do: {:noreply, Socket.assign(socket, :secret, secret)}

    def handle_info({:change, {:secret, :raise}, secret}, _socket),
      do: raise("no user with the password #{secret}")

    def handle_info({:click, {:enter, _name}, _info}, socket),
      do: {:noreply, Socket.update(socket, :tries, &(&1 + 1))}

    def handle_info({:click, :raise, _info}, _socket), do: raise("SECRET")

    def handle_info({:wait, test}, socket) do
      send(test, {:waiting, self()})
      receive do: (:go -> {:noreply, Socket.assign(socket, :tries, 100)})
    end
  end

  setup do
    window = open_window!(Login, %{name: "Ada"}, title: "Log in")
    %{window: window, app: window.windows}
  end

  describe "looking" do
    test "an app of windows is found and asked like any other", %{window: window, app: app} do
      open_window!(Login, %{name: "Bob"}, in: window, name: "second")

      assert app in Inspector.runtimes()

      assert [%{name: :main, title: "Log in", id: id}, %{name: "second", title: ""}] =
               Inspector.windows(app)

      assert id == window.id
      assert Inspector.assigns(app).name == "Ada"

      for wanted <- ["second", Inspector.windows(app) |> List.last() |> Map.fetch!(:id)],
          do: assert(Inspector.assigns(app, window: wanted).name == "Bob")

      for wanted <- [:main, "main", ":main"],
          do: assert(Inspector.assigns(app, window: wanted).name == "Ada")

      assert_raise ArgumentError, ~s(no window "third"; there is :main, "second"), fn ->
        Inspector.assigns(app, window: "third", timeout: 100)
      end

      assert_raise ArgumentError, ~r/no window 0/, fn -> Inspector.assigns(app, window: 0) end
    end

    test "the tree has the tags as they were written", %{app: app} do
      tree = Inspector.tree(app)
      assert %{events: %{"click" => {:enter, "Ada"}}} = node(tree, "enter")
      assert %{events: %{"change" => :name}} = node(tree, "name")
    end

    test "a message is seen by a look right after it", %{app: app} do
      for tries <- 1..50 do
        send(Windows.whereis(app, :main), {:click, {:enter, ""}, %{modifiers: []}})
        assert Inspector.assigns(app).tries == tries
      end
    end

    test "a busy window says so, and holds up no other", %{window: window, app: app} do
      open_window!(Login, %{name: "Bob"}, in: window, name: :other)
      assert [_main, _other] = Inspector.windows(app)
      pid = Windows.whereis(app, :main)
      send(pid, {:wait, self()})
      assert_receive {:waiting, ^pid}

      assert [%{name: :main, busy: true}, other] = Inspector.windows(app)
      refute is_map_key(other, :busy)
      assert Inspector.assigns(app).tries == 0
      assert {:error, "its process is busy" <> _} = Runtime.await_frame(app, window.id, 10)

      send(pid, :go)
      assert Inspector.assigns(app).tries == 100
      refute app |> Inspector.windows() |> hd() |> is_map_key(:busy)
    end

    test "one that was busy before anybody looked has nothing to show yet", %{app: app} do
      pid = Windows.whereis(app, :main)
      send(pid, {:wait, self()})
      assert_receive {:waiting, ^pid}
      assert [%{name: :main, title: "Log in", busy: true}] = Inspector.windows(app)

      assert_raise ArgumentError, ~r/is busy, and has been since/, fn ->
        Inspector.assigns(app)
      end

      send(pid, :go)
      assert Inspector.assigns(app).tries == 100
    end

    test "a window that has closed is gone, and one that crashed is there", %{
      window: window,
      app: app
    } do
      other = open_window!(Login, %{}, in: window, name: :other)
      assert close_window(other) == :closed
      assert [%{name: :main}] = Inspector.windows(app)

      change(window, :name, "Eve")
      assert Inspector.assigns(app).name == "Eve"
      Process.exit(Windows.whereis(app, :main), :kill)
      assert [%{name: :main}] = Inspector.windows(app)
      assert assigns(window).name == "Ada"
      assert Inspector.assigns(app).name == "Ada"
    end

    test "the menus of each window, with what can be chosen", %{window: window, app: app} do
      open_window!(MenuBar, %{}, in: window, name: :bar)
      assert Inspector.menus(app, window: :main) == [] or :os.type() == {:unix, :darwin}
      menus = Inspector.menus(app, window: :bar)
      assert %{items: items} = Enum.find(menus, &(&1.name == "File"))

      assert %{command: "{:open, 1}", shortcut: "primary-o", checked: true, disabled: false} =
               Enum.find(items, &(&1.label == "Open"))

      assert %{items: [%{label: "PDF", disabled: true}]} =
               Enum.find(items, &(&1.label == "Export"))

      for {path, error} <- [
            {["File", "export", "pdf"], ~r/"pdf" is disabled/},
            {["File", "Export"], ~r/"Export" is a menu; in it: PDF/},
            {["File", "Shut"], ~r/no "Shut"; there is: Open, Export/},
            {["Edit", "Copy"], ~r/press its shortcut/}
          ] do
        assert_raise ArgumentError, error, fn -> Inspector.menu(app, path, window: :bar) end
      end
    end

    test "what only a screen has is refused by name", %{app: app} do
      assert_raise ArgumentError, ~r/no layout to inspect/, fn -> Inspector.layout(app) end

      assert_raise ArgumentError, ~r/can't take screenshots/, fn ->
        Inspector.screenshot(app, nil)
      end

      assert %{layout: false, input: false, screenshot: false, clock: false} =
               Diagnostics.capabilities(app)

      assert %{
               runtime: %{alive: true},
               session: %{alive: true},
               display: %{alive: true},
               windows: 1
             } =
               Diagnostics.health(app)
    end
  end

  test "a window named by a tuple is found as Elixir and as JSON write it", %{
    window: window,
    app: app
  } do
    open_window!(Login, %{name: "Bob"}, in: window, name: {:details, 2})

    for wanted <- [{:details, 2}, "{:details, 2}", ["details", 2]],
        do: assert(Inspector.assigns(app, window: wanted).name == "Bob")

    for wanted <- ["Task 2", ["details", 3], ["details"]] do
      message = ~r/there is :main, {:details, 2}. Give a name as .*--window '{:details, 2}'/

      assert_raise ArgumentError, message, fn ->
        Inspector.assigns(app, window: wanted, timeout: 50)
      end
    end
  end

  describe "file_chooser" do
    @a Path.expand("/tmp/a.txt")
    @b Path.expand("/tmp/b.txt")

    setup %{window: window} do
      %{files: open_window!(Files, %{}, in: window, name: :files)}
    end

    test "answers the next dialogs in order, and then they are the system's again", %{
      app: app,
      files: files
    } do
      assert Inspector.file_chooser(app).queued == []
      assert Inspector.file_chooser(app, ["/tmp/a.txt"]).queued == [[@a]]
      assert Inspector.file_chooser(app, :cancel).queued == [[@a], nil]

      send_view(files, {:ask, :save_file, {:copy, 1}, [name: "a.txt"]})
      send_view(files, {:ask, :open_files, :more, [multiple: true]})
      answers = [{:save_file, {:copy, 1}, {:ok, [@a]}}, {:open_files, :more, :cancelled}]
      assert assigns(files).answers == answers
      assert Inspector.file_chooser(app).queued == []

      assert [%{type: :save_file, event: {:copy, 1}, value: {:ok, [@a]}}, %{type: :open_files}] =
               Inspector.events(app)

      send_view(files, {:ask, :open_folders, :folder, []})
      assert assigns(files).answers == answers
      answer_dialog(files, :folder, {:ok, [@b]})
      assert List.last(assigns(files).answers) == {:open_folders, :folder, {:ok, [@b]}}
    end

    test "answers a dialog asked for as the window opens", %{app: app, files: files} do
      Inspector.file_chooser(app, ["/tmp/a.txt"])
      first = open_window!(Files, %{at_once: true}, in: files, name: :first)
      assert assigns(first).answers == [{:open_files, :first, {:ok, [@a]}}]
    end

    test "gives no answer that the dialog can't", %{app: app, files: files} do
      Inspector.file_chooser(app, ["/tmp/a.txt", "/tmp/b.txt"])
      send_view(files, {:ask, :open_files, :one, []})
      assert [{:open_files, :one, {:error, reason}}] = assigns(files).answers
      assert reason =~ "2 paths, and this dialog gives one"

      Inspector.file_chooser(app, ["/tmp/a.txt", "/tmp/b.txt"])
      send_view(files, {:ask, :open_files, :many, [multiple: true]})
      assert List.last(assigns(files).answers) == {:open_files, :many, {:ok, [@a, @b]}}

      assert_raise ArgumentError, ~r/at least one path/, fn -> Inspector.file_chooser(app, []) end
    end

    test "a dialog asked for twice at once takes one answer", %{app: app, files: files} do
      Inspector.file_chooser(app, ["/tmp/a.txt"])
      Inspector.file_chooser(app, ["/tmp/b.txt"])

      assert capture_log(fn -> send_view(files, {:ask_twice, :one}) end) =~
               "no second one is shown"

      assert assigns(files).answers == [{:open_files, :one, {:ok, [@a]}}]
      assert Inspector.file_chooser(app).queued == [[@b]]
    end

    test "clear drops them, and another app has its own", %{app: app, files: files} do
      other = open_window!(Files, %{})
      Inspector.file_chooser(app, ["/tmp/a.txt"])
      assert Inspector.file_chooser(other.windows).queued == []
      send_view(other, {:ask, :open_files, :mine, []})
      assert assigns(other).answers == []

      assert Inspector.file_chooser(app, :clear).queued == []
      send_view(files, {:ask, :open_files, :late, []})
      assert assigns(files).answers == []
    end
  end

  describe "an action that closes its window says so" do
    test "and the app goes on" do
      windows = start_supervised!({Windows, native: MenuNative})
      {:ok, _id, _pid} = Windows.open(windows, :main, Login, %{}, [])
      {:ok, id, _pid} = Windows.open(windows, {:files, 1}, Files, %{registered: true}, [])

      assert %{menu: ["File", "Shut"], effect: %{verdict: "the window closed"}} =
               Inspector.menu(windows, ["File", "Shut"], window: id)

      assert [%{name: :main}] = Inspector.windows(windows)
    end

    test "also if the app ends with it" do
      windows = start_windows(native: MenuNative)
      {:ok, _id, _pid} = Windows.open(windows, :main, Files, %{registered: true}, [])
      window = Windows.whereis(windows, :main)
      monitor = Process.monitor(window)

      spawn(fn ->
        monitor = Process.monitor(window)
        receive do: ({:DOWN, ^monitor, :process, _pid, _reason} -> GenServer.stop(windows))
      end)

      assert %{effect: %{verdict: "the window closed"}} =
               Inspector.menu(windows, ["File", "Shut"])

      assert_receive {:DOWN, ^monitor, :process, ^window, :normal}
    end

    test "but a crash isn't called that" do
      on_exit(fn -> Application.delete_env(:hob, Files) end)
      windows = start_windows(native: MenuNative, max_restarts: 0)
      {:ok, _id, _pid} = Windows.open(windows, :main, Login, %{}, [])
      {:ok, id, _pid} = Windows.open(windows, :files, Files, %{registered: true}, [])

      capture_log(fn ->
        Application.put_env(:hob, Files, :crash)

        assert_raise ArgumentError, ~r/the window is gone, but it didn't close/, fn ->
          Inspector.menu(windows, ["File", "Shut"], window: id)
        end

        {:ok, id, _pid} = Windows.open(windows, :again, Files, %{registered: true}, [])
        Application.put_env(:hob, Files, {:kill, windows})

        assert {_reason, _call} =
                 catch_exit(Inspector.menu(windows, ["File", "Shut"], window: id))
      end)
    end

    test "nor is an app that quits, or a window closed by force, called a crash" do
      on_exit(fn ->
        Application.delete_env(:hob, Files)
        Application.delete_env(:hob, :files_end_after)
      end)

      windows = start_windows(native: MenuNative)
      {:ok, _id, _pid} = Windows.open(windows, :slow, Files, %{}, [])
      {:ok, id, _pid} = Windows.open(windows, :files, Files, %{registered: true}, [])
      closes = fn -> Windows.close(windows, :files, force: true) end
      Application.put_env(:hob, Files, {:run, fn -> spawn(closes) end})

      assert %{effect: %{verdict: "the window closed"}} =
               Inspector.menu(windows, ["File", "Shut"], window: id)

      {:ok, id, _pid} = Windows.open(windows, :files, Files, %{registered: true}, [])
      Application.put_env(:hob, :files_end_after, 500)
      Application.put_env(:hob, Files, {:run, fn -> spawn(fn -> Windows.quit(windows) end) end})

      capture_log(fn ->
        assert %{effect: %{verdict: "the window closed"}} =
                 Inspector.menu(windows, ["File", "Shut"], window: id)
      end)
    end

    test "`close` doesn't call a window closed that crashed, came back, and crashed for good" do
      on_exit(fn -> for key <- [Files, :files_mount], do: Application.delete_env(:hob, key) end)
      windows = start_windows(native: MenuNative, max_restarts: 1)
      {:ok, _id, _pid} = Windows.open(windows, :main, Login, %{}, [])
      {:ok, id, _pid} = Windows.open(windows, :files, Files, %{registered: true}, [])

      # It dies as it is opened again, when there is no process to watch.
      Application.put_env(:hob, :files_mount, fn ->
        Process.sleep(80)
        Process.exit(self(), :kill)
      end)

      Application.put_env(:hob, Files, {:kill, Windows.whereis(windows, :files)})

      capture_log(fn ->
        assert_raise ArgumentError, ~r/the window is gone, but it didn't close/, fn ->
          Inspector.close(windows, window: id, timeout: 4_000)
        end
      end)
    end

    test "nor is an app that crashed and is there again under its name" do
      on_exit(fn -> Application.delete_env(:hob, Files) end)
      name = :crashing_windows
      windows = start_supervised!({Windows, native: MenuNative, name: name})
      {:ok, _id, _pid} = Windows.open(windows, :main, Login, %{}, [])
      {:ok, id, _pid} = Windows.open(windows, :files, Files, %{registered: true}, [])
      stop = fn -> spawn(fn -> GenServer.stop(windows, :boom) end) end
      Application.put_env(:hob, Files, {:run, stop})

      capture_log(fn ->
        assert {_reason, _call} = catch_exit(Inspector.menu(name, ["File", "Shut"], window: id))
      end)
    end

    test "leaves no message and no monitor in the process that asked" do
      on_exit(fn -> Application.delete_env(:hob, Files) end)
      windows = start_windows(native: MenuNative)
      {:ok, id, _pid} = Windows.open(windows, :files, Files, %{registered: true}, [])
      Application.put_env(:hob, Files, {:kill, Windows.whereis(windows, :files)})
      before = Process.info(self(), [:monitors, :messages])

      capture_log(fn ->
        Inspector.menu(windows, ["File", "Shut"], window: id)
        Application.put_env(:hob, Files, {:kill, Windows.whereis(windows, :files)})
        assert %{closed: false} = Inspector.close(windows, window: id, timeout: 500)
      end)

      assert Process.info(self(), [:monitors, :messages]) == before
    end

    test "and so does `close`, also if the app ends with it" do
      windows = start_windows(native: MenuNative)
      {:ok, _id, _pid} = Windows.open(windows, :main, Files, %{registered: true}, [])
      window = Windows.whereis(windows, :main)

      spawn(fn ->
        monitor = Process.monitor(window)
        receive do: ({:DOWN, ^monitor, :process, _pid, _reason} -> GenServer.stop(windows))
      end)

      assert %{closed: true} = Inspector.close(windows)
    end
  end

  # Not under the test's supervisor, as these tests end it themselves. What is left must not meet another
  # test's `Hob.Windows.reopen/0`, which asks for the only one in the VM.
  defp start_windows(opts) do
    {:ok, windows} = GenServer.start(Windows, opts)
    on_exit(fn -> if Process.alive?(windows), do: GenServer.stop(windows) end)
    windows
  end

  describe "the endpoint of an app that is gone" do
    setup do
      file = Path.join(System.tmp_dir!(), "ending-#{System.unique_integer([:positive])}.json")
      System.put_env("HOB_INSPECT_FILE", file)

      on_exit(fn ->
        System.delete_env("HOB_INSPECT_FILE")
        File.rm(file)
      end)

      %{endpoint_file: file}
    end

    test "is left by a crash, and by nothing else", %{endpoint_file: file} do
      for {reason, left?} <- [normal: false, kill: true, shutdown: true] do
        capture_log(fn ->
          server = endpoint(self_ending(reason), file)
          assert_receive {:DOWN, ^server, :process, _pid, :normal}, 2_000
          assert {reason, File.exists?(file)} == {reason, left?}
        end)
      end
    end

    test "says how the app means to end", %{endpoint_file: file} do
      for {status, left?} <- [{0, false}, {1, true}] do
        runtime = self_ending(:shutdown, fn -> Hob.Inspector.Server.ending(self(), status) end)
        server = endpoint(runtime, file)
        assert_receive {:DOWN, ^server, :process, _pid, :normal}, 2_000
        assert File.exists?(file) == left?
        if left?, do: assert(JSON.decode!(File.read!(file))["ending"] == status)
      end
    end

    test "is left alone if another app has written its own there", %{endpoint_file: file} do
      runtime =
        self_ending(:normal, fn ->
          File.write!(file, ~s({"token": "another"}))
          Hob.Inspector.Server.ending(self(), 0)
        end)

      server = endpoint(runtime, file)
      assert_receive {:DOWN, ^server, :process, _pid, :normal}, 2_000
      assert JSON.decode!(File.read!(file)) == %{"token" => "another"}
    end

    test "has it while `:on_quit` runs, which may end the VM, and not after", %{
      endpoint_file: file
    } do
      test = self()
      ending = fn -> JSON.decode!(File.read!(file))["ending"] end

      windows =
        start_supervised!({Windows, native: MenuNative, on_quit: fn -> send(test, ending.()) end})

      capture_log(fn -> endpoint(windows, file) end)
      Windows.open(windows, :main, Login, %{}, [])
      assert :ok = Windows.quit(windows)
      assert_receive 0, 2_000
      Process.sleep(100)
      assert ending.() == nil
    end

    # A process that ends with `reason` once it is told to, and its endpoint is there.
    defp self_ending(reason, before \\ fn -> :ok end) do
      spawn(fn ->
        receive do: (:end -> before.())
        if reason == :kill, do: Process.exit(self(), :kill), else: exit(reason)
      end)
    end

    defp endpoint(runtime, file) do
      {:ok, server} = GenServer.start(Hob.Inspector.Server, runtime: runtime, app: __MODULE__)
      assert File.exists?(file)
      monitor = Process.monitor(server)
      send(runtime, :end)
      monitor
    end
  end

  test "a window that is still being opened is waited for", %{window: window, app: app} do
    looks = Task.async(fn -> Inspector.assigns(app, window: "late").name end)
    refute Task.yield(looks, 200)
    open_window!(Login, %{name: "Bob"}, in: window, name: "late")
    assert Task.await(looks) == "Bob"
  end

  test "a window named by a number is found by it, unless it is an ID", %{
    window: window,
    app: app
  } do
    # From where windows get their IDs, so no window of any test has one of these.
    [number, nobody] = for _ <- 1..2, do: System.unique_integer([:positive, :monotonic])
    open_window!(Login, %{name: "Bob"}, in: window, name: "#{number}")
    assert Inspector.assigns(app, window: number).name == "Bob"
    assert Inspector.assigns(app, window: window.id).name == "Ada"

    assert_raise ArgumentError, ~r/no window #{nobody}; there is :main, "#{number}"/, fn ->
      Inspector.assigns(app, window: nobody)
    end
  end

  describe "events" do
    test "are listed with their tags, and what failed", %{window: window, app: app} do
      Inspector.events(app)
      change(window, :name, "Eve")
      click(window, {:enter, "Eve"}, modifiers: [:shift])
      assert_raise RuntimeError, fn -> click(window, :raise) end
      assert_raise RuntimeError, fn -> click(window, :nobody) end

      id = window.id

      assert [
               %{type: :change, event: :name, value: "Eve", window_id: ^id},
               %{type: :click, event: {:enter, "Eve"}, value: %{modifiers: [:shift]}},
               %{type: :click, event: :raise, error: raised} = click,
               %{event: :nobody, error: "no clause of handle_info/2 matches it"}
             ] = Inspector.events(app)

      # As the log says it, in development in full.
      assert raised =~ "(RuntimeError) SECRET"
      refute is_map_key(click, :value)
    end

    test "never show what was typed into a masked field", %{window: window, app: app} do
      Inspector.events(app)
      change(window, {:secret, 1}, "hunter2")
      assert [%{event: {:secret, 1}, value: "[masked]"}] = Inspector.events(app)
    end

    # The tag is in no tree any more by the time the window gets to the event.
    test "nor if the field's tag has changed since, or the handler raised", %{
      window: window,
      app: app
    } do
      Inspector.events(app)
      {:ok, screen} = Hob.Test.Native.screen(app)
      typed = &{:masked, {:change, {:secret, &1}, "hunter2"}}

      log =
        capture_log(fn ->
          {_answer, failures} =
            Hob.Test.Native.perform(
              screen,
              window.id,
              {:events, [typed.(7), typed.(:raise)]},
              5_000
            )

          assert [
                   {_id, {:unhandled, {:masked, _event}}},
                   {_, {:failed, :handle_info, [{:masked, _}], _}}
                 ] = failures
        end)

      assert log =~ "handle_info/2 failed"
      refute log =~ "hunter2"

      assert [%{event: {:secret, 7}, value: "[masked]"}, %{value: "[masked]", error: error}] =
               events = Inspector.events(app)

      assert error =~ "RuntimeError"
      refute inspect(events) =~ "hunter2"
    end

    @tag :tmp_dir
    test "that failed say why now, and only what failed in a file", %{
      window: window,
      app: app,
      tmp_dir: tmp
    } do
      {:ok, trace} = Trace.start(app, path: tmp, screenshots: false)

      # Its message has the assigns' name in it, as one in an app may have what was typed.
      code = """
      window = %Hob.Test.Window{windows: runtime, id: #{window.id}, name: :main}
      try do Hob.Test.click(window, :raise) rescue _error -> :raised end
      Hob.Inspector.events(runtime, 1)
      """

      assert Trace.run(trace, "eval", %{"code" => code}).result =~ "(RuntimeError) SECRET"
      [raised] = Trace.run(trace, "events", %{"limit" => 1})
      assert raised.error =~ "(RuntimeError) SECRET"
      logged = Trace.run(trace, "logs", %{"level" => "error"})
      assert Enum.any?(logged, &(&1.message =~ "(RuntimeError) SECRET"))
      Trace.stop(trace)

      assert {:ok, %{steps: [_eval, events, logs]}} = Trace.read(tmp)
      assert [%{"error" => error}] = events["result"]
      assert error =~ "RuntimeError (message withheld"
      assert error =~ "windows_test.exs"
      assert inspect(logs["result"]) =~ "message withheld"

      for file <- ["trace.jsonl", "index.html", "flow.json"],
          do: refute(File.read!(Path.join(tmp, file)) =~ ~r/\(RuntimeError\) SECRET/)

      {:ok, flow} = Flow.parse([%{"cmd" => "eval", "args" => %{"code" => code}}], "raises")
      assert %{passed: false, health: %{findings: [%{message: message}]}} = Flow.run(app, flow)
      assert message =~ "message withheld"
      refute message =~ "SECRET"
    end

    test "come to whoever subscribed, with a rising revision", %{window: window, app: app} do
      {:ok, %{windows: [%{root: %{assigns: %{tries: 0}}}]}, revision} =
        Runtime.subscribe_snapshot(app)

      click(window, {:enter, "Ada"})

      assert_receive {:hob, ^app,
                      %Runtime.Update{revision: next, events: [event], snapshot: snapshot}}

      assert next > revision
      assert event == %{type: :click, event: {:enter, "Ada"}, window_id: window.id}
      assert [%{root: %{assigns: %{tries: 1}}}] = snapshot.windows

      close_window(window)
      assert_receive {:hob, ^app, %Runtime.Update{snapshot: %{windows: []}}}
      Runtime.unsubscribe(app)
    end

    test "announcements and coverage see them too", %{window: window, app: app} do
      Inspector.announcements(app)
      Coverage.start(app)
      click(window, {:enter, "Ada"})

      assert %{announcements: [%{text: "Tries: 1", window: id}]} =
               Inspector.announcements(app, window: :main)

      assert id == window.id
      assert %{"views" => [%{"events" => events}]} = Coverage.stop(app)
      assert %{"handled" => 1} = Enum.find(events, &(&1["event"] == ~s({:enter, "Ada"})))
      assert %{"handled" => 0} = Enum.find(events, &(&1["event"] == ":nobody"))
    end
  end

  test "opened lists what a window handed to the system, and forgets it on request", %{
    window: window,
    app: app
  } do
    # The inspector listens from its first use, or with HOB_INSPECT=1 from the first window.
    assert Inspector.opened(app).opened == []
    send_view(window, {:open, "https://example.com/1"})
    send_view(window, {:open, "file:///refused"})
    send_view(window, {:open, "https://example.com/2"})

    assert [
             %{kind: :url, target: "https://example.com/1"},
             %{kind: :url, target: "https://example.com/2"}
           ] = Inspector.opened(app).opened

    assert [_, _] = Inspector.opened(app, clear: true).opened
    assert Inspector.opened(app).opened == []
  end

  test "close asks the window", %{app: app} do
    # The stand-in has no close button to press.
    assert_raise ArgumentError, ~r/close failed: :unsupported/, fn -> Inspector.close(app) end
  end

  test "its helper may die, and the app goes on", %{app: app} do
    Inspector.windows(app)
    %{display: helper} = Runtime.tools(app)
    monitor = Process.monitor(helper)
    Process.exit(helper, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^helper, :killed}
    assert [%{name: :main}] = Inspector.windows(app)
    refute Runtime.tools(app).display == helper
  end

  test "a call nobody knows is still only logged", %{app: app} do
    assert capture_log(fn ->
             catch_exit(GenServer.call(app, {:sneeze, 1}, 20))
             catch_exit(GenServer.call(app, :sneeze, 20))
           end) =~ "Hob.Windows was sent a call it doesn't know"

    assert Windows.whereis(app, :main)
  end

  describe "with inspection on" do
    setup do
      before = Application.get_env(:hob, :inspect, false)
      Application.put_env(:hob, :inspect, true)
      on_exit(fn -> Application.put_env(:hob, :inspect, before) end)
    end

    test "the endpoint opens with the first window, and mix hob.inspect finds it" do
      windows = start_supervised!({Windows, native: Hob.Test.Native, name: Login.Windows})
      {:ok, _id, _pid} = Windows.open(windows, :main, Login, %{name: "Eve"}, title: "In")

      assert {:ok, endpoint} = eventually(fn -> Client.endpoint(app: "Login.Windows") end)

      assert {:ok, [%{"name" => "main", "title" => "In"}]} =
               Client.request(endpoint, "windows", %{})

      assert {:ok, %{"name" => "Eve"}} = Client.request(endpoint, "assigns", %{window: "main"})

      assert {:ok, %{"result" => ":main"}} =
               Client.request(endpoint, "eval", %{code: "hd(Hob.Windows.list(runtime)).name"})

      :ok = stop_supervised(Windows)
      assert {:error, _gone} = eventually(fn -> Client.endpoint(app: "Login.Windows") end, :error)
    end
  end

  defp node(nodes, id) when is_list(nodes), do: Enum.find_value(nodes, &node(&1, id))
  defp node(%{id: id} = node, id), do: node
  defp node(node, id), do: node(node[:children] || [], id)

  # An endpoint is a file: nobody is told of it.
  defp eventually(look, wanted \\ :ok, tries \\ 100) do
    case look.() do
      result when elem(result, 0) == wanted or tries == 0 -> result
      _other -> Process.sleep(20) && eventually(look, wanted, tries - 1)
    end
  end
end
