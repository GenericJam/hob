defmodule Examples.HobCheck.Results do
  @moduledoc "One line for each answer and each text the app received, in a file to hand over."

  @spec write(Path.t(), String.t(), term()) :: :ok
  def write(path, what, value) do
    at = NaiveDateTime.to_string(NaiveDateTime.local_now())
    File.write!(path, "#{at} #{what}: #{inspect(value, printable_limit: :infinity)}\n", [:append])
  end
end

defmodule Examples.HobCheck.View do
  @moduledoc "The steps on the left, and on the right what to try them on."

  use Hob.View

  alias Examples.HobCheck.Results
  alias Hob.UI
  alias Hob.UI.Overlay

  @impl Hob.View
  def render(assigns) do
    ~HOB"""
    <div class="flex grow flex-row gap-6 p-6">
      <div class="flex flex-col w-[600px] gap-2">
        <text class="text-xl font-semibold">Hob check</text>
        {for {step, number} <- Enum.with_index(assigns.steps, 1), do: step(step, number, assigns.answers)}
      </div>
      <div class="flex flex-col w-[420px] gap-2">
        <text class="text-2xl">{assigns.clock}</text>
        <text class="text-sm font-semibold">One line</text>
        <UI.input id="single" label="One line" value={assigns.single} phx-change="typed:single" />
        <text class="text-sm font-semibold">Several lines</text>
        <UI.input id="multi" label="Several lines" value={assigns.multi} multiline={true} phx-change="typed:multi" class="h-[110px]" />
        <text class="text-sm">{"The app received: #{assigns.single} | #{assigns.multi}"}</text>
        <div class="flex gap-3">
          <UI.button id="open-dialog" label="Open dialog" phx-click="open" />
          <UI.button id="save" label="Save" variant="primary" phx-click="save" />
        </div>
        {notes(assigns.selected)}
        <text class="text-sm font-semibold">Anything odd? Write it here</text>
        <UI.input id="remarks" label="Anything odd? Write it here" value={assigns.remarks} multiline={true} phx-change="typed:remarks" class="h-[90px]" />
        <text class="text-sm">{"Your answers are kept in #{assigns.results}"}</text>
        <Overlay.dialog id="dialog" open={assigns.open} title="Rename the note" width={380} phx-change="dialog">
          <:content>
            <div class="flex flex-col gap-3 p-2">
              <UI.input id="name" label="New name" value={assigns.name} phx-change="typed:name" />
              <UI.button id="rename" label="Rename" variant="primary" phx-click="close" />
            </div>
          </:content>
        </Overlay.dialog>
      </div>
    </div>
    """
  end

  defp step({id, title, text}, number, answers) do
    assigns = %{id: id, number: number, title: title, text: text, answer: answers[id]}

    ~HOB"""
    <div class="flex flex-col gap-1">
      <div class="flex items-center gap-2">
        <text class="font-semibold w-[150px]">{"#{assigns.number}. #{assigns.title}"}</text>
        <UI.button id={"#{assigns.id}-worked"} label={"Worked: #{assigns.number}"} variant={if assigns.answer == "worked", do: "primary", else: "secondary"} phx-click={"answer:worked:#{assigns.id}"} />
        <UI.button id={"#{assigns.id}-failed"} label={"Didn't: #{assigns.number}"} variant={if assigns.answer == "failed", do: "primary", else: "secondary"} phx-click={"answer:failed:#{assigns.id}"} />
      </div>
      <text class="text-sm">{assigns.text}</text>
    </div>
    """
  end

  defp notes(selected) do
    UI.virtual_list(%{
      id: "notes",
      label: "Notes",
      selected: selected,
      item_height: 32,
      "phx-change": "selected",
      class: "h-[180px]",
      children:
        for(
          number <- 1..60,
          do: UI.virtual_list_item(%{id: "note-#{number}", children: ["Note number #{number}"]})
        )
    })
  end

  @impl Hob.View
  def handle_event("answer:" <> answer, _event, assigns) do
    [answer, id] = String.split(answer, ":")
    Results.write(assigns.results, "answer to #{id}", answer)
    {:noreply, put_in(assigns.answers[id], answer)}
  end

  def handle_event("typed:" <> field, %{value: value}, assigns) do
    Results.write(assigns.results, "text in #{field}", value)

    case field do
      "single" -> {:noreply, %{assigns | single: value}}
      "multi" -> {:noreply, %{assigns | multi: value}}
      "remarks" -> {:noreply, %{assigns | remarks: value}}
      "name" -> {:noreply, %{assigns | name: value}}
    end
  end

  def handle_event("open", _event, assigns), do: {:noreply, %{assigns | open: true}}
  def handle_event("close", _event, assigns), do: {:noreply, %{assigns | open: false}}
  def handle_event("dialog", %{value: open}, assigns), do: {:noreply, %{assigns | open: open}}

  def handle_event("save", _event, assigns) do
    Hob.Runtime.announce(assigns.runtime, 1, "Saved, 3 notes")
    {:noreply, assigns}
  end

  def handle_event("selected", %{value: id}, assigns), do: {:noreply, %{assigns | selected: id}}

  @impl Hob.View
  def handle_info({:time, time}, assigns), do: {:noreply, %{assigns | clock: time}}
end

defmodule Examples.HobCheck.App do
  @moduledoc "Takes the `:steps`, the `:results` file and the `:runtime`'s name."

  use Hob.Application

  @impl Hob.Application
  def mount(args) do
    {:ok,
     [
       window "Hob check" do
         size(1110, 920)

         root(Examples.HobCheck.View,
           steps: Keyword.fetch!(args, :steps),
           results: Keyword.fetch!(args, :results),
           runtime: Keyword.fetch!(args, :runtime),
           answers: %{},
           clock: "",
           single: "",
           multi: "",
           remarks: "",
           name: "Untitled",
           selected: nil,
           open: false
         )
       end
     ]}
  end
end

defmodule Examples.HobCheck.Clock do
  @moduledoc """
  Shows the time, and writes down when much more than a second passed between two ticks: the
  computer slept.
  """

  use GenServer

  alias Examples.HobCheck.Results

  def start_link(opts), do: GenServer.start_link(__MODULE__, Map.new(opts))

  @impl GenServer
  def init(state) do
    Process.send_after(self(), :tick, 0)
    {:ok, Map.put(state, :last, System.os_time(:second))}
  end

  @impl GenServer
  def handle_info(:tick, state) do
    now = System.os_time(:second)

    if now - state.last > 10,
      do: Results.write(state.results, "seconds without a tick", now - state.last)

    time = Calendar.strftime(NaiveDateTime.local_now(), "%H:%M:%S")
    {:ok, _snapshot} = Hob.Runtime.send_view(state.runtime, 1, {:time, time})
    Process.send_after(self(), :tick, 1000)
    {:noreply, %{state | last: now}}
  end
end
