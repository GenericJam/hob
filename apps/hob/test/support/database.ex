defmodule Hob.TestSupport.Database do
  @moduledoc false

  # Looks into a database file with SQLite alone, without the repo or `Hob.Storage`.

  alias Exqlite.Sqlite3

  @doc "Runs `sql` and returns the rows. Makes the database if there is none."
  @spec sql!(String.t(), String.t()) :: [[term()]]
  def sql!(path, sql) do
    {:ok, db} = Sqlite3.open(path)

    try do
      # No test here cuts the power.
      :ok = Sqlite3.execute(db, "PRAGMA synchronous = OFF")
      {:ok, statement} = Sqlite3.prepare(db, sql)
      {:ok, rows} = Sqlite3.fetch_all(db, statement)
      :ok = Sqlite3.release(db, statement)
      rows
    after
      :ok = Sqlite3.close(db)
    end
  end

  @doc "Everything in the database: each table's definition and rows."
  @spec contents(String.t()) :: %{String.t() => {String.t(), [[term()]]}}
  def contents(path) do
    [["ok"]] = sql!(path, "PRAGMA integrity_check")

    for [name, definition] <- sql!(path, "SELECT name, sql FROM sqlite_master"),
        definition != nil and not String.starts_with?(name, "sqlite_"),
        into: %{},
        do: {name, {definition, sql!(path, ~s(SELECT * FROM "#{name}"))}}
  end
end
