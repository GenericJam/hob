# An app's shortcut goes before scrolling

- Date: 2027-01-01
- Status: accepted (GenericJam/hob#188)
- Adds to: `2027-01-01-what-scrolls-answers-keys.md`

## Context

What scrolls stops the key it takes, and the app's menu items and shortcuts hear only of keys that nothing
stopped. So `{"down", :next}` did nothing with the focus in a list that scrolls, and nobody was told.

## Decision

- **The order is: the control with the focus, the app's menu items and shortcuts, scrolling.** What an app
  has asked for by name is meant; that a box scrolls is a default.
- **Only what would run counts.** A disabled item, a shortcut that rests behind a dialog, or a key that a
  text field keeps leaves the key to scrolling.
- **One function decides it for both** (`asked_for` in `window.rs`), so that no key can fall between them.

## Consequences

- An app with a shortcut on Page Down has to scroll by itself where it still wants that.
- A held key whose shortcut doesn't repeat does nothing while it is held: it doesn't begin to scroll.
