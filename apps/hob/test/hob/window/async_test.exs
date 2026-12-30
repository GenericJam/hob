defmodule Hob.Window.AsyncTest do
  use ExUnit.Case, async: true

  alias Hob.Window.Async

  # The race `cancel/3` guards against: the result is sent after the flush, before the runner
  # sees the signal to stop. mob measured it in 273 of 300,000 cancels.
  test "a result that crosses a cancel is dropped" do
    tasks = Async.start(%{}, :work, fn -> Process.sleep(:infinity) end)
    %{work: %{token: token}} = tasks
    tasks = Async.cancel(tasks, :work, :changed_my_mind)

    assert Async.handle_message({Async, token, {:ok, :late}}, tasks) == :dropped

    assert_receive {Async, _token, {:exit, :changed_my_mind}} = message

    assert {:deliver, :work, {:exit, :changed_my_mind}, none} =
             Async.handle_message(message, tasks)

    assert none == %{}
  end

  test "messages that are not about a task are left to the window" do
    tasks = Async.start(%{}, :work, fn -> :done end)
    monitor = make_ref()

    for message <- [:other, {:EXIT, self(), :normal}, {:DOWN, monitor, :process, self(), :gone}] do
      assert Async.handle_message(message, tasks) == :unknown
    end

    assert_receive {Async, _token, {:ok, :done}} = message
    assert {:deliver, :work, {:ok, :done}, _tasks} = Async.handle_message(message, tasks)
  end
end
