defmodule GettingStarted.HelloWindow do
  @moduledoc false
  use Hob.Window, title: "Hello", size: {420, 240}

  @impl true
  def render(_assigns) do
    ~HOB"""
    <div class="flex w-full h-full items-center justify-center bg-white">
      <text class="text-2xl font-semibold">Hello, hob</text>
    </div>
    """
  end
end
