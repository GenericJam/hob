defmodule Hob.Window.MenusTest do
  # Hob.Windows and Hob.Menu together, with nothing between them replaced.
  # Not async: the stand-in for the native side has a name.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Hob.Menu, only: [item: 2, item: 3]

  alias Hob.Menu
  alias Hob.Socket
  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.Windows

  @moduletag :capture_log
  @private "Letter to the doctor"

  setup do
    start_supervised!({Fake, subscriber: self()})
    :ok
  end

  defp start(options), do: start_supervised!({Windows, [native: Fake] ++ options})

  defp labels(entries) do
    Enum.flat_map(entries, fn
      %{items: items, label: label} -> [label | labels(items)]
      %{label: label} -> [label]
      _separator -> []
    end)
  end

  test "a bad item costs the window neither its menus nor itself, and its label isn't logged" do
    windows = start(app_name: "Notes")

    menus = fn _assigns ->
      [
        {"File",
         [
           item("Save", :save, key: "primary-s"),
           item(@private <> "\n", {:open, 1}),
           item(@private, nil),
           item("Print", :print, key: "primary-s")
         ]}
      ]
    end

    log =
      capture_log(fn ->
        assert {:ok, id, _pid} = Windows.open(windows, :note, Scripted, %{menus: menus})
        assert_receive {:hob_fake, :open, ^id, %{menus: normal}, 0}

        shown = labels(normal)
        assert "Save" in shown
        assert "Print" in shown
        assert "About Notes" in shown
        # The line break became a space; the item without a tag is gone.
        assert Enum.filter(shown, &(&1 =~ @private)) == [@private <> " "]
        assert Menu.lookup_shortcut(normal, "primary-s") == {:ok, :save}
      end)

    for {place, kind} <- [
          {"0 > 1", :label_unprintable},
          {"0 > 2", :bad_tag},
          {"0 > 3", :shortcut_taken}
        ],
        do: assert(log =~ "#{kind}, at #{place} counted from 0. #{Menu.explain(kind)}")

    refute log =~ @private
  end

  test "menus follow the assigns, and are read again only when their description changes" do
    test = self()

    windows =
      start(
        read_menus: fn described ->
          send(test, {:read, described})
          Menu.normalize(described, system: :linux)
        end
      )

    menus = &[{"File", [item("Save", :save, disabled: &1.saved)]}]
    args = %{menus: menus, saved: true, text: ""}
    {:ok, id, _pid} = Windows.open(windows, :note, Scripted, args)
    assert_received {:read, _described}
    assert_received {:hob_fake, :open, ^id, %{menus: opened}, 0}
    assert Menu.lookup_path(opened, [0, 0]) == {:ok, :save}

    Fake.push(id, {:change, :text, "a"})
    assert_receive {:hob_fake, :update, ^id, %{tree: %{text: "a"}, menus: ^opened}, 1}
    refute_received {:read, _described}

    Fake.click(id, &Socket.assign(&1, :saved, false))
    assert_receive {:hob_fake, :update, ^id, %{menus: [%{items: [save | _rest]} | _menus]}, 2}
    assert_received {:read, _described}
    refute save.disabled
  end
end
