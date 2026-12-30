defmodule GPUI.Remote.Protocol.Negotiation do
  @moduledoc "Exact-version and additive-capability negotiation for remote GPUI peers."

  @spec negotiate(map(), pos_integer(), [atom()], [atom()]) ::
          {:ok, map()}
          | {:error,
             {:incompatible_version, map()}
             | {:missing_capabilities, [atom()]}
             | :invalid_capabilities}
  def negotiate(%{version: version}, expected_version, _required, _provided)
      when version != expected_version do
    {:error, {:incompatible_version, %{expected: expected_version, got: version}}}
  end

  def negotiate(
        %{version: version} = payload,
        expected_version,
        required_capabilities,
        provided_capabilities
      )
      when version == expected_version do
    case missing(required_capabilities, Map.get(payload, :capabilities, [])) do
      {:ok, []} -> {:ok, %{version: expected_version, capabilities: provided_capabilities}}
      {:ok, missing} -> {:error, {:missing_capabilities, missing}}
      {:error, reason} -> {:error, reason}
    end
  end

  def negotiate(payload, expected_version, _required, _provided) when is_map(payload) do
    {:error,
     {:incompatible_version, %{expected: expected_version, got: Map.get(payload, :version)}}}
  end

  # A peer can send anything as its capabilities.
  defp missing(required, capabilities) do
    if is_list(capabilities) and not List.improper?(capabilities),
      do: {:ok, required -- capabilities},
      else: {:error, :invalid_capabilities}
  end
end
