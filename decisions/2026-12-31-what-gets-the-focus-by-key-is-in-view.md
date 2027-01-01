# What gets the focus by key is in view

- Date: 2026-12-31
- Status: accepted
- Source: hob#156, found in the review of #148; WCAG 2.4.11

## Context

Tab went to a row out of view and the list stayed where it was, so the focus was where nobody saw it.
`Hob.Test.click` on such a row clicked a point outside of the list and said nothing. GPUI's virtual
`List` follows a request to scroll, a scrolling `div` follows none.

## Decision

- **An element is brought into view when a key moves the focus to it, or the app does**
  (`Hob.Socket.focus/2`), as `focus()` in a browser. Also when a test clicks or hovers over it.
- **Nothing else scrolls.** A click doesn't, as the element was in view to be clicked. Neither does a new
  frame. The request is for one frame, so somebody who turns the wheel isn't pulled back.
- **Every scrolling element around it moves, from the inside out, by the shortest way,** and not at all if
  the element is in view. One that is larger than the view shows its start, and stays there.
- **It is in our copy of GPUI** (`src/reveal.rs`), where the element, its focus and what scrolls around it
  are known in the same pass. So it holds for every control.
- **A test's click that can't bring the element into view raises.** Something hides it that doesn't
  scroll, and a person couldn't click it either.
- **The inspector goes on turning the wheel,** as a person does, and begins with the outer list when the
  inner one is out of view.

## Consequences

- The frame that looks for the element still shows the old place. The next one is scrolled.
- Rows that a virtual list doesn't draw aren't reached by Tab, as before. It goes from the last row in
  view to what comes after the list.
