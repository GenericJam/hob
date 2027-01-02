defmodule Hob.Inspector.DialogAnswers do
  @moduledoc false
  # The answers an agent queued for the next dialogs for files of a `Hob.Windows`
  # (`Hob.Inspector.file_chooser/3`). A window takes one itself as it asks, and so waits for nobody.

  alias Hob.Inspector.AppTable

  @type answer :: {:ok, [binary()]} | :cancelled

  @doc "Queues an answer for the next dialog of any window of `windows`."
  @spec queue(pid(), answer()) :: :ok
  def queue(windows, answer),
    do: AppTable.put(__MODULE__, windows, System.unique_integer([:monotonic]), answer)

  @doc "The answers that no dialog has taken, the oldest first."
  @spec queued(pid()) :: [answer()]
  def queued(windows),
    do: for({_number, answer} <- AppTable.entries(__MODULE__, windows), do: answer)

  @doc "Drops them all."
  @spec clear(pid()) :: :ok
  def clear(windows) do
    for {number, _answer} <- AppTable.entries(__MODULE__, windows),
        do: AppTable.take(__MODULE__, windows, number)

    :ok
  end

  @doc "Takes the oldest answer out. Two windows that ask at once never get the same one."
  @spec take(pid()) :: {:ok, answer()} | :none
  def take(windows) do
    with [{number, _answer} | _newer] <- AppTable.entries(__MODULE__, windows),
         :none <- AppTable.take(__MODULE__, windows, number) do
      take(windows)
    else
      [] -> :none
      {:ok, answer} -> {:ok, answer}
    end
  end
end
