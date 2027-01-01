defmodule Hob.Windows.FileDialogsE2ETest do
  # The bus of the desktop is the VM's environment, so each test is a VM with a bus of its own.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.OwnVM

  # A window that runs `{:run, fun}` on its socket and tells the script the rest.
  @window """
  defmodule Asks do
    use Hob.Window

    @impl Hob.Window
    def render(_assigns), do: %Hob.Element{type: :div, attrs: [id: "all"]}

    @impl Hob.Window
    def handle_info({:run, fun}, socket), do: {:noreply, fun.(socket)}
    def handle_info(message, socket) when elem(message, 0) == :window, do: {:noreply, socket}

    def handle_info(message, socket) do
      send(socket.assigns.test, {:heard, socket.assigns.name, message})
      {:noreply, socket}
    end
  end

  open = fn windows, name ->
    {:ok, _id, pid} = Hob.Windows.open(windows, name, Asks, %{test: self(), name: name})
    fn fun -> send(pid, {:run, fun}) end
  end

  next = fn ->
    receive do
      {:heard, name, message} -> {name, message}
    after
      10_000 -> raise "nothing was heard"
    end
  end
  """

  # Also the driver, whose input the script writes the answers to.
  @portal """
  portal =
    Port.open({:spawn_executable, System.find_executable("cargo")}, [
      :binary,
      line: 1_024,
      args:
        ["run", "--quiet", "--manifest-path", System.fetch_env!("DRIVER"), "--"] ++
          String.split(System.fetch_env!("PORTAL"))
    ])

  line = fn ->
    receive do
      {^portal, {:data, {:eol, line}}} -> line
    after
      120_000 -> raise "the portal said nothing"
    end
  end

  # What was asked for, and the window it belongs to.
  ask = fn ->
    asked = line.()
    [with_parent, parent] = Regex.run(~r/ parent=(\\S*)/, asked)
    {String.replace(asked, with_parent, ""), parent}
  end

  answer = fn line -> Port.command(portal, line <> "\\n") end
  "ready" = line.()
  {:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI)
  """

  @tag x11()
  test "each dialog's answer comes with its tag, and the window goes on meanwhile" do
    assert run!("""
           run = open.(windows, :main)
           run.(&Hob.Socket.open_files(&1, {:pictures, 1}, multiple: true, button: "Import"))
           {"ask 1 open accept_label=Import directory=false modal=true multiple=true", _} = ask.()
           run.(&Hob.Socket.open_folders(&1, :folder))
           {"ask 2 open directory=true modal=true multiple=false", _} = ask.()
           run.(&Hob.Socket.save_file(&1, "save", start: "/srv", name: "é.txt"))
           {"ask 3 save current_folder=/srv current_name=é.txt modal=true", _} = ask.()

           run.(fn socket ->
             send(self(), :goes_on)
             socket
           end)

           {:main, :goes_on} = next.()

           answer.("3 0 file:///srv/new%20name.txt")
           {:main, {:save_file, "save", {:ok, ["/srv/new name.txt"]}}} = next.()
           answer.("2 1")
           {:main, {:open_folders, :folder, :cancelled}} = next.()
           answer.("1 0 file:///a/b.png file:///a/caf%E9.png")
           not_utf8 = <<"/a/caf", 0xE9, ".png">>
           {:main, {:open_files, {:pictures, 1}, {:ok, ["/a/b.png", ^not_utf8]}}} = next.()
           """) =~ "all as expected"
  end

  @tag x11()
  test "the types and the folder are passed on, and the dialog belongs to the window that asks" do
    assert run!("""
           a = open.(windows, :a)
           b = open.(windows, :b)
           Process.sleep(500)
           types = [{"Pictures", ["png", "jpg"]}, {"PDF", ["pdf"]}]
           # b has the focus.
           a.(&Hob.Socket.open_files(&1, :one, types: types, start: "/srv"))

           {"ask 1 open current_folder=/srv directory=false modal=true multiple=false " <>
              "type=PDF:*.[pP][dD][fF] type=Pictures:*.[pP][nN][gG],*.[jJ][pP][gG]", "x11:" <> of_a} = ask.()

           b.(&Hob.Socket.save_file(&1, :two, name: "a.pdf", types: [{"PDF", ["pdf"]}]))
           {"ask 2 save current_name=a.pdf modal=true type=PDF:*.[pP][dD][fF]", "x11:" <> of_b} = ask.()
           a.(&Hob.Socket.open_folders(&1, :three))
           {_, "x11:" <> ^of_a} = ask.()
           true = of_a != of_b
           """) =~ "all as expected"
  end

  @tag x11()
  test "an answer is all that was chosen, or says why not" do
    assert run!("""
           run = open.(windows, :main)
           for tag <- [1, 2, 3, 4] do
             run.(&Hob.Socket.open_files(&1, tag, multiple: true))
             ask.()
           end
           answer.("1 0 file:///a smb://nas/b file:///c")
           {:main, {:open_files, 1, {:error, text}}} = next.()
           true = text =~ "1 of 3 chosen files have no path on this computer"
           answer.("2 2")
           {:main, {:open_files, 2, {:error, _ended_by_itself}}} = next.()
           # The portal dies with two dialogs open.
           answer.("die")
           {:main, {:open_files, one, {:error, "the desktop's dialog has died"}}} = next.()
           {:main, {:open_files, other, {:error, _}}} = next.()
           [3, 4] = Enum.sort([one, other])
           """) =~ "all as expected"
  end

  @tag x11()
  test "the answer for a window that has closed or crashed goes to nobody" do
    assert run!("""
           run = open.(windows, :main)
           other = open.(windows, :other)
           run.(&Hob.Socket.open_files(&1, :first))
           "ask 1 " <> _ = line.()
           :ok = Hob.Windows.close(windows, :main)
           answer.("1 0 file:///a")

           other.(&Hob.Socket.open_files(&1, :before))
           "ask 2 " <> _ = line.()
           pid = Hob.Windows.whereis(windows, :other)
           Process.exit(pid, :kill)

           again = fn again ->
             case Hob.Windows.whereis(windows, :other) do
               new when is_pid(new) and new != pid -> new
               _ -> Process.sleep(20) && again.(again)
             end
           end

           new = again.(again)
           %{} = :sys.get_state(new)
           answer.("2 0 file:///b")
           send(new, {:run, &Hob.Socket.open_files(&1, :after)})
           "ask 3 " <> _ = line.()
           answer.("3 0 file:///c")
           {:other, {:open_files, :after, {:ok, ["/c"]}}} = next.()
           """) =~ "all as expected"
  end

  @tag x11()
  test "a window that came back hears the answer to what it asks at once" do
    assert run!("""
           open.(windows, :main)

           again = fn again, old ->
             case Hob.Windows.whereis(windows, :main) do
               new when is_pid(new) and new != old -> new
               _ -> Process.sleep(1) && again.(again, old)
             end
           end

           # Four are fewer than a window is restarted in a row. The portal answers before the window has drawn anything for its new process.
           heard =
             for n <- 1..4 do
               old = Hob.Windows.whereis(windows, :main)
               Process.exit(old, :kill)
               new = again.(again, old)
               send(new, {:run, &Hob.Socket.open_files(&1, n)})
               "ask " <> _ = line.()
               answer.("\#{n} 0 file:///a")

               receive do
                 {:heard, :main, {:open_files, ^n, {:ok, ["/a"]}}} -> n
               after
                 2_000 -> nil
               end
             end

           true = Enum.to_list(1..4) == heard || raise inspect(heard)
           """) =~ "all as expected"
  end

  @tag x11()
  test "without a portal the window is told why" do
    assert OwnVM.run!(
             @window <>
               """
               {:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI)
               run = open.(windows, :main)
               run.(&Hob.Socket.open_files(&1, :any))
               {:main, {:open_files, :any, {:error, reason}}} = next.()
               true = is_binary(reason) and reason != ""
               IO.puts("all as expected")
               System.halt(0)
               """,
             [{"DBUS_SESSION_BUS_ADDRESS", OwnVM.session_bus!()}]
           ) =~ "all as expected"
  end

  describe "what the system opens" do
    @describetag :tmp_dir

    @tag x11()
    test "a link and a file go to the portal, for the window that asks, and its answer comes back",
         %{
           tmp_dir: dir
         } do
      file = Path.join(dir, "a é.pdf")
      File.write!(file, "%PDF")

      assert run!("""
             file = #{inspect(file)}
             a = open.(windows, :a)
             b = open.(windows, :b)
             Process.sleep(500)
             link = "https://example.com/a%20b?c=d&e=$(f)"
             a.(&Hob.Socket.open_url(&1, link, tag: {:help, 1}))
             {asked, "x11:" <> of_a} = ask.()
             true = String.starts_with?(asked, "ask 1 uri " <> link)
             b.(&Hob.Socket.open_file(&1, file, tag: :export))
             {asked, "x11:" <> of_b} = ask.()
             true = String.starts_with?(asked, "ask 2 file " <> inspect(file))
             true = of_a != of_b

             answer.("2 2")
             {:b, {:open_file, :export, {:error, "the desktop has no program that opens it"}}} = next.()
             answer.("1 0")
             {:a, {:open_url, {:help, 1}, :ok}} = next.()

             # Somebody was asked for a program, and took none.
             a.(&Hob.Socket.open_url(&1, "mailto:a@example.com", tag: :mail))
             {"ask 3 uri mailto:a@example.com" <> _, _} = ask.()
             answer.("3 1")
             {:a, {:open_url, :mail, :ok}} = next.()

             a.(&Hob.Socket.open_url(&1, "https://example.com/", tag: :dies))
             ask.()
             answer.("die")
             {:a, {:open_url, :dies, {:error, "the desktop's portal has died"}}} = next.()
             """) =~ "all as expected"
    end

    @tag x11()
    test "a window that came back hears the answer to what it opens at once" do
      assert run!("""
             open.(windows, :main)

             again = fn again, old ->
               case Hob.Windows.whereis(windows, :main) do
                 new when is_pid(new) and new != old -> new
                 _ -> Process.sleep(1) && again.(again, old)
               end
             end

             # As for the dialogs, before the window has drawn anything for its new process.
             for n <- 1..4 do
               old = Hob.Windows.whereis(windows, :main)
               Process.exit(old, :kill)
               new = again.(again, old)
               send(new, {:run, &Hob.Socket.open_url(&1, "https://example.com/", tag: n)})
               "ask " <> _ = line.()
               answer.("\#{n} 0")
               {:main, {:open_url, ^n, :ok}} = next.()
             end
             """) =~ "all as expected"
    end

    @tag x11()
    test "a headless app opens nothing, and hears that it did" do
      assert run!(
               """
               run = open.(windows, :main)
               run.(&Hob.Socket.open_url(&1, "https://example.com/", tag: 1))
               {:main, {:open_url, 1, :ok}} = next.()
               run.(&Hob.Socket.show_file(&1, "/", tag: 2))
               {:main, {:show_file, 2, :ok}} = next.()

               receive do
                 {^portal, asked} -> raise inspect(asked)
               after
                 500 -> :ok
               end
               """,
               "file-portal file-manager",
               [{"HOB_HEADLESS", "1"}]
             ) =~ "all as expected"
    end

    @tag x11()
    test "a file is shown by the file manager on the bus", %{tmp_dir: dir} do
      file = Path.join(dir, "a b.txt")
      File.write!(file, "text")

      assert run!(
               """
               file = #{inspect(file)}
               run = open.(windows, :main)
               run.(&Hob.Socket.show_file(&1, file, tag: :show))
               shown = "show file://" <> URI.encode(file)
               ^shown = line.()
               {:main, {:show_file, :show, :ok}} = next.()
               """,
               "file-portal file-manager"
             ) =~ "all as expected"
    end

    @tag x11()
    test "without a file manager the portal shows the file", %{tmp_dir: dir} do
      file = Path.join(dir, "a b.txt")
      File.write!(file, "text")

      assert run!("""
             file = #{inspect(file)}
             run = open.(windows, :main)
             run.(&Hob.Socket.show_file(&1, file, tag: :show))
             {asked, "x11:" <> _} = ask.()
             true = String.starts_with?(asked, "ask 1 directory " <> inspect(file))
             answer.("1 0")
             {:main, {:show_file, :show, :ok}} = next.()
             """) =~ "all as expected"
    end

    @tag x11()
    test "without either xdg-open gets one argument, and that it started is the answer", %{
      tmp_dir: dir
    } do
      bin = Path.join(dir, "bin")
      File.mkdir!(bin)
      file = Path.join(dir, "a b;$(c).txt")
      File.write!(file, "text")
      stand_in = Path.join(bin, "xdg-open")

      File.write!(stand_in, """
      #!/bin/sh
      printf '%s|%s\\n' "$#" "$1" >> "$OPENED"
      case "$1" in
        *none) exit 3 ;;
        *stays) exec sleep 8 ;;
      esac
      """)

      File.chmod!(stand_in, 0o755)
      opened = Path.join(dir, "opened")

      assert OwnVM.run!(
               @window <>
                 """
                 {:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI)
                 file = #{inspect(file)}
                 run = open.(windows, :main)
                 run.(&Hob.Socket.open_url(&1, "https://example.com/?a=b&c", tag: 1))
                 {:main, {:open_url, 1, :ok}} = next.()
                 run.(&Hob.Socket.open_file(&1, file, tag: 2))
                 {:main, {:open_file, 2, :ok}} = next.()
                 run.(&Hob.Socket.show_file(&1, file, tag: 3))
                 {:main, {:show_file, 3, :ok}} = next.()
                 run.(&Hob.Socket.open_url(&1, "https://example.com/none", tag: 4))
                 # It ends with an error, which the BEAM can't see.
                 {:main, {:open_url, 4, :ok}} = next.()
                 # As where it stays for as long as the browser runs: nothing waits for it.
                 run.(&Hob.Socket.open_url(&1, "https://example.com/stays", tag: 5))
                 {:main, {:open_url, 5, :ok}} = next.()
                 Process.sleep(500)
                 IO.puts("all as expected")
                 System.halt(0)
                 """,
               [
                 {"DBUS_SESSION_BUS_ADDRESS", OwnVM.session_bus!()},
                 {"PATH", bin <> ":" <> System.fetch_env!("PATH")},
                 {"OPENED", opened}
               ]
             ) =~ "all as expected"

      assert opened |> File.read!() |> String.split("\n", trim: true) == [
               "1|https://example.com/?a=b&c",
               "1|" <> file,
               "1|" <> dir,
               "1|https://example.com/none",
               "1|https://example.com/stays"
             ]
    end
  end

  defp run!(script, portal \\ "file-portal", more \\ []) do
    env = [
      {"PORTAL", portal},
      {"DBUS_SESSION_BUS_ADDRESS", OwnVM.session_bus!()},
      {"DRIVER", Linux.driver_manifest()}
      | more
    ]

    OwnVM.run!(
      @window <> @portal <> script <> "\nIO.puts(\"all as expected\")\nSystem.halt(0)\n",
      env
    )
  end
end
