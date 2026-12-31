defmodule Hob.Template.Text do
  @moduledoc """
  White space in the text of a template, by the rule of HTML.

  White space that the template has between two parts is one space, a line break too. At the ends it is
  nothing. It joins the text before it, so it never becomes a child of its own, which would take a
  gap in a flex row. Between two elements it is only layout of the source. Text that comes from an
  expression stays as it is, and `nil` and `""` are nothing: a space on either side of them is one.

  A comment (`<!-- -->`) is nothing, and `&lt;`, `&gt;`, `&amp;`, `&quot;`, `&#39;`, `&apos;` and
  `&nbsp;` are the characters they stand for, in the text of the template alone.

  `Hob.Template` splits the text it reads with `split/1`. What stands between expressions is known
  only when they have run, so `resolve/1` then puts the spaces where they belong.
  """

  alias Hob.Element

  @space :__hob_space__
  @white_space ~r/[ \t\r\n\f]+/

  @doc "Stands for white space of the template until its neighbours are known."
  @spec space() :: atom()
  def space, do: @space

  @entities %{
    "&lt;" => "<",
    "&gt;" => ">",
    "&amp;" => "&",
    "&quot;" => ~s("),
    "&#39;" => "'",
    "&apos;" => "'",
    "&nbsp;" => "\u00A0"
  }

  @doc "Text of the template, or of an attribute in quotes, with its entities decoded."
  @spec decode(String.t()) :: String.t()
  def decode(text), do: String.replace(text, Map.keys(@entities), &Map.fetch!(@entities, &1))

  @doc """
  Text of the template without comments, and whether it ends inside one: an `<%= %>` cuts the text of a
  comment in two. `comment?` says whether it begins inside one.
  """
  @spec without_comments(String.t(), boolean()) :: {String.t(), boolean()}
  def without_comments(text, comment?), do: without_comments(text, comment?, "")

  defp without_comments(text, true, kept) do
    case String.split(text, "-->", parts: 2) do
      [_comment, rest] -> without_comments(rest, false, kept)
      [_comment] -> {kept, true}
    end
  end

  defp without_comments(text, false, kept) do
    case String.split(text, "<!--", parts: 2) do
      [text, rest] -> without_comments(rest, true, kept <> text)
      [text] -> {kept <> text, false}
    end
  end

  @doc "Text of the template as its words, with `space/0` where white space was at the ends."
  @spec split(String.t()) :: [String.t() | atom()]
  def split(""), do: []

  def split(text) do
    case String.split(text, @white_space) do
      [text] -> [text]
      parts -> parts |> Enum.reject(&(&1 == "")) |> Enum.join(" ") |> at_ends(parts)
    end
  end

  defp at_ends("", _parts), do: [@space]

  defp at_ends(words, parts) do
    before = if hd(parts) == "", do: [@space], else: []
    behind = if List.last(parts) == "", do: [@space], else: []
    before ++ [words | behind]
  end

  @doc "The children with each space where it belongs."
  @spec resolve([term()]) :: [term()]
  def resolve(children), do: resolve(children, [], false)

  defp resolve([@space | rest], done, _space?), do: resolve(rest, done, true)

  defp resolve([nothing | rest], done, space?) when nothing in [nil, ""],
    do: resolve(rest, done, space?)

  defp resolve([child | rest], done, true), do: resolve(rest, spaced(child, done), false)
  defp resolve([child | rest], done, false), do: resolve(rest, [child | done], false)
  defp resolve([], done, _space?), do: Enum.reverse(done)

  defp spaced(child, []), do: [child]

  defp spaced(child, [left | done]) do
    cond do
      text?(left) -> [child, "#{left} " | done]
      text?(child) -> [" #{child}", left | done]
      true -> [child, left | done]
    end
  end

  @doc """
  The text of children that are all text, as for a label. A `<text>` among them is text of its own,
  so a space sets it off.
  """
  @spec join([Element.child()]) :: String.t()
  def join(children),
    do: children |> parts() |> List.flatten() |> resolve() |> Enum.join() |> trim()

  # Not `String.trim/1`, which takes a non-breaking space too.
  defp trim(text), do: String.replace(text, ~r/\A[ \t\r\n\f]+|[ \t\r\n\f]+\z/, "")

  defp parts(children) do
    Enum.map(children, fn
      %Element{type: :text, children: inner} -> [@space, parts(inner), @space]
      text when is_binary(text) -> ends(text)
      other -> [other]
    end)
  end

  # `resolve/1` has put spaces on them by now.
  defp ends(text) do
    before = if String.starts_with?(text, " "), do: [@space], else: []
    behind = if String.ends_with?(text, " "), do: [@space], else: []
    [before, String.trim(text, " "), behind]
  end

  @doc "Whether a child is text and no element, as an expression may give it."
  @spec text?(term()) :: boolean()
  def text?(child), do: is_binary(child) or is_number(child) or is_atom(child)
end
