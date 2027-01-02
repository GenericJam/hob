# The app Hob.Native.TableScrollbarsE2ETest drives: a table of 200 by 150 that is wider and longer than
# that, with `scrollbar="always"` and without.

defmodule Hob.TestSupport.TableScrollbarsApp.View do
  use Hob.View

  alias Hob.UI

  @impl Hob.View
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-[10px] w-full h-full p-[10px] bg-white">
      {table("always", assigns.picked)}
      {table("none", assigns.picked)}
      <UI.code_viewer id="code" label="Code" item_height={20} class="w-[200px] h-[60px] shrink-0">
        {for n <- 1..10, do: UI.code_line(%{id: "line-#{n}", number: n, text: String.duplicate("word ", 30)})}
      </UI.code_viewer>
      <text id="picked">Picked {assigns.picked}</text>
    </div>
    """
  end

  defp table(scrollbar, picked) do
    assigns = %{scrollbar: scrollbar, picked: picked}

    ~HOB"""
    <UI.data_table
      id={@scrollbar}
      label={@scrollbar}
      scrollbar={@scrollbar}
      selected={@picked}
      item_height={30}
      header_height={30}
      phx-change="picked"
      class="w-[200px] h-[150px] shrink-0"
    >
      <UI.table_column id={"#{@scrollbar}-a"} label="A" width={120} />
      <UI.table_column id={"#{@scrollbar}-b"} label="B" width={120} />
      <UI.table_column id={"#{@scrollbar}-c"} label="C" width={120} />
      {for n <- 1..20, do: UI.table_row(%{id: "#{@scrollbar}-#{n}", children: ["a#{n}", "b#{n}", "c#{n}"]})}
    </UI.data_table>
    """
  end

  @impl Hob.View
  def handle_event("picked", %{value: id}, assigns), do: {:noreply, %{assigns | picked: id}}
end

defmodule Hob.TestSupport.TableScrollbarsApp do
  use Hob.Application

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window System.fetch_env!("HOB_HEADLESS_E2E_TITLE") do
         size(300, 440)
         root(Hob.TestSupport.TableScrollbarsApp.View, picked: nil)
       end
     ]}
  end
end

# The supervisor is linked to the process running this script, which must stay alive.
{:ok, _supervisor} =
  Supervisor.start_link(
    [
      {Hob.TestSupport.TableScrollbarsApp,
       display_opts: [name: Hob.TestSupport.TableScrollbarsApp.Display]}
    ],
    strategy: :one_for_one
  )

Process.sleep(:infinity)
