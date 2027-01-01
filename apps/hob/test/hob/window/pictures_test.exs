defmodule Hob.Window.PicturesTest do
  use ExUnit.Case, async: false

  alias Hob.Element
  alias Hob.Socket
  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.Window.Pictures
  alias Hob.Window.Tree
  alias Hob.Windows

  @size 1_000_000

  setup do
    start_supervised!({Fake, subscriber: self()})
    %{windows: start_supervised!({Windows, native: Fake})}
  end

  test "the pictures of a tree are found, however deep" do
    [one, two, three] = for _picture <- 1..3, do: %{picture() | handle: make_ref()}
    row = %Element{type: :div, children: [img(two), "text", img(nil), img(one)]}
    tree = Tree.encode(%Element{type: :div, children: [img(one), row]})

    assert Pictures.shown(tree) == MapSet.new([one.handle, two.handle])

    assert Pictures.collect_later?(
             Pictures.shown(tree),
             MapSet.new([one, two, three], & &1.handle)
           )

    refute Pictures.collect_later?(Pictures.shown(tree), Pictures.shown(tree))

    assert Pictures.shown({:editor, "text"}) == MapSet.new()
  end

  test "so are those a drag shows, on each element that can be dragged" do
    for type <- [:div, :list, :item] do
      page = %{picture() | handle: make_ref()}
      row = %Element{type: type, attrs: [id: "row", drag_id: "row", drag_image: page]}

      assert {type, Pictures.shown(Tree.encode(%Element{type: :div, children: [row]}))} ==
               {type, MapSet.new([page.handle])}
    end
  end

  test "a window that is never still lets go of a page it has replaced", %{windows: windows} do
    pid = open(windows)
    {:ok, ticks} = :timer.send_interval(20, pid, {:run, &tick/1})

    for _page <- 1..10 do
      %{handle: handle} = page = picture()
      send(pid, {:change, :page, page})

      assert_receive {:hob_fake, :update, _id, %{tree: %{children: [img]}}, _drained}
                     when img.attrs.raster.handle == handle,
                     5_000
    end

    assert eventually(fn -> held(pid) == 1 end)
    send(pid, {:change, :page, nil})
    assert eventually(fn -> held(pid) == 0 end)
    :timer.cancel(ticks)
  end

  test "a still window lets go of a picture it never showed", %{windows: windows} do
    pid = open(windows)
    send(pid, {:change, :next_page, picture()})
    assert eventually(fn -> held(pid) == 1 end)
    send(pid, {:change, :next_page, nil})
    assert eventually(fn -> held(pid) == 0 end)
  end

  defp open(windows) do
    render = fn assigns -> %Element{type: :div, children: [img(assigns.page)]} end

    {:ok, _id, pid} =
      Windows.open(windows, :main, Scripted, %{render: render, page: nil, ticks: 0})

    pid
  end

  defp tick(socket), do: Socket.assign(socket, :ticks, socket.assigns.ticks + 1)

  defp img(picture), do: %Element{type: :img, attrs: [raster: picture]}

  # A binary for a handle: unlike a reference, a process can be asked which it still holds.
  defp picture, do: %Hob.Picture{width: 500, height: 500, handle: :rand.bytes(@size)}

  defp held(pid) do
    {:binary, binaries} = Process.info(pid, :binary)
    Enum.count(binaries, &(elem(&1, 1) == @size))
  end

  defp eventually(condition, tries \\ 200) do
    cond do
      condition.() -> true
      tries == 0 -> false
      true -> Process.sleep(25) && eventually(condition, tries - 1)
    end
  end
end
