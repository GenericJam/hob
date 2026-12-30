defmodule Hob.Maintainer.Notices.Spdx do
  @moduledoc """
  SPDX license expression parser and allow-list evaluator for third-party notices.

  Supports SPDX `AND`, `OR`, `WITH`, parentheses, and the legacy `/` operator
  used by older Rust crates (treated as `OR`). Reuses the GPL-3/AGPL-3 rejection
  rule from `Mix.Tasks.Hob.Release.Check`.
  """

  # Same pattern as `Mix.Tasks.Hob.Release.Check.reject_gpl3_rust_dependencies!/0`.
  @forbidden_gpl3 ~r/(?:A?GPL)-3(?:\.0)?(?:-or-later)?/

  # Preference order when choosing a single license from an `OR` expression.
  # MIT is preferred because hob is MIT and it carries the simplest redistribution
  # obligations. Apache-2.0 follows for its explicit patent grant.
  @allow_list [
    "MIT",
    "Apache-2.0",
    "Apache-2.0 WITH LLVM-exception",
    "BSD-2-Clause",
    "BSD-3-Clause",
    "ISC",
    "Zlib",
    "0BSD",
    "MIT-0",
    "CC0-1.0",
    "Unlicense",
    "Unicode-3.0",
    "BSL-1.0",
    "bzip2-1.0.6",
    "MPL-2.0"
  ]

  @priority_by_license @allow_list |> Enum.with_index() |> Map.new()

  @type ast ::
          {:license, String.t()}
          | {:and, ast(), ast()}
          | {:or, ast(), ast()}

  @type choice :: %{
          expression: String.t(),
          chosen: [String.t()],
          choices_made: [{String.t(), [String.t()]}]
        }

  @doc "Returns the ordered allow list used for `OR` selection."
  @spec allow_list() :: [String.t()]
  def allow_list, do: @allow_list

  @doc "Returns whether a raw license expression matches the release check's GPL-3/AGPL-3 ban."
  @spec forbidden_gpl3?(String.t() | nil) :: boolean()
  def forbidden_gpl3?(nil), do: false

  def forbidden_gpl3?(expression) when is_binary(expression),
    do: Regex.match?(@forbidden_gpl3, expression)

  @doc "Parses an SPDX license expression into an AST."
  @spec parse(String.t() | nil) :: {:ok, ast()} | {:error, String.t()}
  def parse(nil), do: {:error, "missing license expression"}

  def parse(expression) when is_binary(expression) do
    trimmed = String.trim(expression)

    if trimmed == "" do
      {:error, "empty license expression"}
    else
      with {:ok, tokens} <- tokenize(trimmed),
           {:ok, ast, []} <- parse_or(tokens) do
        {:ok, ast}
      else
        {:ok, _ast, rest} -> {:error, "unexpected tokens in license expression: #{inspect(rest)}"}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  @doc "Validates an SPDX expression against the GPL-3 ban and allow list, picking `OR` branches."
  @spec evaluate(String.t() | nil) :: {:ok, choice()} | {:error, String.t()}
  def evaluate(nil), do: {:error, "missing license expression"}

  def evaluate(expression) when is_binary(expression) do
    trimmed = String.trim(expression)

    cond do
      trimmed == "" ->
        {:error, "empty license expression"}

      forbidden_gpl3?(trimmed) ->
        {:error, "forbidden GPL-3/AGPL-3 license: #{trimmed}"}

      true ->
        with {:ok, ast} <- parse(trimmed),
             {:ok, chosen, choices_made} <- pick(ast) do
          {:ok,
           %{
             expression: trimmed,
             chosen: chosen |> Enum.uniq() |> Enum.sort_by(&priority/1),
             choices_made: choices_made
           }}
        end
    end
  end

  defp pick({:license, id}) do
    if Map.has_key?(@priority_by_license, id) do
      {:ok, [id], []}
    else
      {:error, "license not on allow list: #{id}"}
    end
  end

  defp pick({:and, left, right}) do
    with {:ok, l_chosen, l_made} <- pick(left),
         {:ok, r_chosen, r_made} <- pick(right) do
      {:ok, l_chosen ++ r_chosen, l_made ++ r_made}
    end
  end

  defp pick({:or, _left, _right} = expr) do
    branches = flatten_or(expr)
    all_ids = Enum.map(branches, &branch_label/1)

    allowed =
      branches
      |> Enum.flat_map(fn branch ->
        case pick(branch) do
          {:ok, chosen, made} -> [{rank(chosen), chosen, made}]
          {:error, _reason} -> []
        end
      end)
      |> Enum.sort_by(fn {r, chosen, _made} -> {r, length(chosen), chosen} end)

    case allowed do
      [{_rank, chosen, made} | _] ->
        picked_label = Enum.join(chosen, " AND ")
        {:ok, chosen, made ++ [{picked_label, all_ids}]}

      [] ->
        {:error, "no allowed license in OR expression: #{Enum.join(all_ids, " OR ")}"}
    end
  end

  defp flatten_or({:or, left, right}), do: flatten_or(left) ++ flatten_or(right)
  defp flatten_or(other), do: [other]

  defp branch_label({:license, id}), do: id

  defp branch_label({:and, left, right}),
    do: "#{branch_label(left)} AND #{branch_label(right)}"

  defp branch_label({:or, left, right}),
    do: "(#{branch_label(left)} OR #{branch_label(right)})"

  defp rank(chosen) do
    chosen
    |> Enum.map(&priority/1)
    |> Enum.max()
  end

  defp priority(id), do: Map.fetch!(@priority_by_license, id)

  defp tokenize(input), do: do_tokenize(input, [])

  defp do_tokenize("", acc), do: {:ok, Enum.reverse(acc)}

  defp do_tokenize(<<c, rest::binary>>, acc) when c in [?\s, ?\t, ?\n, ?\r],
    do: do_tokenize(rest, acc)

  defp do_tokenize("(" <> rest, acc), do: do_tokenize(rest, [:lparen | acc])
  defp do_tokenize(")" <> rest, acc), do: do_tokenize(rest, [:rparen | acc])
  defp do_tokenize("/" <> rest, acc), do: do_tokenize(rest, [:or | acc])

  defp do_tokenize(binary, acc) do
    case Regex.run(~r/^[^\s()\/]+/, binary) do
      [word] ->
        rest = binary_part(binary, byte_size(word), byte_size(binary) - byte_size(word))
        token = classify_word(word)
        do_tokenize(rest, [token | acc])

      nil ->
        {:error, "invalid character in license expression near #{inspect(binary)}"}
    end
  end

  defp classify_word("OR"), do: :or
  defp classify_word("AND"), do: :and
  defp classify_word("WITH"), do: :with
  defp classify_word(word), do: {:id, word}

  # SPDX precedence: parentheses > WITH > AND > OR.
  defp parse_or(tokens) do
    with {:ok, left, rest} <- parse_and(tokens) do
      parse_or_tail(left, rest)
    end
  end

  defp parse_or_tail(left, [:or | rest]) do
    with {:ok, right, rest2} <- parse_and(rest) do
      parse_or_tail({:or, left, right}, rest2)
    end
  end

  defp parse_or_tail(left, rest), do: {:ok, left, rest}

  defp parse_and(tokens) do
    with {:ok, left, rest} <- parse_primary(tokens) do
      parse_and_tail(left, rest)
    end
  end

  defp parse_and_tail(left, [:and | rest]) do
    with {:ok, right, rest2} <- parse_primary(rest) do
      parse_and_tail({:and, left, right}, rest2)
    end
  end

  defp parse_and_tail(left, rest), do: {:ok, left, rest}

  defp parse_primary([:lparen | rest]) do
    with {:ok, expr, [:rparen | rest2]} <- parse_or(rest) do
      {:ok, expr, rest2}
    else
      {:ok, _expr, _other} -> {:error, "unclosed '(' in license expression"}
      {:error, reason} -> {:error, reason}
    end
  end

  defp parse_primary([{:id, id}, :with, {:id, exception} | rest]),
    do: {:ok, {:license, "#{id} WITH #{exception}"}, rest}

  defp parse_primary([{:id, id} | rest]), do: {:ok, {:license, id}, rest}

  defp parse_primary(tokens),
    do: {:error, "expected license identifier in expression near #{inspect(tokens)}"}
end
