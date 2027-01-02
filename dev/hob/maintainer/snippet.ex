defmodule Hob.Maintainer.Snippet do
  @moduledoc """
  Compiles a short example of a guide: a part of a template, some functions, or a few expressions.

  A guide leaves out where a variable or a function of the app comes from. So names it doesn't have are
  given to it. Everything else has to be right: the syntax, the attributes of elements and controls, and
  the functions of hob that it calls.
  """

  alias Hob.Maintainer.ControlCalls

  @variable ~r/undefined variable "(\w+)"/
  @function ~r"(?:undefined|has a) function (\w+)/(\d+)"

  @doc "The compiler's messages about `snippet`, without those about names the app would have."
  @spec problems(String.t()) :: [String.t()]
  def problems(snippet), do: problems(snippet, [], [])

  # The compiler tells of missing functions only once it has every variable.
  defp problems(snippet, variables, functions) do
    messages = compile(snippet, variables, functions)

    case {scan(@variable, messages) -- variables, scan(@function, messages) -- functions} do
      {[], []} ->
        messages ++ if(messages == [], do: ControlCalls.problems(snippet), else: [])

      {more, others} ->
        problems(snippet, variables ++ more, functions ++ others)
    end
  end

  defp scan(regex, messages) do
    messages
    |> Enum.flat_map(&Regex.scan(regex, &1, capture: :all_but_first))
    |> Enum.uniq()
  end

  defp compile(snippet, variables, functions) do
    source = """
    defmodule Hob.Maintainer.Snippet.Example#{System.unique_integer([:positive])} do
      import Hob.Template, only: [sigil_HOB: 2]
      import Hob.Test, only: [file_select: 4, file_cancel: 2]
      alias Hob.UI
      alias Hob.UI.Overlay
    #{body(snippet, Enum.concat(variables))}
    #{Enum.map_join(functions, "\n", &stub/1)}
    end
    """

    {result, diagnostics} = Code.with_diagnostics(fn -> compile_string(source) end)
    errors = for %{severity: :error, message: message} <- diagnostics, do: message

    case {result, errors} do
      {:ok, []} -> for %{message: message} <- diagnostics, message =~ "undefined", do: message
      {{:error, message}, []} -> [message]
      {_failed, errors} -> errors
    end
  end

  defp compile_string(source) do
    _modules = Code.compile_string(source, "snippet.ex")
    :ok
  rescue
    error in [
      ArgumentError,
      CompileError,
      MismatchedDelimiterError,
      SyntaxError,
      TokenMissingError
    ] ->
      {:error, Exception.message(error)}
  end

  # An example may have several elements, and a template has one.
  defp body("<" <> _ = template, variables),
    do: function(~s(~HOB"""\n<div>\n#{template}\n</div>\n"""), variables)

  defp body(code, variables) do
    if code =~ ~r/^defp? /m, do: code, else: function(code, variables)
  end

  defp function(code, variables) do
    arguments = Enum.uniq(["assigns" | variables])

    """
    def example(#{Enum.join(arguments, ", ")}) do
    #{code}
    end
    """
  end

  defp stub([name, arity]) do
    arguments = List.duplicate("_", String.to_integer(arity))
    "def #{name}(#{Enum.join(arguments, ", ")}), do: nil"
  end
end
