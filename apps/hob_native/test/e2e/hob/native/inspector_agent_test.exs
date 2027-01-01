defmodule Hob.Native.InspectorAgentE2ETest do
  use ExUnit.Case, async: false

  alias Hob.Inspector
  alias Hob.Inspector.Client
  alias Hob.TestSupport.Desktop

  import Hob.TestSupport.Desktop, only: [start_runtime!: 2]

  @moduletag :e2e
  @moduletag timeout: 60_000

  setup context do
    # Inspection on, as with HOB_INSPECT=1: the endpoint, held file dialogs, menus.
    endpoint =
      Path.join(System.tmp_dir!(), "hob-agent-#{System.unique_integer([:positive])}.json")

    System.put_env("HOB_INSPECT_FILE", endpoint)
    Application.put_env(:hob, :inspect, true)

    on_exit(fn ->
      Application.delete_env(:hob, :inspect)
      System.delete_env("HOB_INSPECT_FILE")
      File.rm(endpoint)
    end)

    {:ok, desktop: desktop} = Desktop.setup(context, [])
    %{desktop: desktop, endpoint: endpoint}
  end

  defmodule AgentView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full p-4 gap-3 bg-slate-900 text-white">
        <text_input id="title" class="w-[240px] h-[32px]" value={assigns.title} placeholder="Title" phx-change="titled" />
        <Hob.UI.checkbox id="copy" label="Send copy" checked={assigns.copy} phx-change="copied" />
        <Hob.UI.select
          id="language"
          label="Language"
          value={assigns.language}
          options={[{"Rust", "rust"}, {"Elixir", "elixir"}, {"Zig", "zig"}]}
          phx-change="language_changed"
        />
        <scroll id="list" class="flex flex-col h-[80px] w-[240px]">{Enum.map(1..20, &row/1)}</scroll>
        <text id="status">Picked: {assigns.picked}; File: {inspect(assigns.file)}</text>
        <Hob.UI.button id="ask" label="Ask" phx-click="ask" />
        <Hob.UI.Overlay.dialog id="ask-dialog" open={assigns.asking} title="Sure?" width={300} phx-change="ask_changed">
          <:content>
            <div class="flex gap-2">
              <Hob.UI.button id="ask-no" label="No" phx-click="answered-no" />
              <Hob.UI.button id="ask-yes" label="Yes" phx-click="answered-yes" />
            </div>
          </:content>
        </Hob.UI.Overlay.dialog>
      </div>
      """
    end

    defp row(n) do
      assigns = %{n: n}

      ~HOB"""
      <div id={"row-#{assigns.n}"} class="h-[30px] shrink-0" phx-click={"picked-#{assigns.n}"}><text>Row {assigns.n}</text></div>
      """
    end

    @impl Hob.View
    def handle_event("titled", %{value: title}, assigns),
      do: {:noreply, %{assigns | title: title}}

    def handle_event("copied", %{value: copy}, assigns), do: {:noreply, %{assigns | copy: copy}}

    def handle_event("language_changed", %{value: language}, assigns),
      do: {:noreply, %{assigns | language: language}}

    def handle_event("picked-" <> n, _event, assigns), do: {:noreply, %{assigns | picked: n}}

    def handle_event("opened", %{value: paths}, assigns), do: {:noreply, %{assigns | file: paths}}

    def handle_event("ask", _event, assigns), do: {:noreply, %{assigns | asking: true}}

    def handle_event("ask_changed", %{value: open}, assigns),
      do: {:noreply, %{assigns | asking: open}}

    def handle_event("answered-" <> answer, _event, assigns),
      do: {:noreply, %{assigns | asking: false, answer: answer}}
  end

  defmodule AgentApp do
    use Hob.Application

    @impl Hob.Application
    def mount(_args) do
      assigns = [
        title: "",
        copy: false,
        language: "rust",
        picked: nil,
        file: nil,
        asking: false,
        answer: nil
      ]

      {:ok,
       [
         window "Hob Inspector Agent E2E #{System.unique_integer([:positive])}" do
           size(420, 520)
           root(AgentView, assigns)
         end
       ]}
    end
  end

  test "an agent fills, checks, selects and scrolls to what it clicks, each verified",
       %{desktop: desktop} do
    runtime = start_runtime!(desktop, app: AgentApp)
    Inspector.settle(runtime)

    title = [role: "textbox", name: "Title"]
    assert %{value: "Invoice 7"} = Inspector.fill(runtime, title, "Invoice 7")
    assert Inspector.assigns(runtime).title == "Invoice 7"
    assert %{pass: true} = Inspector.expect(runtime, title, focused: true)
    assert %{value: ""} = Inspector.clear(runtime, "title")

    assert %{checked: true} = Inspector.check(runtime, role: "checkbox", name: "Send copy")
    assert Inspector.assigns(runtime).copy == true
    assert %{effect: %{verdict: "no action: already checked"}} = Inspector.check(runtime, "copy")

    assert %{value: "zig"} = Inspector.select_option(runtime, "language", "Zig")
    assert Inspector.assigns(runtime).language == "zig"

    # Row 15 is scrolled out of its list: hidden until the click scrolls it into view.
    assert [%{visible: false}] = Inspector.find(runtime, test_id: "row-15")
    Inspector.click(runtime, text: "Row 15", exact: true)
    assert [%{visible: true}] = Inspector.find(runtime, test_id: "row-15")
    assert %{pass: true} = Inspector.expect(runtime, "status", text: "Picked: 15")

    assert Inspector.aria_snapshot(runtime, within: "copy").snapshot ==
             "- checkbox \"Send copy\" #copy [checked]\n"
  end

  # Once a click didn't scroll "Row 15" into view (#91): an open select over the list took the
  # wheel, and after twenty turns nothing more was tried.
  test "a click scrolls to its target once what covered the list is gone", %{desktop: desktop} do
    runtime = start_runtime!(desktop, app: AgentApp)
    Inspector.click(runtime, "language")
    assert [_rust, _elixir, _zig] = Inspector.find(runtime, role: "option")

    assert_raise ArgumentError, ~r/Is something open over it\?/, fn ->
      Inspector.click(runtime, [text: "Row 15", exact: true], timeout: 300)
    end

    closing =
      Task.async(fn ->
        Process.sleep(3_000)
        Inspector.press(runtime, "escape")
      end)

    Inspector.click(runtime, [text: "Row 15", exact: true], timeout: 10_000)
    Task.await(closing)
    assert %{pass: true} = Inspector.expect(runtime, "status", text: "Picked: 15")
  end

  test "buttons inside an open dialog are clickable and the page behind it is not",
       %{desktop: desktop} do
    runtime = start_runtime!(desktop, app: AgentApp)
    Inspector.settle(runtime)

    Inspector.click(runtime, role: "button", name: "Ask")
    assert [%{id: "ask-dialog", title: "Sure?"}] = Inspector.dialogs(runtime)
    assert Inspector.aria_snapshot(runtime).snapshot =~ ~s(- button "Yes")

    # The page behind the dialog doesn't take input while it is open.
    assert_raise ArgumentError, ~r/dialog "Sure\?" #ask-dialog would take input/, fn ->
      Inspector.click(runtime, "copy", timeout: 300)
    end

    assert %{effect: %{verdict: "changed state"}} =
             Inspector.click(runtime, role: "button", name: "Yes")

    assert %{pass: true} = Inspector.expect(runtime, nil, assigns: [:answer], equals: "yes")
    assert Inspector.dialogs(runtime) == []
  end

  test "file dialogs and menus are answered and chosen at lib level, over the wire too",
       %{desktop: desktop, endpoint: endpoint} do
    runtime = start_runtime!(desktop, app: AgentApp)
    Inspector.settle(runtime)
    display = :sys.get_state(runtime).display
    [%{id: window_id}] = Hob.Runtime.snapshot!(runtime).windows

    :ok = Hob.Display.Native.set_menus(display, [{"File", [{"Open…", "open", "primary-o"}]}])

    assert [%{name: "File", items: [%{label: "Open…", command: "open"}]}] =
             Inspector.menus(runtime)

    assert %{events: events} = Inspector.menu(runtime, ["File", "Open…"])
    assert Enum.any?(events, &match?(%{type: :command, event: "open"}, &1)), inspect(events)

    # Answers queued over the wire are taken by the next prompts in order; no dialog opens.
    {:ok, wire} = Client.endpoint(file: endpoint)
    {:ok, queued} = Client.request(wire, "file_chooser", %{"paths" => ["/tmp/report.pdf"]})
    assert %{"queued" => [["/tmp/report.pdf"]]} = queued
    assert %{queued: [["/tmp/report.pdf"], nil]} = Inspector.file_chooser(runtime, :cancel)

    :ok = Hob.Display.Native.prompt_path(display, window_id, "opened", mode: :open)

    assert %{pass: true} =
             Inspector.expect(runtime, nil, assigns: [:file], equals: ["/tmp/report.pdf"])

    :ok = Hob.Display.Native.prompt_path(display, window_id, "opened", mode: :save)
    assert %{pass: true} = Inspector.expect(runtime, nil, assigns: [:file], equals: nil)
    assert %{queued: []} = Inspector.file_chooser(runtime)

    {:ok, %{"snapshot" => snapshot}} = Client.request(wire, "aria_snapshot", %{})
    assert snapshot =~ ~s(- textbox "Title" #title)
    assert snapshot =~ ~s(- combobox "Language" #language: rust)
  end
end
