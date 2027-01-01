defmodule Hob.Windows.RestingPointerE2ETest do
  # What appears under a pointer that rests is drawn as hovered at once. It stayed so after the
  # pointer had gone, until something else drew the window (#111).
  use Hob.TestSupport.Desktop.WindowCase

  alias Hob.Inspector

  defmodule Next do
    # A click on the first button puts another thing in its place, as a dialog's next step does.
    use Hob.Window

    @impl Hob.Window
    def mount(%{kind: kind}, _session, socket), do: {:ok, assign(socket, kind: kind, next: false)}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="w-full h-full bg-white">
        <div :if={not @next} id="first" class="w-40 h-10 bg-white" on_click={:next}></div>
        <div :if={@next and @kind == :element} id="second" class="w-40 h-10 bg-white hover:bg-black"></div>
        <div :if={@next and @kind == :group} id="second" class="group w-40 h-10">
          <div class="w-40 h-10 bg-white group-hover:bg-black"></div>
        </div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, :next, _info}, socket),
      do: {:noreply, assign(socket, :next, true)}
  end

  @white {255, 255, 255}
  @black {0, 0, 0}

  for kind <- [:element, :group] do
    test "the hover of a new #{kind} under the pointer ends when the pointer goes", %{
      windows: windows
    } do
      {:ok, id, _pid} = open(windows, :next, Next, %{kind: unquote(kind)})
      Inspector.settle(windows, window: id)

      :ok = click_at(id, 40, 20, [])
      assert eventually(fn -> element(id, "second") end)
      Inspector.settle(windows, window: id)
      assert pixel(id, {40, 20}) == @black

      Inspector.hover(windows, [300, 200], window: id)
      Inspector.settle(windows, window: id)
      assert pixel(id, {40, 20}) == @white

      # And it comes back with the pointer.
      Inspector.hover(windows, [40, 20], window: id)
      Inspector.settle(windows, window: id)
      assert pixel(id, {40, 20}) == @black
    end
  end
end
