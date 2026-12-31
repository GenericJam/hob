defmodule GettingStarted.Events do
  @moduledoc false
  use Hob.Window, title: "Events", size: {420, 280}

  import Hob.UI

  @impl true
  def mount(_args, _session, socket), do: {:ok, assign(socket, count: 0)}

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full items-center justify-center gap-4 bg-white">
      <text class={["text-3xl font-semibold", @count < 0 && "text-red-600"]}>{@count}</text>
      <div class="flex gap-2">
        <.button id="less" on_click={{:add, -1}}>Less</.button>
        <.button id="more" variant="primary" on_click={{:add, 1}}>More</.button>
      </div>
      <text class="text-sm text-slate-500">With Shift it goes in steps of 10</text>
    </div>
    """
  end

  @impl true
  def handle_info({:click, {:add, number}, %{modifiers: [:shift]}}, socket),
    do: {:noreply, update(socket, :count, &(&1 + 10 * number))}

  def handle_info({:click, {:add, number}, _info}, socket),
    do: {:noreply, update(socket, :count, &(&1 + number))}
end
