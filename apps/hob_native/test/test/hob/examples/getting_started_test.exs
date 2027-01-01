examples = Path.expand("../../../../../hob/examples/getting_started", __DIR__)
for file <- Path.wildcard(Path.join(examples, "support/*.exs")), do: Code.require_file(file)

defmodule Hob.Examples.GettingStartedTest do
  use Hob.Test, async: true

  @examples Path.wildcard(Path.join(examples, "*.exs"))

  test "every example opens a window that is there" do
    assert length(@examples) == 5

    for file <- @examples do
      [_all, name] = Regex.run(~r/:main, (GettingStarted[\w.]+)\)/, File.read!(file))
      assert %Hob.Test.Window{} = open_window!(Module.concat([name]))
    end
  end

  test "events: a click counts, and one with Shift ten times" do
    window = open_window!(GettingStarted.Events)
    window |> click({:add, 1}) |> click({:add, 1}, modifiers: [:shift]) |> click({:add, -1})
    assert assigns(window).count == 10
  end

  test "timer: runs, pauses and ends" do
    window = open_window!(GettingStarted.Timer, %{seconds: 2})
    click(window, :start)
    tick(window)
    assert %{left: 1, timer: {stopped, _ref}} = assigns(window)

    window |> click(:pause) |> send_view({:tick, stopped})
    assert %{left: 1, timer: nil} = assigns(window)

    click(window, :start)
    tick(window)
    assert %{left: 0, timer: nil} = assigns(window)
    assert find!(tree(window), id: "start").attrs.disabled
    assert %{left: 2} = window |> click(:reset) |> assigns()

    assert %{left: 60} = GettingStarted.Timer |> open_window!(%{seconds: 0}) |> assigns()
  end

  test "form: says what is missing, and saves" do
    window = open_window!(GettingStarted.Form)
    window |> change(:name, " ") |> click(:save)
    assert text(window) =~ "Enter a display name."

    window |> change(:name, "Grace") |> change(:notify, false)
    assert text(window) =~ "Not saved yet"
    dispatch(window, {:submit, :save, "Grace"})
    assert %{name: "Grace", notify: false, error: nil, status: "Saved"} = assigns(window)
  end

  test "windows: opens one for each note, and a note with text asks before it closes" do
    main = open_window!(GettingStarted.Windows.Main)
    note = main |> click({:open, "Ideas"}) |> window!({:note, "Ideas"})
    change(note, :text, "A boat")

    assert note == main |> click({:open, "Ideas"}) |> window!({:note, "Ideas"})
    assert assigns(note).text == "A boat"

    assert close_window(note) == :open
    assert text(note) =~ "lose the text"
    assert close_window(note) == :closed
  end

  # The second is over at once here.
  defp tick(window) do
    %{timer: {timer, ref}} = assigns(window)
    Process.cancel_timer(ref)
    send_view(window, {:tick, timer})
  end
end
