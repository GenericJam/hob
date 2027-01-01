//! An edit somebody typed into a text that the app has edited meanwhile.
//!
//! The surface drew one text, and the buffer has a newer one. What was typed is carried past the app's
//! edits into the newest text: both stay, and nothing else changes.

use hob_core::text::{replaced, Change};
use std::ops::Range;
use unicode_segmentation::GraphemeCursor;

/// What was typed, as edits of the newest text, in order and apart, and the caret after them.
#[derive(Debug, PartialEq)]
pub(crate) struct Merged {
    pub(crate) edits: Vec<(Range<usize>, String)>,
    pub(crate) caret: usize,
}

/// What made `newest` of `before`, edit by edit. Without `kept` the two texts are compared.
pub(crate) fn since(
    before: &str,
    newest: &str,
    kept: Option<Vec<Vec<Change>>>,
) -> Vec<Vec<Change>> {
    kept.unwrap_or_else(|| {
        let change = replaced(before, newest).map(|(range, text)| Change {
            start: range.start,
            removed: range.len(),
            inserted: text.len(),
        });
        vec![change.into_iter().collect()]
    })
}

/// `before` became `after` under somebody's hands. `since` is what the app changed in `before`, edit by
/// edit, until it was `newest`. `None` if nothing was typed.
pub(crate) fn merge(
    before: &str,
    after: &str,
    newest: &str,
    since: &[Vec<Change>],
) -> Option<Merged> {
    let (range, typed) = typed(before, after)?;
    // Of what was selected only that is replaced which the app has left as it was.
    let mut at = range.start;
    let mut selected = vec![range];
    for changes in since {
        at = moved(at, changes);
        selected = selected
            .iter()
            .flat_map(|piece| left(piece, changes))
            .collect();
    }
    selected.retain(|piece| !piece.is_empty());

    let next = selected.first().map_or(newest.len(), |piece| piece.start);
    let at = boundary(newest, at).min(next.max(at));
    let end = if next == at && !selected.is_empty() {
        selected.remove(0).end
    } else {
        at
    };
    let mut edits = vec![(at..end, typed.to_string())];
    edits.extend(selected.into_iter().map(|piece| (piece, String::new())));
    edits.retain(|(range, text)| !range.is_empty() || !text.is_empty());

    let mut text = newest.to_string();
    for (range, typed) in edits.iter().rev() {
        text.replace_range(range.clone(), typed);
    }
    let caret = boundary(&text, at + typed.len());
    Some(Merged { edits, caret })
}

/// The range that was replaced and what by, in whole characters as a person sees them.
fn typed<'a>(before: &str, after: &'a str) -> Option<(Range<usize>, &'a str)> {
    let (range, text) = replaced(before, after)?;
    let (mut start, mut old_end, mut new_end) = (range.start, range.end, range.start + text.len());
    while !(is_boundary(before, start) && is_boundary(after, start)) {
        start -= 1;
    }
    while !(is_boundary(before, old_end) && is_boundary(after, new_end)) {
        old_end += 1;
        new_end += 1;
    }
    Some((start..old_end, &after[start..new_end]))
}

/// Where a caret or a selection is after all that changed `since`. What came in at an edge of a
/// selection isn't selected.
pub(crate) fn carried(range: &Range<usize>, since: &[Vec<Change>]) -> Range<usize> {
    since.iter().fold(range.clone(), |range, changes| {
        let pieces = left(&range, changes);
        match (pieces.first(), pieces.last()) {
            (Some(first), Some(last)) => first.start..last.end,
            _ => {
                let at = moved(range.start, changes);
                at..at
            }
        }
    })
}

/// Where a place is after `changes`: behind what came in there, and behind what took the place of the
/// text around it.
fn moved(at: usize, changes: &[Change]) -> usize {
    let (mut removed, mut inserted) = (0, 0);
    for change in changes {
        let end = change.start + change.removed;
        if change.start > at || (change.start == at && change.removed > 0) {
            break;
        }
        if end > at {
            return change.start + inserted - removed + change.inserted;
        }
        removed += change.removed;
        inserted += change.inserted;
    }
    at + inserted - removed
}

/// What is left of a range after `changes`.
fn left(range: &Range<usize>, changes: &[Change]) -> Vec<Range<usize>> {
    let (mut removed, mut inserted) = (0, 0);
    let mut start = range.start;
    let mut pieces = Vec::new();
    for change in changes {
        let end = change.start + change.removed;
        if change.start >= range.end {
            break;
        }
        if change.start > start {
            pieces.push(start + inserted - removed..change.start + inserted - removed);
        }
        start = start.max(end);
        removed += change.removed;
        inserted += change.inserted;
    }
    if start < range.end {
        pieces.push(start + inserted - removed..range.end + inserted - removed);
    }
    pieces
}

