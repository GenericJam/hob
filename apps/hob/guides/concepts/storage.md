# Keeping data

A hob app keeps its data in one SQLite database, through Ecto. hob keeps settings and window
positions there too. The tests of updating and replacing a database run on Linux, macOS and Windows. It hasn't
been tried by hand on a Mac or on Windows.

hob doesn't bring SQLite with it, so add it to the app's `deps` in `mix.exs`:

```elixir
{:ecto_sqlite3, "~> 0.27"}
```

Then:

```elixir
defmodule MyApp.Repo do
  use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.SQLite3

  @impl true
  def init(_type, config), do: {:ok, Hob.Storage.repo_config(__MODULE__, config)}
end

# config/config.exs
config :my_app, ecto_repos: [MyApp.Repo]
config :hob, repo: MyApp.Repo
```

The database is `app.db` in the system's folder for app data, on Linux `~/.local/share/my_app`.
Under Mix it is in the project's `tmp/dev` or `tmp/test`, so unfinished code never reaches the data
of the copy you have installed. `MIX_ENV=prod` uses the system's folder, and `HOB_HOME=/some/folder`
that one. What you set for `MyApp.Repo` in your config wins, `:database` included.

## When the app starts

Put one child in your application's `start/2`, with everything that needs the data in `then:`

```elixir
children = [
  {Hob.Storage,
   repo: MyApp.Repo,
   windows: MyApp.Windows,
   then: [
     MyApp.Sync,
     {MyApp.Windows, open: [{:main, MyApp.Window}]}
   ]}
]
```

`MyApp.Windows` is your module with `use Hob.Windows`. This updates the database, starts the repo and then the
children in `then:`, in order. They end in the reverse order, and the last settings are saved before the repo
ends. Don't start the repo anywhere else.

If the data can't be used, none of them starts. The person gets a window that says why, in plain English, with a
button for each thing they can do. Once one has helped, your children start. A choice goes on if that window
crashes. If the person closes it meanwhile, it stays, says that the app closes when this is done, and then quits
the app.

An update that takes longer than a second shows a window too, "Your data is being updated", with the step it is at.
Each migration is two steps, one on the copy and one on the database. The window goes by itself. If the person closes
it, the update is still finished, and then the app ends. In tests there is no such window, and the start waits.

In both cases the supervisor goes on before the data can be used. So whatever needs it belongs in `then:`, and not
after `Hob.Storage` in your own list.

While there is a problem your windows module runs with that window only. Colours for both belong in the config,
as in `config :my_app, MyApp.Windows, theme_colors: ...`, not beside `open:`.

For other words, or another language, give `texts:` a function that gets the `Hob.Storage.Problem` and returns it
with its own. During an update its `kind` is `:updating`. Everything the window says is in there: `title`, `text`, the labels of `choices`, and `words` for the
rest, which `Hob.Storage.Problem` lists.

```elixir
# texts: &MyApp.Texts.problem/1
def problem(%{kind: :damaged} = problem) do
  %{
    problem
    | title: "Deine Daten lassen sich nicht lesen",
      text: "Die Datei ist beschädigt: #{problem.database}",
      choices: Enum.map(problem.choices, fn {choice, _label} -> {choice, label(choice)} end),
      words: %{working: "Einen Moment ...", failed: "Das hat nicht geklappt."}
  }
end

# The others stay English.
def problem(problem), do: problem
```

If the function raises, the window has hob's own words, and the log says for which `kind`.

| `kind` | What happened | Choices |
| --- | --- | --- |
| `:update_failed` | A migration doesn't work with this person's data | try again |
| `:newer_database` | The person went back to an older version of the app | open the copy from before the update |
| `:damaged` | The file isn't a whole database | open the last good copy, try again |
| `:unreadable`, `:not_writable`, `:disk_full`, `:busy` | The app can't read or write its file, there is no room, or a second copy of the app or another program uses the database | try again |

In every case the database is as it was. If there is no copy to open, the choice is to start with
no data. What is replaced goes to the folder `backups` beside the database, and hob never deletes it.
Nothing is replaced while another copy of the app runs or another program writes to it, or if the problem has solved itself. An older
version can't go on with a newer database: hob can't know what the change means to it.

An app that wants a window of its own for this calls `Hob.Storage.migrate/2` before it starts the repo, and
`Hob.Storage.solve/4` with what the person chose.

On Windows a file that another program has open can't be moved. hob tries for two seconds, and then the problem is
`:busy`, with nothing changed. And SQLite opens no path there that is longer than 260 characters.

## Migrations

Pending migrations run on a copy of the database first. Only if all succeed do they run on the
database, in one transaction, so an update happens as a whole or not at all. That means:

- **They run twice.** So does what one does outside the database, such as moving a file. Do that
  somewhere else.
- **They take room and time:** the size of the database once more and what the migrations write, and
  a little over twice as long. A second copy of the app waits 10 seconds before it says `:busy`.
- **Foreign keys aren't enforced until the end,** when they are checked. So you can rebuild a table,
  which is how SQLite changes a column. When you delete rows, delete what belongs to them as well.
- `@disable_ddl_transaction true` has no effect, and `VACUUM` doesn't work.

The copy is kept, for the last 3 versions, so `backups` can take three times the database's size. A
copy of the app that was already running goes on with the updated database. While the update runs it
can't write, and `Repo.insert/2` fails after 5 seconds: show that, and let the person save again.

## Settings

```elixir
:ok = Hob.Settings.put(:theme, :dark)
Hob.Settings.get(:theme, :light)   #=> :dark
Hob.Settings.all()                 #=> %{"theme" => :dark}
```

A value can be any term without a pid, port, reference, function or `Regex` in it. Store what
somebody typed as a string: an atom that isn't in your code counts as missing after a restart.
Settings are for a few dozen small things; what you want to search belongs in tables of your own.
Without `config :hob, repo: ...` they last until the app stops.

You can call these in a window. If another copy of the app keeps the database, they answer from
memory after 200 ms. So `:ok` means that the value counts from now on, not always that it is in the
database yet. `Hob.Settings.flush/0` waits for that, and
`{Hob.Storage, ...}` calls it before the repo ends. Before the repo is started reading raises: ask `loaded?/0`
first.
After `Hob.Settings.subscribe(:theme)` a process gets `{:hob_settings, :changed, "theme"}` when the
setting changes, and reads it again.

## Where a window was

A `Hob.Window` does all of this when it is opened with `remember: :main`. An app on `Hob.Runtime`
can't open a window at a place, so for it only the size is of use. By hand it goes like this:

```elixir
placement = %Hob.WindowPlacement{x: 100, y: 80, width: 1024, height: 768, display: display}
:ok = Hob.WindowPlacement.save(:main, placement)
{:ok, saved} = Hob.WindowPlacement.load(:main)   # or :not_found
Hob.WindowPlacement.restore(saved, displays)
```

A place is kept for good. With a window for each note, `remember: {:note, id}`, call
`Hob.WindowPlacement.forget({:note, id})` when the note is deleted, after its window has closed.

A display is a map with `:id`, `:x`, `:y`, `:width`, `:height` and `:primary`. `restore/2` keeps
the window's place on its display, unless that is gone or the title bar would be out of reach.

## Tests

Put `config :my_app, MyApp.Repo, pool: Ecto.Adapters.SQL.Sandbox` in `config/test.exs`. The app
updates its test database when it starts, and each test's changes are undone. Tests that use the
database can't be `async: true`: SQLite has one writer at a time.
