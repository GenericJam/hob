defmodule Hob.Inspector.DialogAnswersTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Inspector.DialogAnswers

  property "answers are taken in the order they were queued, each app's its own" do
    check all steps <- list_of({member_of([0, 1]), member_of([:queue, :queue, :take, :clear])}) do
      apps = for _ <- 0..1, do: spawn(fn -> Process.sleep(:infinity) end)

      steps
      |> Enum.with_index()
      |> Enum.reduce(%{0 => [], 1 => []}, fn {{app, step}, number}, queued ->
        pid = Enum.at(apps, app)

        left =
          case {step, queued[app]} do
            {:queue, answers} ->
              DialogAnswers.queue(pid, {:ok, ["/#{number}"]})
              answers ++ [{:ok, ["/#{number}"]}]

            {:clear, _answers} ->
              DialogAnswers.clear(pid)
              []

            {:take, []} ->
              assert DialogAnswers.take(pid) == :none
              []

            {:take, [oldest | newer]} ->
              assert DialogAnswers.take(pid) == {:ok, oldest}
              newer
          end

        assert DialogAnswers.queued(pid) == left
        %{queued | app => left}
      end)

      Enum.each(apps, &Process.exit(&1, :kill))
    end
  end

  test "no two windows get the same answer" do
    for number <- 1..500, do: DialogAnswers.queue(self(), {:ok, ["/#{number}"]})
    app = self()

    taken =
      1..8
      |> Task.async_stream(fn _window -> take_all(app, []) end)
      |> Enum.flat_map(fn {:ok, answers} -> answers end)

    assert length(taken) == 500
    assert length(Enum.uniq(taken)) == 500
  end

  test "those of an app that has ended are dropped" do
    app = spawn(fn -> Process.sleep(:infinity) end)
    DialogAnswers.queue(app, :cancelled)
    Process.exit(app, :kill)
    assert dropped?(app, 100)
  end

  defp take_all(app, answers) do
    case DialogAnswers.take(app) do
      {:ok, answer} -> take_all(app, [answer | answers])
      :none -> answers
    end
  end

  defp dropped?(app, tries) do
    cond do
      DialogAnswers.queued(app) == [] -> true
      tries == 0 -> false
      true -> Process.sleep(20) && dropped?(app, tries - 1)
    end
  end
end