fn is_boundary(text: &str, at: usize) -> bool {
    text.is_char_boundary(at)
        && GraphemeCursor::new(at, text.len(), true)
            .is_boundary(text, 0)
            .unwrap_or(true)
}

/// The next place from `at` on that is not inside of what a person sees as one character.
fn boundary(text: &str, at: usize) -> usize {
    (at..text.len())
        .find(|at| is_boundary(text, *at))
        .unwrap_or(text.len())
}

#[cfg(test)]
mod tests {
    use super::*;
    use hob_core::text::{Buffer, Edit, Position, Range as TextRange, Selection, Transaction};
    use proptest::prelude::*;

    fn at(offset: u64) -> Position {
        Position {
            line: 0,
            utf16_offset: offset,
        }
    }

    fn caret() -> Vec<Selection> {
        vec![Selection {
            id: "primary".into(),
            anchor: at(0),
            head: at(0),
            primary: true,
        }]
    }

    /// The app's edits, each `(from, to, text)` in UTF-16 units of the one line `before`.
    fn edited(before: &str, edits: &[(u64, u64, &str)]) -> Buffer {
        let mut buffer = Buffer::new(before.into(), 0, caret()).unwrap();
        let edits = edits.iter().map(|(from, to, text)| Edit {
            range: TextRange {
                start: at(*from),
                end: at(*to),
            },
            text: (*text).into(),
        });
        let transaction = Transaction {
            id: "app".into(),
            base_revision: 0,
            origin: "external".into(),
            edits: edits.collect(),
            selections: caret(),
        };
        buffer.transact(transaction).unwrap();
        buffer
    }

    fn merge_with(
        before: &str,
        after: &str,
        newest: &str,
        kept: Option<Vec<Vec<Change>>>,
    ) -> Option<Merged> {
        merge(before, after, newest, &since(before, newest, kept))
    }

    #[test]
    fn a_selection_is_carried_without_what_came_in_at_its_edges() {
        let change = |start, removed, inserted| Change {
            start,
            removed,
            inserted,
        };
        for (range, since, expected) in [
            (3..3, vec![vec![change(3, 0, 2)]], 5..5),
            (3..3, vec![vec![change(4, 0, 2)]], 3..3),
            (3..6, vec![vec![change(3, 0, 2)]], 5..8),
            (3..6, vec![vec![change(6, 0, 2)]], 3..6),
            (3..6, vec![vec![change(4, 1, 5)]], 3..10),
            (3..6, vec![vec![change(0, 9, 1)]], 1..1),
            (
                3..6,
                vec![vec![change(0, 0, 1)], vec![change(0, 2, 0)]],
                2..5,
            ),
        ] {
            assert_eq!(carried(&range, &since), expected, "{range:?} {since:?}");
        }
    }

    /// The text with the caret as `|`.
    fn merged(buffer: &mut Buffer, before: &str, after: &str) -> String {
        let newest = buffer.snapshot().text;
        let merged = merge_with(before, after, &newest, buffer.changes_since(0)).unwrap();
        buffer
            .apply_from_surface("typed".into(), merged.edits, merged.caret)
            .unwrap();
        let mut text = buffer.snapshot().text;
        text.insert(merged.caret, '|');
        text
    }

    #[test]
    fn what_was_typed_goes_past_what_the_app_did() {
        for (before, edits, after, expected) in [
            ("one", vec![(0, 0, "##")], "onea", "##onea|"),
            // At the same place: the app was first.
            ("one", vec![(3, 3, "##")], "onea", "one##a|"),
            // Two edits with the typed letter between them.
            ("abcd", vec![(0, 0, "#"), (4, 4, "!")], "abxcd", "#abx|cd!"),
            // The app changed a part of what was selected.
            ("abcde", vec![(2, 3, "X")], "aye", "ay|Xe"),
            ("abcde", vec![(2, 2, "X")], "aye", "ay|Xe"),
            ("abcde", vec![(0, 5, "X")], "aye", "Xy|"),
            ("abcde", vec![(1, 4, "")], "ae", "a|e"),
            // A mark that the app put on the letter before the caret.
            ("ae", vec![(2, 2, "\u{301}")], "aex", "ae\u{301}x|"),
            ("ab", vec![(1, 1, "e")], "a\u{301}b", "a\u{301}|eb"),
        ] {
            let mut buffer = edited(before, &edits);
            assert_eq!(
                merged(&mut buffer, before, after),
                expected,
                "{before} {after}"
            );
        }
    }

