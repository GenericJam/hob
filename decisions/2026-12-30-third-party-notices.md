# The licence notices are made from the lockfile and checked by digest

- Date: 2026-12-30
- Status: accepted

## Context

An app made with hob ships a native library of some 600 Rust crates, five of them changed copies,
and a few Elixir packages. Most of their licences ask that the copyright and the text go along.
There was no such file (GenericJam/hob#3).

## Decision

- `mix hob.notices` makes `THIRD_PARTY_NOTICES.md`. It lives in `apps/hob_native/priv`, not at the
  root: Mix copies `priv` into a release, so an app passes the notices on without doing anything.
- **One list for all three systems and all four builds.** It holds what the largest build has, the
  `gpui-component` one with the inspector. A list per archive would be exact, but nobody is harmed by
  a name too many.
- **`cargo tree`, not `cargo metadata`, says what is built.** Metadata merges the features of tests
  into every build and lists some 60 crates no build has, an AV1 encoder among them. Metadata still
  gives the licences and folders.
- **Licences are accepted by name.** Anything else stops the tool, and so does a missing text or the
  text of a GNU licence in a package that doesn't mention it. A text counts only if it has the words
  of the licence declared, so a file with the right name and the wrong text is noticed.
- **A choice is judged by the licence taken.** `MIT OR GPL-3.0-only` is fine, used under MIT.
  `mix hob.release.check` had a rule of its own that refused any crate naming GPL-3 or AGPL-3, also
  as a choice, and also in the lockfile only for tests or another system. It is gone: the release
  check uses these notices, which cover what is shipped. What isn't shipped has no rule now.
- **Of several licences, MIT first**, because hob is MIT and it asks the least. A package that offers
  Apache-2.0 and has no text is used under that, since its text is the same for everyone and names
  nobody.
- **What a person had to decide is written down for exact versions** in
  `dev/hob/maintainer/notices/by_hand.ex` and in the file itself. A new version stops the tool.
- **The check compares digests.** Making the file needs the sources of every crate for three systems,
  a large download, and CI's quick job has no Rust. So the last line has a digest of the contents and
  one of what they were made from: the lockfile, the manifests, the vendored licences, the versions
  of the Elixir packages and the tool itself. `mix ci` and `mix ci.checks` compare those, without the
  network. `mix hob.release.check` makes the file again and compares it whole.

## Consequences

- Any edit to a native `Cargo.toml` or to the tool, even a comment, asks for a new run. Only hob's
  own version may change without one.
- The digest is against forgetting, not against someone who wants to cheat.
- A licence that applies to a single source file, and is only named there, is found by a person or not
  at all. The ones found by searching the sources are in `by_hand.ex`.
- `wayland-protocols-plasma` stays, though the protocol file hob's blurred windows on KDE need is
  LGPL-2.1-or-later. If that turns out to be a problem, the way out is to drop that effect from
  `compat/gpui_linux`.

## Later the same day: the official crates

With gpui 0.3.0 and gpui-component 1.2.0 everything comes from crates.io, and the changed copies
are other ones. Two things above are no longer so:

- `wayland-protocols-plasma` isn't built any more, and no LGPL text is in the file.
- zbus, zvariant and zgvariant print a value with a function "based on" GLib's, which is
  LGPL-2.1-or-later. It is Rust code of its own with the same output and two of the comments, so
  they stay under MIT. That is a reading of the code, not a lawyer's opinion.

Searching the sources with more words found notices the first file lacked, also in crates that
hadn't changed: Go's in num-bigint-dig, D3's and html5minify's in gpui-component, two blurs in resvg,
and those in color_quant, schemars and uuid.
