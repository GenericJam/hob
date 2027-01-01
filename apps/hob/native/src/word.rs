//! The words in a style, such as the `flex` of `display: flex`.
//!
//! A style has many of them and nearly all are empty, so one is a byte and not a `String`: its place in
//! the list the schema gives (`STYLE_WORDS`).

use std::num::NonZeroU8;

use crate::STYLE_WORDS;

// A place is a byte, and the last one is for a word that isn't in the list.
const _: () = assert!(STYLE_WORDS.len() < u8::MAX as usize);

/// Read as its text: `style.display.as_deref() == Some("flex")`.
#[derive(Clone, Copy, PartialEq, Eq)]
pub struct Word(NonZeroU8);

impl Word {
    /// One that isn't in the list is given, and does nothing. It reads as the empty text.
    pub fn new(text: &str) -> Self {
        let place = STYLE_WORDS
            .binary_search(&text)
            .map_or(u8::MAX, |place| place as u8 + 1);
        Self(NonZeroU8::new(place).unwrap_or(NonZeroU8::MAX))
    }
}

impl std::ops::Deref for Word {
    type Target = str;

    fn deref(&self) -> &str {
        STYLE_WORDS
            .get(usize::from(self.0.get()) - 1)
            .copied()
            .unwrap_or_default()
    }
}

impl std::fmt::Debug for Word {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        std::fmt::Debug::fmt(&**self, formatter)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_word_is_a_byte_and_reads_as_its_text() {
        assert_eq!(std::mem::size_of::<Option<Word>>(), 1);
        // The search needs them in this order.
        assert!(STYLE_WORDS.windows(2).all(|pair| pair[0] < pair[1]));
        for text in STYLE_WORDS {
            assert_eq!(&*Word::new(text), *text);
        }
        assert_eq!(&*Word::new("sideways"), "");
    }
}
