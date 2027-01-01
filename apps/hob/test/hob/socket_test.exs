defmodule Hob.SocketTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Socket
  alias Hob.TestSupport.TestWindows.Minimal
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.TestSupport.WindowGenerators
  alias Hob.Window.Options

  test "assign, update, and assign_new transform assigns" do
    socket =
      Socket.new(Scripted, window_id: 1, name: :main)
      |> Socket.assign(:count, 1)
      |> Socket.assign(label: "hi", extra: true)
      |> Socket.update(:count, &(&1 + 4))
      |> Socket.assign_new(:count, fn -> 99 end)
      |> Socket.assign_new(:computed, fn -> :fresh end)

    assert socket.assigns == %{count: 5, label: "hi", extra: true, computed: :fresh}
  end

  # They are printed in status reports, so they mustn't be data.
  test "assign takes atoms as keys only" do
    socket = Socket.new(Scripted)

    for attrs <- [%{"SECRET" => 1}, [{"SECRET", 1}], %{1 => 2}] do
      error = assert_raise ArgumentError, fn -> Socket.assign(socket, attrs) end
      refute error.message =~ "SECRET"
    end
  end

  test "update raises KeyError when key is absent" do
    socket = Socket.new(Scripted)

    assert_raise KeyError, fn ->
      Socket.update(socket, :missing, & &1)
    end
  end

  test "start_async raises ArgumentError when window lacks handle_async/3" do
    socket = Socket.new(Minimal)

    assert_raise ArgumentError, ~r/handle_async\/3/, fn ->
      Socket.start_async(socket, :job, fn -> :ok end)
    end
  end

  test "window requests reject what the coordinator could not carry out" do
    socket = Socket.new(Scripted)

    assert_raise ArgumentError, fn -> Socket.open_window(socket, "", Scripted) end
    assert_raise ArgumentError, fn -> Socket.open_window(socket, nil, Scripted) end
    assert_raise ArgumentError, fn -> Socket.open_window(socket, :self, Scripted) end
    assert_raise ArgumentError, fn -> Socket.open_window(socket, :a, Scripted, %{}, [:no]) end
    assert_raise ArgumentError, fn -> Socket.open_window(socket, :a, Scripted, %{}, size: 1) end
    assert_raise ArgumentError, fn -> Socket.focus_window(socket, 0) end
    assert_raise ArgumentError, fn -> Socket.focus(socket, "") end
    assert_raise ArgumentError, fn -> Socket.focus(socket, :field) end
    assert_raise ArgumentError, fn -> Socket.close_window(socket, "") end
  end

  property "assigning any sequence of keys matches Map.merge and leaves __hob__ unchanged" do
    check all(
            pairs <- list_of({member_of([:a, :b, :c]), integer()}, max_length: 10),
            base = Socket.new(Scripted, window_id: 7, name: :prop)
          ) do
      updated = Enum.reduce(pairs, base, fn {k, v}, sock -> Socket.assign(sock, k, v) end)
      assert updated.assigns == Map.new(pairs)
      assert updated.__hob__ == base.__hob__
    end
  end

  property "assign_new evaluates its function only when the key is missing" do
    check all(
            initial <- map(list_of({member_of([:a, :b, :c]), integer()}), &Map.new/1),
            key <- member_of([:a, :b, :c, :d]),
            fallback <- integer()
          ) do
      socket = Socket.new(Scripted) |> Socket.assign(initial)

      result =
        Socket.assign_new(socket, key, fn ->
          if Map.has_key?(initial, key), do: flunk("should not run"), else: fallback
        end)

      expected = Map.put_new(initial, key, fallback)
      assert result.assigns == expected
    end
  end

  test "what can't be read aloud in an announcement is replaced, as in a shown text" do
    socket = Socket.announce(Socket.new(Scripted), <<"caf", 233, 0, "!">>)
    assert {[{:announce, "caf\uFFFD\uFFFD!", :polite}], _socket} = Socket.take_requests(socket)
  end

  test "a dialog or an announcement that can't be is refused where it is asked for" do
    socket = Socket.new(Scripted)

    for {message, ask} <- [
          {"open_files/3 needs a tag", &Socket.open_files(&1, nil)},
          {"unknown", &Socket.open_files(&1, :a, name: "x")},
          {"unknown", &Socket.save_file(&1, :a, multiple: true)},
          {":multiple of open_folders/3 must be true or false",
           &Socket.open_folders(&1, :a, multiple: 1)},
          {":start of save_file/3 must be a path", &Socket.save_file(&1, :a, start: "")},
          {"unknown", &Socket.open_folders(&1, :a, types: [])},
          {":types of open_files/3 must be a list", &Socket.open_files(&1, :a, types: ["pdf"])},
          {"no dot", &Socket.open_files(&1, :a, types: [{"PDF", [".pdf"]}])},
          {":types of", &Socket.open_files(&1, :a, types: [{"PDF", []}])},
          {":name of save_file/3 must be UTF-8", &Socket.save_file(&1, :a, name: <<255>>)},
          {":name of save_file/3 must be UTF-8", &Socket.save_file(&1, :a, name: "a\0b")},
          {"a text to announce", &Socket.announce(&1, "")},
          {"a text to announce", &Socket.announce(&1, :saved)}
        ] do
      error = assert_raise ArgumentError, fn -> ask.(socket) end
      assert error.message =~ message
    end

    path = <<"/caf", 0xE9>>
    asked = Socket.save_file(socket, :a, start: path, types: [{"C++", ["c++", "h"]}])

    assert {[{:ask_for_paths, :save_file, :a, %{start: ^path}}], _} =
             Socket.take_requests(asked)
  end

  property "requests are taken in the order they were made, and once" do
    fun = fn -> :ok end

    request =
      one_of([
        tuple({constant(:open_window), WindowGenerators.window_name()}),
        tuple({constant(:focus), string(:printable, min_length: 1)}),
        tuple({constant(:focus_window), WindowGenerators.window_name()}),
        tuple({constant(:close_window), WindowGenerators.window_name()}),
        tuple({constant(:start_async), resize(term(), 10)}),
        tuple({constant(:cancel_async), resize(term(), 10)})
      ])

    check all(requests <- list_of(request, max_length: 20)) do
      socket =
        Enum.reduce(requests, Socket.new(Scripted), fn
          {:open_window, name}, socket -> Socket.open_window(socket, name, Minimal)
          {:start_async, name}, socket -> Socket.start_async(socket, name, fun)
          {request, name}, socket -> apply(Socket, request, [socket, name])
        end)

      expected =
        Enum.map(requests, fn
          {:open_window, name} -> {:open_window, name, Minimal, %{}, Options.new!([])}
          {:start_async, name} -> {:start_async, name, fun, :stop}
          {:cancel_async, name} -> {:cancel_async, name, {:shutdown, :cancel}}
          request -> request
        end)

      assert {^expected, taken} = Socket.take_requests(socket)
      assert Socket.take_requests(taken) == {[], taken}
    end
  end
end
