defmodule GettingStarted.Form do
  @moduledoc false
  use Hob.Window, title: "Profile", size: {460, 320}

  import Hob.UI

  @impl true
  def mount(_args, _session, socket),
    do: {:ok, assign(socket, name: "Ada Lovelace", notify: true, error: nil, status: "Saved")}

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full gap-4 p-4 bg-white">
      <.field label="Display name" required error={@error}>
        <.input id="name" label="Display name" value={@name} on_change={:name} on_submit={:save} />
      </.field>
      <.switch id="notify" checked={@notify} on_change={:notify}>Desktop notifications</.switch>
      <div class="flex items-center gap-2">
        <.button id="save" variant="primary" on_click={:save}>Save</.button>
        <text class="text-sm text-slate-500">{@status}</text>
      </div>
    </div>
    """
  end

  @impl true
  def handle_info({:change, field, value}, socket) when field in [:name, :notify],
    do: {:noreply, assign(socket, [{field, value}, error: nil, status: "Not saved yet"])}

  def handle_info({:click, :save, _info}, socket), do: {:noreply, save(socket)}
  def handle_info({:submit, :save, _name}, socket), do: {:noreply, save(socket)}

  defp save(socket) do
    if String.trim(socket.assigns.name) == "",
      do: assign(socket, error: "Enter a display name.", status: "Not saved"),
      else: assign(socket, error: nil, status: "Saved")
  end
end
