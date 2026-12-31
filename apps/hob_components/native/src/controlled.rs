use std::ops::Range;

pub use hob_core::controlled::{ControlledBinding, SharedBinding};

/// The smallest edit turning `old` into `new`: the byte range of `old` to replace, the
/// text to put there, and `selection` (byte offsets into `old`) carried over to `new`.
/// Text before the edit keeps its offsets and text after it moves with it. An offset
/// inside it stays put when the replacement is as long (a rewrite, say of case), else
/// goes to the replacement's end (new text). A CRLF is replaced whole: an editor that takes
/// it for one character can't select half of it.
pub fn text_edit<'a>(
    old: &str,
    new: &'a str,
    selection: Range<usize>,
) -> (Range<usize>, &'a str, Range<usize>) {
    let splits_crlf =
        |offset: usize| old[..offset].ends_with('\r') && old[offset..].starts_with('\n');
    let mut prefix = old
        .char_indices()
        .zip(new.chars())
        .find(|((_offset, old), new)| old != new)
        .map_or_else(|| old.len().min(new.len()), |((offset, _old), _new)| offset);
    if splits_crlf(prefix) {
        prefix -= 1;
    }
    let mut suffix = old[prefix..]
        .chars()
        .rev()
        .zip(new[prefix..].chars().rev())
        .take_while(|(old, new)| old == new)
        .map(|(old, _new)| old.len_utf8())
        .sum::<usize>();
    if splits_crlf(old.len() - suffix) {
        suffix -= 1;
    }
    let replaced = prefix..old.len() - suffix;
    let replacement = &new[prefix..new.len() - suffix];
    let carry = |offset: usize| {
        if offset <= replaced.start {
            offset
        } else if offset >= replaced.end {
            offset - replaced.end + replaced.start + replacement.len()
        } else if replacement.len() == replaced.len() {
            let mut offset = offset;
            while !new.is_char_boundary(offset) {
                offset -= 1;
            }
            offset
        } else {
            replaced.start + replacement.len()
        }
    };
    let selection = carry(selection.start)..carry(selection.end);
    (replaced, replacement, selection)
}

/// `text` with each line break (a CRLF as one) a space; `None` when it has none.
pub fn line_breaks_as_spaces(text: &str) -> Option<String> {
    text.contains(['\n', '\r'])
        .then(|| text.replace("\r\n", " ").replace(['\n', '\r'], " "))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn text_edit_replaces_only_what_changed() {
        assert_eq!(
            text_edit("Hydro bill\n", "Hydro bill", 11..11),
            (10..11, "", 10..10)
        );
        assert_eq!(text_edit("hydro", "HYDRO", 3..3), (0..5, "HYDRO", 3..3));
        assert_eq!(text_edit("XAda", "Grace", 1..1), (0..4, "Grace", 5..5));
        assert_eq!(text_edit("a bc", "abc", 3..3), (1..2, "", 2..2));
        assert_eq!(text_edit("abc", "xabc", 1..2), (0..0, "x", 2..3));
        assert_eq!(text_edit("same", "same", 2..2), (4..4, "", 2..2));
        assert_eq!(text_edit("long text", "lo", 9..9), (2..9, "", 2..2));
    }

    #[test]
    fn text_edit_replaces_a_crlf_whole() {
        assert_eq!(text_edit("\r\n", "\n", 2..2), (0..2, "\n", 1..1));
        assert_eq!(text_edit("a\r\n", "a\r", 0..0), (1..3, "\r", 0..0));
        assert_eq!(text_edit("a\r\nb", "a\rb", 4..4), (1..3, "\r", 3..3));
        // One that stays, or is new, is no edit of the text beside it.
        assert_eq!(text_edit("a\r\nb", "a\r\nc", 0..0), (3..4, "c", 0..0));
        assert_eq!(text_edit("ab", "a\r\nb", 0..0), (1..1, "\r\n", 0..0));
    }

    #[test]
    fn line_breaks_become_single_spaces() {
        assert_eq!(line_breaks_as_spaces("Rent"), None);
        assert_eq!(
            line_breaks_as_spaces("Rent\r\nnote\nfor\rMarch").as_deref(),
            Some("Rent note for March")
        );
    }

    #[test]
    fn text_edit_keeps_offsets_on_character_boundaries() {
        // "é" and "ü" are two bytes: a caret kept inside a rewrite must not split one.
        assert_eq!(text_edit("éa", "éb", 3..3), (2..3, "b", 3..3));
        let (replaced, replacement, selection) = text_edit("ab", "ü", 1..1);
        assert_eq!((replaced, replacement), (0..2, "ü"));
        assert_eq!(selection, 0..0);
        let (_replaced, _replacement, selection) = text_edit("abcd", "üa", 1..1);
        assert_eq!(selection, 3..3);
    }
}
