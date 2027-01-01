# Icons are shapes in the app, looked up while it is compiled

- Date: 2027-01-01
- Status: accepted
- Source: #123

## Context

Apps carried PNG files for their icons, one in each colour of each mode. People and models know icons by name,
mostly those of Lucide or Heroicons.

## Decision

- **All of Lucide's names, and its older ones**, in one file of 90 KB in `hob`'s `priv`. A list of our own would
  be another thing to learn. The older ones (`trash-2`, `home`, `edit`) are what models write.
- **A name is looked up while the template is compiled**, and the shapes of that icon go into the module.
  So a wrong name never gets to a window, and the native library has no icon more than before.
- **Names of Heroicons are an error with a hint**, for their pictures are others.
- **`file=`, and no folder whose files are names.** One sees where an icon comes from, and a new name of
  Lucide's can't change an app.
- **An SVG is read by Elixir, by a list of what is kept.** Seven shapes, groups, and the attributes of fills and
  lines. Anything else is refused by name, because a part of the picture would be missing without a word. The
  native side takes only these too, so no SVG from elsewhere is ever parsed when an app runs.
- **A line may be 1,000 times as wide as the view box**, with its transforms. GPUI's renderer panics when a line
  gets some 2 billion pixels wide, and takes minutes for a curve before that, on the thread that draws every
  window. Far coordinates, mitres and dashes do no harm. The reader and the native side both look.
- **The colour is that of the text as it is painted.** GPUI keeps one mask for each icon and size.
  GPUI's own `svg` element doesn't inherit the colour.
- **Without a label an icon is decoration.** Nearly every icon stands beside its text, and would be read twice.
- **The tree holds the shapes, not a hash of them.** In each tree an icon is a reference to one binary, which the
  VM doesn't copy. 1,000 rows with three icons took 9 to 11 ms to hand to the native side and 18 to 20 ms a frame;
  with three empty boxes in their place it was 11 to 14 ms and 20 to 21 ms, and without either 4 ms and 7 ms.
  (Xvfb, software rendering.)

## Consequences

- A tree sent to another machine has the shapes in full: 1.3 MB for those rows, in place of 0.5 MB with boxes.
- A name that is known only when the app runs reads the whole set, about 400 KB of memory.
- `mix hob.icons` makes the set from a release of Lucide. A new release can rename icons, and the older names have
  to stay.
- xmerl reads the SVG. It is needed by the compiler only, so a shipped app doesn't have it.
