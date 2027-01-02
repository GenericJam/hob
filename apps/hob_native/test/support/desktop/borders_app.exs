# The app Hob.Native.PlaceWithBorderE2ETest drives: boxes of 100 by 40, one below the other, each with
# another border.

defmodule Hob.TestSupport.BordersApp.View do
  use Hob.View

  @impl Hob.View
  def render(_assigns) do
    ~HOB"""
    <div id="page" class="relative w-full h-full bg-white">
      <div id="all" class="absolute left-[10px] top-[10px] w-[100px] h-[40px] border-2 border-black">
        <div id="inside" class="w-full h-full bg-[#eeeeee]" />
      </div>
      <div id="below" class="absolute left-[10px] top-[60px] w-[100px] h-[40px] border-b-4 border-black" />
      <div id="cut" class="absolute left-[10px] top-[110px] w-[100px] h-[40px] border-2 border-black overflow-hidden" />
      <div id="scrolls" class="absolute left-[10px] top-[160px] w-[100px] h-[40px] border-2 border-black overflow-y-auto">
        <div class="shrink-0 h-[200px]" />
      </div>
      <div id="hovered" class="absolute left-[10px] top-[210px] w-[100px] h-[40px] border-2 border-black hover:border-[#ff0000]" />
      <button id="pressed" phx-click="pressed" class="absolute left-[10px] top-[260px] w-[100px] h-[40px] border-2 border-black">Go</button>
      <div class="absolute left-[10px] top-[310px] w-[100px] h-[40px] border-2 border-black">
        <Hob.UI.button id="control" label="Fills it" class="w-full h-full" phx-click="pressed" />
      </div>
    </div>
    """
  end

  @impl Hob.View
  def handle_event(_event, _value, assigns), do: {:noreply, assigns}
end

defmodule Hob.TestSupport.BordersApp do
  use Hob.Application

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window System.fetch_env!("HOB_HEADLESS_E2E_TITLE") do
         size(300, 400)
         root(Hob.TestSupport.BordersApp.View)
       end
     ]}
  end
end

# The supervisor is linked to the process running this script, which must stay alive.
{:ok, _supervisor} =
  Supervisor.start_link(
    [{Hob.TestSupport.BordersApp, display_opts: [name: Hob.TestSupport.BordersApp.Display]}],
    strategy: :one_for_one
  )

Process.sleep(:infinity)
