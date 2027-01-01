defmodule Hob.Storage.Problem do
  @moduledoc """
  Why the app's data can't be used now, and what the person at the screen can do about it.

  `Hob.Storage.migrate/2` returns it. `title` and `text` are plain English for a window that
  the app opens in the place of its own; `choices` are that window's buttons, for
  `Hob.Storage.solve/4`. An app with other words, or in another language, has the facts:

    * `kind`
      * `:update_failed` - a migration doesn't work with this person's data.
      * `:newer_database` - a newer version of the app has migrated it.
      * `:damaged` - the file isn't a database, or not a whole one.
      * `:unreadable` - the file can't be read now, for example because its disk is gone.
      * `:not_writable` - the app may not write to the file or its folder.
      * `:disk_full` - there is no room, for the copy or for the update.
      * `:busy` - another copy of the app is updating the data or using it, or another program has the
        file locked.
      * `:updating` - nothing is wrong. An update takes longer than a moment, and this is what the window
        of `{Hob.Storage, ...}` says meanwhile. It has no choices, and `migrate/2` never returns it.
    * `database` - the path of the database.
    * `file` - the file that is in the way: the database, or `app.db.migrate.lock` beside it, by which
      copies of the app know of each other. For `:unreadable` and `:not_writable`.
      For `:busy` it is the database, or the copy if that is what is locked.
    * `copy` - the copy that `:restore` would put in its place, or `nil`.
    * `backups` - the folder with the copies, and with what a choice replaces.
    * `detail` - what went wrong, for the app's author. For a migration it is the error with its
      stack trace, and can have some of the person's data in it.

  Whatever the kind, the database is as it was before `migrate/2`.

  `words` has what else the window of `{Hob.Storage, ...}` says, in English:

    * `:window_title` - "Problem with your data", or "Updating your data" for `:updating`
    * `:working` - "Working on it. This can take a while."
    * `:step` - "Step {step} of {steps}", with the numbers in the place of `{step}` and `{steps}`
    * `:closing` - "The app closes when this is done."
    * `:failed` - "That didn't work. Try again."
    * `:copy` - "Copy the details"
    * `:copied` - "Copied"

  An app's `texts:` changes them as it does the rest. One that it leaves out stays English.
  """

  @words %{
    window_title: "Problem with your data",
    working: "Working on it. This can take a while.",
    step: "Step {step} of {steps}",
    closing: "The app closes when this is done.",
    failed: "That didn't work. Try again.",
    copy: "Copy the details",
    copied: "Copied"
  }

  @enforce_keys [:kind, :title, :text, :choices, :database, :file, :copy, :backups, :detail]
  defstruct @enforce_keys ++ [words: @words]

  @type kind ::
          :update_failed
          | :newer_database
          | :damaged
          | :unreadable
          | :not_writable
          | :disk_full
          | :busy
          | :updating
  @type choice :: :retry | :restore | :start_empty
  @type copy :: %{path: String.t(), version: integer(), made_at: DateTime.t()}

  @type t :: %__MODULE__{
          kind: kind(),
          title: String.t(),
          text: String.t(),
          choices: [{choice(), label :: String.t()}],
          database: String.t(),
          file: String.t(),
          copy: copy() | nil,
          backups: String.t(),
          detail: String.t(),
          words: %{optional(word()) => String.t()}
        }
  @type word :: :window_title | :working | :step | :closing | :failed | :copy | :copied

  # With every word there, whatever the app has given. Raises if the window couldn't show it.
  @doc false
  @spec complete(t()) :: t()
  def complete(%__MODULE__{title: title, text: text, choices: choices} = problem)
      when is_binary(title) and is_binary(text) and is_list(choices) do
    words = problem.kind |> words() |> Map.merge(problem.words)
    labels = for {choice, label} when is_atom(choice) <- choices, do: label

    unless length(labels) == length(choices) and
             Enum.all?(labels ++ Map.values(words), &is_binary/1),
           do: raise(ArgumentError, "a label in choices or one of words isn't a text")

    %{problem | words: words}
  end

  defp words(:updating), do: %{@words | window_title: "Updating your data"}
  defp words(_kind), do: @words

  @doc false
  @spec new(kind(), String.t(), map()) :: t()
  def new(kind, detail, facts) do
    {title, text} = words(kind, facts)

    %__MODULE__{
      kind: kind,
      title: title,
      text: text,
      choices: choices(kind, facts.copy),
      database: facts.database,
      file: facts.file,
      copy: facts.copy,
      backups: facts.backups,
      detail: detail,
      words: words(kind)
    }
  end

  defp choices(:updating, _copy), do: []
  defp choices(:newer_database, copy), do: [way_out(copy)]
  # The disk can have failed for a moment only.
  defp choices(:damaged, copy), do: [way_out(copy), retry: "Try again"]
  defp choices(_kind, _copy), do: [retry: "Try again"]

  defp way_out(nil), do: {:start_empty, "Start with no data"}
  defp way_out(copy), do: {:restore, "Open the copy from #{date(copy)}"}

  defp words(:updating, _facts) do
    {"Your data is being updated",
     """
     This version of the app stores your data in a new way. With a lot of data this can take a while. \
     The app opens when it is done.\
     """}
  end

  defp words(:update_failed, _facts) do
    {"The update didn't work with your data",
     """
     This version of the app stores your data in a new way, and changing it over failed. Your \
     data is as it was, and nothing is lost.

     You can try again. If that doesn't help, install the version you had before: it still works \
     with your data. The people who make the app need the details of the error to find out what is \
     wrong.\
     """}
  end

  defp words(:newer_database, facts) do
    {"Your data is from a newer version of the app",
     """
     A newer version of the app has changed how your data is stored, and this version can't use it \
     safely. Your data is as it was, and nothing is lost. Install the newer version again to go \
     on with all of it.

     Or #{describe_way_out(facts)}\
     """}
  end

  defp words(:damaged, facts) do
    {"Your data can't be read",
     """
     The file with your data is damaged:
     #{facts.database}

     You can #{describe_way_out(facts)}\
     """}
  end

  defp words(:unreadable, %{file: file, database: database}) when file != database do
    {"The app can't open your data",
     """
     This file is damaged, or can't be read now:
     #{file}

     Your data isn't in it, and hasn't been changed. Close the app everywhere, also if it is open a \
     second time. Then delete this one file, and start the app again.\
     """}
  end

  defp words(:unreadable, facts) do
    {"The app can't open your data",
     """
     It can't read this file now:
     #{facts.database}

     Perhaps the disk it is on isn't connected, or the app isn't allowed to read the file. Your data \
     hasn't been changed. Put that right, and try again.\
     """}
  end

  defp words(:not_writable, %{file: file, database: database}) when file != database do
    {"The app isn't allowed to save your data",
     """
     It has to write to this file, and may not:
     #{file}

     Your data is as it was. Allow the app to write to the file, and try again.\
     """}
  end

  defp words(:not_writable, facts) do
    {"The app isn't allowed to save your data",
     """
     It keeps your data in this folder, and may not write there:
     #{Path.dirname(facts.database)}

     Your data is as it was. Allow the app to write to the folder and what is in it, and try again.\
     """}
  end

  defp words(:disk_full, facts) do
    {"The disk is full",
     """
     The app needs free space to open or update your data, at least #{facts.room} MB. Your data is \
     as it was. Make room on the disk, and try again.\
     """}
  end

  defp words(:busy, facts) do
    {"Your data is in use",
     """
     This app is probably open already, perhaps in the background. Another program may also have the \
     file open, such as a backup or a database tool:
     #{facts.file}

     Your data is as it was. Close the other one and try again. If you can't find it, restart the \
     computer.\
     """}
  end

  defp describe_way_out(%{copy: nil} = facts) do
    """
    start with no data: there is no copy that this version can open. The file you have now is \
    kept, in this folder:
    #{facts.backups}\
    """
  end

  defp describe_way_out(%{copy: copy} = facts) do
    """
    open the copy from #{date(copy)}. What you have done since then isn't in it. The file you have \
    now is kept, in this folder:
    #{facts.backups}\
    """
  end

  defp date(%{made_at: made_at}) do
    made_at
    |> DateTime.to_naive()
    |> NaiveDateTime.to_erl()
    |> :calendar.universal_time_to_local_time()
    |> NaiveDateTime.from_erl!()
    |> Calendar.strftime("%-d %B %Y, %H:%M")
  end
end
