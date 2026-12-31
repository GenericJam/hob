defmodule Hob.TestSupport.WindowHistory do
  @moduledoc """
  Checks the log `Hob.TestSupport.FakeNative` kept of a `Hob.TestSupport.TestWindows.Recorded` window.

  The log is replayed against a model of the window. The rules:

    * a drain takes everything queued, and comes only when the last one has been handled;
    * drained events are handled in order, each once, the close button included;
    * nothing else, a message or a close request from elsewhere, is handled in between;
    * no tree is sent while a drained event waits to be handled;
    * a tree shows what was handled so far, leaving out the events that failed, and going
      back over a state that can't be drawn, before a close is answered as before a tree;
    * a batch with an edit in it is answered with a tree, and no other unchanged tree is sent;
    * a tree the native side refused is sent again, or a newer one, and keeps the same rules;
    * a window that closes itself has handled everything, unless what it handled last closed
      it. One that is closed by the coordinator was killed, and may leave anything;
    * nothing happens after the window has closed, until it is opened again;
    * a window whose process was killed is kept, and the next one starts from nothing: what waited
      or came meanwhile is never handled, and its first tree counts it all the same.
  """

  @new %{
    open?: false,
    kept?: false,
    queued: [],
    unhandled: [],
    batch: [],
    last: nil,
    drained: 0,
    text: "",
    ticks: 0,
    shown: nil,
    answer_due?: false,
    refused?: false
  }

  @doc "Returns `:ok`, or what broke the rules and the log up to there."
  @spec check([Hob.TestSupport.FakeNative.log_entry()]) :: :ok | {:error, String.t(), list()}
  def check(log), do: check(log, @new, [])

  defp check([], model, seen) do
    cond do
      not model.open? -> :ok
      model.kept? -> broken("no process took the window over", seen)
      model.queued != [] -> broken("events were never drained", seen)
      model.unhandled != [] -> broken("drained events were never handled", seen)
      model.refused? -> broken("a refused tree was never sent again", seen)
      model.answer_due? -> broken("an edit was never answered", seen)
      contents(settle(model)) != model.shown -> broken("the last state isn't shown", seen)
      true -> :ok
    end
  end

  defp check([entry | rest], model, seen) do
    seen = [entry | seen]

    case step(entry, model) do
      %{} = model -> check(rest, model, seen)
      rule -> broken(rule, seen)
    end
  end

  defp broken(rule, seen), do: {:error, rule, Enum.reverse(seen)}

  defp step({:open, _frame}, %{open?: true}), do: "opened while open"

  defp step({:open, frame}, _model) do
    if frame.tree == contents(@new),
      do: %{@new | open?: true, shown: frame.tree},
      else: "opened with a state left over"
  end

  defp step(_entry, %{open?: false}), do: "something happened after the window closed"

  defp step({:keep, dropped}, %{queued: queued}) when dropped != queued,
    do: "a window was kept with something else than what was queued"

  defp step({:keep, dropped}, model),
    do: %{@new | open?: true, kept?: true, drained: model.drained + length(dropped)}

  defp step({:take_over, frame}, %{kept?: true} = model) do
    if frame.tree == contents(@new),
      do: %{model | kept?: false, shown: frame.tree},
      else: "taken over with a state left over"
  end

  defp step({:take_over, _frame}, _model), do: "taken over from a process"

  defp step({:close, [], :other}, %{kept?: true} = model), do: %{model | open?: false}
  defp step({:unheard, _event}, %{kept?: true} = model), do: model

  defp step(:focus, model), do: model

  defp step(_entry, %{kept?: true}), do: "something happened while no process had the window"

  defp step({:push, event}, model), do: %{model | queued: model.queued ++ [event]}

  defp step({:drain, _events}, %{unhandled: [_ | _]}),
    do: "drained again before the last batch was handled"

  defp step({:drain, _events}, %{answer_due?: true, refused?: false}),
    do: "an edit was not answered"

  defp step({:drain, events}, %{queued: queued}) when events != queued,
    do: "a drain did not take what was queued"

  defp step({:drain, events}, model) do
    %{
      settle(model)
      | queued: [],
        unhandled: events,
        drained: model.drained + length(events),
        answer_due?: model.answer_due? or Enum.any?(events, &match?({:change, _, _}, &1))
    }
  end

  defp step({:handled, answer}, %{unhandled: [{:window, :close_request} | rest]} = model)
       when answer in [:stay, :close],
       do: %{settle(model) | unhandled: rest, last: answer}

  defp step({:handled, answer}, %{unhandled: []} = model) when answer in [:stay, :close],
    do: %{settle(model) | last: answer}

  defp step({:handled, :tick}, %{unhandled: []} = model) do
    model = settle(model)
    %{model | ticks: model.ticks + 1, last: :tick}
  end

  defp step({:handled, n}, %{unhandled: [event | rest]} = model)
       when is_integer(n) do
    if number(event) == n,
      do: %{model | unhandled: rest, batch: model.batch ++ [event], last: event},
      else: "an event was handled out of order"
  end

  defp step({:handled, _what}, _model), do: "something was handled out of turn"

  defp step({sent, _frame, _drained}, %{unhandled: [_ | _]}) when sent in [:update, :refused],
    do: "a tree was sent before every drained event was handled"

  defp step({sent, _frame, drained}, model)
       when sent in [:update, :refused] and drained != model.drained,
       do: "a tree claims #{drained} events instead of #{model.drained}"

  defp step({sent, frame, _drained}, model) when sent in [:update, :refused] do
    model = settle(model)

    cond do
      frame.tree != contents(model) ->
        "a tree shows #{inspect(frame.tree)} instead of #{inspect(contents(model))}"

      frame.tree == model.shown and not model.answer_due? and not model.refused? ->
        "an unchanged tree was sent"

      sent == :refused ->
        %{model | refused?: true}

      true ->
        %{model | shown: frame.tree, answer_due?: false, refused?: false}
    end
  end

  defp step({:close, dropped, _by}, %{queued: queued}) when dropped != queued,
    do: "a close did not drop what was queued"

  defp step({:close, _dropped, :window}, %{unhandled: [_ | _]} = model) do
    if closes?(model.last),
      do: %{model | open?: false},
      else: "a window closed with drained events it had no reason not to handle"
  end

  defp step({:close, _dropped, _by}, model), do: %{model | open?: false}

  defp closes?(:close), do: true
  defp closes?({:click, {_n, {:close, _own}}, _info}), do: true
  defp closes?(_handled), do: false

  # The state goes back to before the first event of the batch it can't be drawn after. What
  # is left of the batch is kept in the text.
  defp settle(model) do
    typed =
      model.batch
      |> Enum.take_while(&(not match?({:click, {_n, :break}, _info}, &1)))
      |> Enum.map_join(fn
        {:change, :text, {_n, char}} -> char
        _event -> ""
      end)

    %{model | batch: [], text: model.text <> typed}
  end

  defp contents(model), do: Map.take(model, [:text, :ticks])

  defp number({:change, :text, {n, _char}}), do: n
  defp number({:click, {n, _action}, _info}), do: n
  defp number({:window, :close_request}), do: :close_request
end