    #[test]
    fn an_undo_and_a_redo_are_edits_too() {
        let mut buffer = edited("one", &[(0, 0, "##"), (3, 3, "!")]);
        buffer.undo(1).unwrap();
        assert_eq!(buffer.changes_since(1).unwrap().len(), 1);
        assert_eq!(merged(&mut buffer, "one", "oxne"), "ox|ne");
        // From the text with the edit, which was undone and something typed.
        let since = buffer.changes_since(1);
        let newest = buffer.snapshot().text;
        let both = merge_with("##one!", "##one!y", &newest, since).unwrap();
        assert_eq!(both.edits, vec![(4..4, "y".to_string())]);
    }

    #[test]
    fn long_ago_the_texts_are_compared() {
        let merged = merge_with("one", "onea", "##one", None).unwrap();
        assert_eq!(merged.edits, vec![(5..5, "a".to_string())]);
        assert_eq!(merged.caret, 6);
        assert_eq!(merge_with("one", "one", "##one", None), None);
    }

    fn text() -> impl Strategy<Value = Vec<String>> {
        let part = prop_oneof![
            "[a-c]",
            Just("\r\n".to_string()),
            Just("e\u{301}".to_string()),
            Just("\u{301}".to_string()),
            Just("👩\u{200D}👧".to_string()),
            Just("🇩🇪".to_string()),
            Just("\u{200D}".to_string()),
        ];
        proptest::collection::vec(part, 0..8)
    }

    /// `parts` with those from `from` to `to` replaced, and the same as a change.
    fn replace(parts: &[String], from: usize, to: usize, by: &str) -> (String, Change) {
        let (from, to) = (from.min(parts.len()), to.min(parts.len()));
        let (from, to) = (from.min(to), from.max(to));
        let (head, gone) = (parts[..from].concat(), parts[from..to].concat());
        let change = Change {
            start: head.len(),
            removed: gone.len(),
            inserted: by.len(),
        };
        (format!("{head}{by}{}", parts[to..].concat()), change)
    }

    proptest! {
        // Every byte of the text before is marked by its place, so what is left of it can be told.
        #[test]
        fn both_edits_are_in_the_text_and_nothing_else_changes(
            parts in text(),
            (app_from, app_to, app) in (0..9usize, 0..9usize, "[A-C]{0,3}"),
            (from, to, typed) in (0..9usize, 0..9usize, "[x-z]{0,3}"),
            compared in any::<bool>(),
        ) {
            let before = parts.concat();
            let (newest, change) = replace(&parts, app_from, app_to, &app);
            let (after, _) = replace(&parts, from, to, &typed);
            // Without "a" of "aa" it may have been either. What counts is what the comparison saw.
            let since = since(&before, &newest, (!compared).then(|| vec![vec![change]]));
            let Some(merged) = merge(&before, &after, &newest, &since) else {
                prop_assert_eq!(&before, &after);
                return Ok(());
            };

            let mut text = newest.clone();
            for (range, typed) in merged.edits.iter().rev() {
                prop_assert!(text.is_char_boundary(range.start) && text.is_char_boundary(range.end));
                text.replace_range(range.clone(), typed);
            }
            prop_assert!(is_boundary(&text, merged.caret));
            prop_assert!(merged.edits.windows(2).all(|two| two[0].0.end <= two[1].0.start));

            // Both are there, whole.
            prop_assert!(text.contains(&app));
            prop_assert!(text.contains(&typed));
            // What neither touched is there, in its order, and nothing that both took away.
            let (gone, _) = super::typed(&before, &after).unwrap();
            let app_gone = since[0]
                .first()
                .map_or(0..0, |change| change.start..change.start + change.removed);
            let kept: String = before
                .char_indices()
                .filter(|(at, _)| !gone.contains(at) && !app_gone.contains(at))
                .map(|(_, character)| character)
                .collect();
            let rest: String = text.chars().filter(|c| !"ABCxyz".contains(*c)).collect();
            let again: String = merged.edits.iter().map(|(_, typed)| typed.as_str()).collect();
            let again = again.chars().filter(|c| !"xyz".contains(*c)).count();
            prop_assert_eq!(rest.chars().count(), kept.chars().count() + again);
            let mut left = rest.chars();
            prop_assert!(kept.chars().all(|character| left.any(|c| c == character)));
        }
    }
}
