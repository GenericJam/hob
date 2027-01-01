defmodule Hob.Native.AppIdentity do
  @moduledoc false
  # Tells the system the app's name, ID and icon, for the windows of both kinds.

  require Logger

  alias Hob.Application.Icon
  alias Hob.Native.Backend

  @doc "Sets the app's ID and name. They stay until the VM ends."
  @spec put(String.t(), String.t()) :: :ok | {:error, term()}
  def put(id, name) do
    case Backend.set_app_identity(id, name) do
      {:ok, _value} ->
        :ok

      {:error, "application_identity_conflict"} ->
        {:error, {:application_identity_conflict, %{id: id, name: name}}}

      {:error, reason} ->
        {:error, {:application_identity_failed, reason}}
    end
  end

  @doc """
  Sets the icon, whose files are in the app of `module`. It is cosmetic: one that can't be found or
  decoded is a warning, and the windows keep the platform's icon.
  """
  @spec put_icon(Icon.t() | nil, module()) :: :ok
  def put_icon(icon, module) do
    with {:ok, files} <- Icon.files(icon, module),
         {:ok, small_path} <- small_file(icon, module),
         {:ok, _value} <- Backend.set_app_icon(files, small_path) do
      :ok
    else
      :none ->
        :ok

      {:error, reason} ->
        Logger.warning("Hob: the application icon was not applied: #{inspect(reason)}")
        :ok
    end
  end

  defp small_file(icon, module) do
    case Icon.small_file(icon, module) do
      {:ok, path} -> {:ok, path}
      :none -> {:ok, nil}
      {:error, reason} -> {:error, reason}
    end
  end
end
