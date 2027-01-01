# Ctrl+J hides and shows what has the focus, for `os_a11y_atspi_e2e_test.exs`.
defmodule Hob.TestSupport.HiddenFocus do
  use Hob.Window, title: "Hidden focus", size: {480, 480}

  alias Hob.UI

  @hidden [
    itself: "hidden",
    itself: "invisible",
    box: "hidden",
    box: "invisible"
  ]

  @impl Hob.Window
  def mount(_args, _session, socket), do: {:ok, assign(socket, step: 0, text: "")}

  # Every other step shows all.
  @impl Hob.Window
  def render(assigns) do
    hidden = if rem(assigns.step, 2) == 1, do: Enum.at(@hidden, div(assigns.step, 2))

    assigns =
      Map.merge(assigns, %{
        itself: if(match?({:itself, _}, hidden), do: elem(hidden, 1)),
        box: if(match?({:box, _}, hidden), do: elem(hidden, 1))
      })

    ~HOB"""
    <div class="flex flex-col w-full h-full gap-2 p-4">
      <text>Step {@step}</text>
      <div class={["flex flex-col gap-2", @box]}>
        <UI.input id="field" label="Field" value={@text} class={@itself} on_change={:text} />
        <UI.button id="button" label="Button" class={@itself} on_click={:nothing} />
        <UI.virtual_list id="list" label="List" item_height={30} class={["h-24", @itself]} on_change={:nothing}>
          <UI.virtual_list_item id="row"><text>Row one</text></UI.virtual_list_item>
        </UI.virtual_list>
      </div>
    </div>
    """
  end

  @impl Hob.Window
  def shortcuts(_assigns), do: [{"primary-j", :next}, {"primary-k", :again}]

  @impl Hob.Window
  def handle_info({:click, :next, _info}, socket),
    do: {:noreply, update(socket, :step, &(&1 + 1))}

  def handle_info({:click, :again, _info}, socket), do: {:noreply, assign(socket, step: 0)}
  def handle_info({:change, :text, text}, socket), do: {:noreply, assign(socket, text: text)}
  def handle_info({_event, :nothing, _info}, socket), do: {:noreply, socket}
end

{:ok, _windows} =
  with {:ok, windows} <- Hob.Windows.start_link(native: Hob.Native.GPUI),
       {:ok, _id, _pid} <- Hob.Windows.open(windows, :main, Hob.TestSupport.HiddenFocus),
       do: {:ok, windows}

Process.sleep(:infinity)
