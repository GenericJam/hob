defmodule Hob.Transfer.Payload do
  @moduledoc """
  What was on the clipboard, or was dragged from another program.

  External paths always refer to the machine running the display. They are binaries, byte for byte
  as the system has them: a file's name needn't be UTF-8, so check with `String.valid?/1` before you
  show one. A payload does not read files, infer MIME types, upload content, or assign product
  meaning to paths.

  A text, or all paths together, may take 16 MiB, and there may be 100,000 paths. Of more nothing is given, and `refused` is
  `:too_large`.
  """

  @max_bytes 16 * 1_024 * 1_024
  @max_paths 100_000

  @enforce_keys []
  defstruct text: nil, external_paths: [], refused: nil

  @type t :: %__MODULE__{
          text: String.t() | nil,
          external_paths: [binary()],
          refused: :too_large | nil
        }

  @spec new(keyword() | map() | t()) :: t()
  def new(opts \\ [])

  def new(opts) when is_list(opts), do: opts |> Map.new() |> new()
  def new(payload) when is_struct(payload), do: payload |> Map.from_struct() |> new()

  def new(opts) when is_map(opts) do
    payload = struct!(__MODULE__, opts)
    paths = normalize_paths!(payload.external_paths)
    payload = %{payload | external_paths: paths}
    validate_text!(payload.text)
    validate_refused!(payload)
    payload
  end

  @doc "Validates that a transfer payload is already canonical and bounded."
  @spec validate!(t()) :: :ok
  def validate!(%__MODULE__{text: text, external_paths: paths} = payload) do
    validate_text!(text)
    validate_refused!(payload)

    if normalize_paths!(paths) != paths do
      raise ArgumentError, "transfer external_paths must be normalized in first-seen order"
    end

    :ok
  end

  @doc "Converts a canonical transfer payload into a serializable map."
  @spec to_payload(t()) :: map()
  def to_payload(%__MODULE__{} = payload) do
    validate!(payload)
    Map.from_struct(payload)
  end

  defp validate_text!(nil), do: :ok

  defp validate_text!(text)
       when is_binary(text) and byte_size(text) <= @max_bytes do
    if String.valid?(text),
      do: :ok,
      else: raise(ArgumentError, "transfer text must be valid UTF-8")
  end

  defp validate_text!(_text),
    do: raise(ArgumentError, "transfer text must be UTF-8 binary data no larger than 16 MiB")

  defp normalize_paths!(paths) when is_list(paths) do
    # A remote peer can send one.
    if List.improper?(paths) do
      raise ArgumentError, "transfer external_paths must be a proper list"
    end

    unless Enum.all?(paths, &(is_binary(&1) and &1 != "")),
      do: raise(ArgumentError, "transfer external paths must be non-empty binaries")

    paths = Enum.uniq(paths)

    if Enum.count_until(paths, @max_paths + 1) > @max_paths,
      do: raise(ArgumentError, "transfer external paths must be no more than 100,000")

    if Enum.sum_by(paths, &byte_size/1) > @max_bytes,
      do: raise(ArgumentError, "transfer external paths must take no more than 16 MiB")

    paths
  end

  defp normalize_paths!(_paths),
    do: raise(ArgumentError, "transfer external_paths must be a list")

  defp validate_refused!(%{refused: nil}), do: :ok
  defp validate_refused!(%{refused: :too_large, text: nil, external_paths: []}), do: :ok

  defp validate_refused!(_payload),
    do: raise(ArgumentError, "a refused transfer is :too_large, and brings nothing")
end
