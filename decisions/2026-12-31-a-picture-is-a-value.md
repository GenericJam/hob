# A picture is a value

- Date: 2026-12-31
- Status: accepted
- Source: hob#64; read in CaraFile and CaraScan, and measured (numbers below)

## Context

Under `Hob.Runtime` a picture has a name. `put_resource/3` installs it, views show the name, and
`drop_resource/2` frees it. The runtime owned every picture, and there was one runtime.

Now each window is a process, and none of them is above the others. A name would need an owner:

- **The process that made it.** CaraScan makes its page pictures in `Task.start`
  (`scan_view.ex`, `make_image/3`). The task ends right after, and the picture with it.
- **The window.** Then two windows can't share one, and a thumbnail cache that outlives windows can't
  have any.
- **Nobody, until `drop`.** That is what we had. CaraScan puts a picture for each look of a page
  (`scan_view.ex:2196`: kind, page, rotation, crop, look are in the name) and never drops one. Each
  edit of a page leaks its last picture until the app quits. Its author did drop those of the reader
  view (`library.ex`), so it wasn't for not knowing.
- **Counted uses by the windows that show it.** A picture is made before the first window shows it,
  and one that scrolled away isn't shown by any.

## Decision

**A picture is a value, `Hob.Picture`, like any other term.** Any process makes one, any window shows
it, and it can be sent, kept in assigns, in a cache or in `:persistent_term`. It is freed when no
process holds it and no window shows it. There is no name, no put, no drop and no owner.

What follows, without a rule of its own:

- **A window that crashes** loses its assigns, and with them its pictures. The screen keeps the last
  one, because what is drawn holds its pictures too. The next process makes its own, or gets them from
  the cache the app has.
- **Replacing** is assigning another picture. A window that shows the old one goes on with it until it
  is told. No window ever has a picture change under it.
- **Missing** can't happen to a picture that was made here.

How it is kept:

- **The pixels exist once,** in native memory, in the order the graphics card takes. `decode/2` goes
  from the file's bytes to there without a `Hob.Raster` between.
- **Smaller ones beside it,** each half as large, together a third of its memory. A window draws the
  smallest that has a pixel for each of the screen's. Two reasons. The thread that draws has to hand
  the graphics card what it draws, and all windows wait for that: 200 ms for 25 megapixels, whatever
  size they are shown at. And GPUI reads four pixels for one of the screen, so of a page shown at a
  tenth of its size most pixels didn't count, and text broke up.
- **No image takes more than 256 MiB,** with the smaller ones counted: about 50 megapixels. A file of a
  few hundred bytes can claim 16,384 by 16,384 pixels, which are 1 GB. So the size is read first, and
  one over the limit is `{:error, :too_large}` before memory is taken. The same limit is for `Hob.Image`, `Hob.Raster` and the frames of a stream.
- **A process holds a reference to them,** a few words. Sending a picture copies those.
- **A window collects its garbage** soon after a frame that no longer has a picture of the frame
  before, and when it has been still for a second. The garbage collector doesn't know how large the
  thing behind a reference is: ten pages of 25 megapixels, shown one after the other, stayed for as
  long as the window was left alone, 1 GB.
- **Textures are GPUI's.** Each window has its own. GPUI frees one once the picture is gone, and keeps
  at most 64 MB in a window of those that aren't on the screen.

**`Hob.ResourceRef` stays for what has a name because it changes by itself:** a stream. One that names
nothing in a `Hob.Window` is drawn as a grey box, and the log says which it was, once for each window.
So is a picture that was sent from another node or read back from a file: its pixels aren't in this
VM. It is never another picture.

Turned down:

- **Names that find any picture still alive.** An app that forgets to keep one would see it vanish at
  some later garbage collection.
- **Giving the BEAM the pixels as a binary over the same memory,** so that it knows their size. It was
  built and made no difference: 300 pictures of 5 MB, one after the other, had a peak of 26 MB in the
  process that made them, with it and without, and about 600 MB in one that was sent them.
- **Letting `Hob.Raster` do it.** Its pixels are the app's to read and change, and CaraScan does. They
  are in another order, so a window needs a second copy of them, and made it again for each frame.

## Consequences

- An app moved from `Hob.Runtime` keeps the picture where it kept the name.
- Icons that every window uses go where any constant goes, `:persistent_term` for example.
- A process of the app that dropped a picture holds its memory until it next collects garbage. A cache
  that is often idle needs `:hibernate_after`.
- A picture in the arguments of `Hob.Windows.open/5` stays as long as the window: they are kept for a
  restart.
- Measured on Linux under Xvfb, drawn by the processor (Mesa's Lavapipe), a picture of 4096 x 6144
  shown at 400 x 500 points:

  | | |
  |---|---|
  | ten of them one after the other, then nothing: held | 134 MB, for a moment 268 |
  | the same without the window's own garbage collection | 1006 MB |
  | longest wait of the thread that draws as a new one is shown | 3 to 11 ms |
  | the same for a `Hob.Raster`, which has no smaller sizes | 167 to 202 ms |
  | from a JPEG file of 18 MB to the picture, off that thread | 400 ms |

- A picture shown at its full size, as a page zoomed to 100 %, was handed to the graphics card in one
  piece. Now it is drawn in tiles: [Large pictures are drawn in
  tiles](2026-12-31-large-pictures-are-drawn-in-tiles.md).
