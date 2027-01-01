defmodule Hob.Storage.Window do
  @moduledoc false
  # What is wrong with the data, and a button for each thing the person can do. `Hob.Storage.Start`
  # opens it, knows how far a choice is, and ends it when the problem is solved.

  use Hob.Window, size: {600, 420}

  alias Hob.Storage.Start

  # In bytes. The details can be long, and have some in them that aren't text.
  @longest 100_000

  @impl Hob.Window
  def mount(%{storage: storage, problem: problem}, _session, socket) do
    # After a crash the arguments are old. The answer says where things stand.
    :ok = Start.watch(storage)
    socket = if problem.kind == :updating, do: announce(socket, problem.title), else: socket

    {:ok,
     assign(socket,
       storage: storage,
       problem: problem,
       doing: problem.kind == :updating,
       step: nil,
       failed: false,
       closing: false,
       copied: false
     )}
  end

  @impl Hob.Window
  def render(assigns) do
    ~HOB"""
    <div class="flex grow flex-col w-full h-full gap-4 p-6 bg-background text-foreground">
      <text id="title" class="text-xl font-semibold">{@problem.title}</text>
      <scroll id="text" class="flex flex-1 flex-col min-h-0 w-full">
        <text>{@problem.text}</text>
      </scroll>
      <text :if={status(assigns)} id="status" class="font-semibold">{status(assigns)}</text>
      <text :if={@doing and step(@problem, @step) != nil} id="step">{step(@problem, @step)}</text>
      <div class="flex flex-wrap items-center gap-2">
        <button
          :for={{choice, label} <- if(@doing, do: [], else: @problem.choices)}
          id={"choice-#{choice}"}
          class="px-4 py-2 rounded-md bg-primary text-primary-foreground"
          on_click={{:choose, choice}}
        >
          <text>{label}</text>
        </button>
        {copy_button(assigns)}
      </div>
    </div>
    """
  end

  # hob itself has no clipboard, and can't depend on the controls, which depend on it. They are
  # there unless the app has chosen the library without them.
  defp copy_button(%{problem: %{kind: :updating}}), do: nil

  defp copy_button(%{problem: %{words: words}} = assigns) do
    if Code.ensure_loaded?(Hob.UI) and host() != :vanilla do
      # credo:disable-for-next-line Credo.Check.Refactor.Apply
      apply(Hob.UI, :button, [
        %{
          id: "copy",
          variant: "ghost",
          clipboard_text: details(assigns.problem),
          on_copy: :copied,
          label: if(assigns.copied, do: words.copied, else: words.copy)
        }
      ])
    end
  end

  defp details(problem),
    do: problem.detail |> String.replace_invalid() |> String.byte_slice(0, @longest)

  defp host, do: Application.get_env(:hob_native, Hob.Native, [])[:host]

  defp status(%{doing: true, closing: true, problem: problem}), do: problem.words.closing
  defp status(%{doing: true, problem: %{kind: :updating}}), do: nil
  defp status(%{doing: true, problem: problem}), do: problem.words.working
  defp status(%{failed: true, problem: problem}), do: problem.words.failed
  defp status(_assigns), do: nil

  # Not announced: a screen reader would talk all the time.
  defp step(_problem, nil), do: nil
  # "Step 1 of 1" tells nobody anything.
  defp step(_problem, {1, 1}), do: nil

  defp step(problem, {step, steps}) do
    problem.words.step
    |> String.replace("{step}", "#{step}")
    |> String.replace("{steps}", "#{steps}")
  end

  @impl Hob.Window
  def handle_info({:click, {:choose, choice}, _info}, socket) do
    :ok = Start.choose(socket.assigns.storage, socket.assigns.problem, choice)
    {:noreply, socket}
  end

  def handle_info({:copy, :copied, _info}, socket), do: {:noreply, assign(socket, copied: true)}

  def handle_info({:hob_storage, news}, socket) do
    before = socket.assigns
    copied = before.copied and news.problem == before.problem
    socket = assign(socket, Map.put(news, :copied, copied))
    {:noreply, say_news(socket, before)}
  end

  # The focus doesn't move to any of it, so a screen reader has to be told.
  defp say_news(socket, before) do
    now = socket.assigns
    status = status(now)

    cond do
      now.problem != before.problem and now.problem.kind != before.problem.kind ->
        announce(socket, now.problem.title)

      status != nil and status != status(before) ->
        announce(socket, status)

      true ->
        socket
    end
  end

  # A choice is never cut off: the app ends when it is done.
  @impl Hob.Window
  def handle_close(%{assigns: %{doing: true}} = socket) do
    :ok = Start.quit_when_done(socket.assigns.storage)
    socket = assign(socket, closing: true)
    {:stay, announce(socket, status(socket.assigns))}
  end

  def handle_close(socket), do: {:close, socket}
end
