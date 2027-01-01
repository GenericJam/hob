#[cfg(feature = "components")]
use crate::TextEdit;
use crate::{
    TextPosition, TextRange, TextSelection, TextSnapshot, TextTransaction, TransactionResult,
};
use hob_core::text as core;
#[cfg(feature = "components")]
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;

#[cfg(feature = "components")]
use futures::channel::mpsc::Sender;

#[cfg(feature = "components")]
static NEXT_NATIVE_TRANSACTION_ID: AtomicU64 = AtomicU64::new(1);
#[cfg(feature = "components")]
pub(crate) fn next_native_transaction_id(surface_id: &str) -> String {
    let sequence = NEXT_NATIVE_TRANSACTION_ID.fetch_add(1, Ordering::Relaxed);
    format!("native-{surface_id}-{sequence}")
}

pub(crate) struct TextBufferResource {
    state: Mutex<core::Buffer>,
    #[cfg(feature = "components")]
    surfaces: Mutex<Surfaces>,
}

/// The surfaces that show a buffer, to be told of edits that they didn't make.
#[cfg(feature = "components")]
#[derive(Default)]
struct Surfaces {
    shown_in: Vec<(SurfaceId, Sender<()>)>,
    /// Whose caret the buffer has: the last one that typed or moved it.
    caret_of: Option<SurfaceId>,
}

/// One surface on the screen. Two can have the same id in two windows.
#[cfg(feature = "components")]
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct SurfaceId(u64);

#[cfg(feature = "components")]
impl SurfaceId {
    pub(crate) fn next() -> Self {
        static NEXT: AtomicU64 = AtomicU64::new(1);
        Self(NEXT.fetch_add(1, Ordering::Relaxed))
    }
}

/// What a surface has to catch up with.
#[cfg(feature = "components")]
pub(crate) struct News {
    pub(crate) snapshot: TextSnapshot,
    /// Edit by edit, or `None` if they are too long ago.
    pub(crate) since: Option<Vec<Vec<core::Change>>>,
    /// The caret in `snapshot` is another surface's.
    pub(crate) caret_of_another: bool,
}
#[rustler::resource_impl]
impl rustler::Resource for TextBufferResource {}

/// What somebody typed, as it went into `newest`, the text with the app's edits.
#[cfg(feature = "components")]
pub(crate) struct MergedEdit {
    /// The app's edits.
    pub(crate) since: Vec<Vec<core::Change>>,
    pub(crate) newest: String,
    pub(crate) edits: Vec<(std::ops::Range<usize>, String)>,
    pub(crate) caret: usize,
    pub(crate) selection: TextSelection,
    pub(crate) transaction: TextTransaction,
    pub(crate) revision: u64,
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) enum TextBufferError {
    InvalidPosition,
    InvalidRange,
    InvalidSelection,
    OverlappingEdits,
    StaleRevision(u64),
    TransactionConflict,
    NothingToUndo,
    NothingToRedo,
    #[cfg(feature = "components")]
    NoChange,
    LockFailed,
}

impl TextBufferResource {
    pub(crate) fn new(
        text: String,
        revision: u64,
        selections: Vec<TextSelection>,
    ) -> Result<Self, TextBufferError> {
        Ok(Self {
            state: Mutex::new(
                core::Buffer::new(
                    text,
                    revision,
                    selections.into_iter().map(to_core_selection).collect(),
                )
                .map_err(map_error)?,
            ),
            #[cfg(feature = "components")]
            surfaces: Mutex::default(),
        })
    }
    #[cfg(feature = "components")]
    pub(crate) fn revision(&self) -> Result<u64, TextBufferError> {
        Ok(self
            .state
            .lock()
            .map_err(|_| TextBufferError::LockFailed)?
            .revision())
    }
    pub(crate) fn snapshot(&self) -> Result<TextSnapshot, TextBufferError> {
        Ok(from_core_snapshot(
            self.state
                .lock()
                .map_err(|_| TextBufferError::LockFailed)?
                .snapshot(),
        ))
    }
    pub(crate) fn transact(
        &self,
        transaction: TextTransaction,
    ) -> Result<TransactionResult, TextBufferError> {
        self.edit(|buffer| buffer.transact(to_core_transaction(transaction)))
            .map(from_core_result)
    }
    pub(crate) fn undo(&self, revision: u64) -> Result<TextSnapshot, TextBufferError> {
        self.edit(|buffer| buffer.undo(revision))
            .map(from_core_snapshot)
    }
    pub(crate) fn redo(&self, revision: u64) -> Result<TextSnapshot, TextBufferError> {
        self.edit(|buffer| buffer.redo(revision))
            .map(from_core_snapshot)
    }
    /// An edit of the app's, which every surface with this buffer draws.
    fn edit<T>(
        &self,
        edit: impl FnOnce(&mut core::Buffer) -> Result<T, core::Error>,
    ) -> Result<T, TextBufferError> {
        let result = edit(&mut *self.state.lock().map_err(|_| TextBufferError::LockFailed)?)
            .map_err(map_error)?;
        #[cfg(feature = "components")]
        self.tell_all_but(None);
        Ok(result)
    }
    /// Has every surface draw the text, but not the one that was typed in.
    #[cfg(feature = "components")]
    fn tell_all_but(&self, typed_in: Option<SurfaceId>) {
        if let Ok(mut surfaces) = self.surfaces.lock() {
            // One that is full has been told and hasn't drawn yet.
            surfaces.shown_in.retain_mut(|(id, redraw)| {
                Some(*id) == typed_in || !redraw.try_send(()).is_err_and(|e| e.is_disconnected())
            });
        }
    }
    /// Has `surface` told of every edit it doesn't make.
    #[cfg(feature = "components")]
    pub(crate) fn tell(&self, surface: SurfaceId, redraw: &Sender<()>) {
        if let Ok(mut surfaces) = self.surfaces.lock() {
            surfaces
                .shown_in
                .retain(|(id, known)| *id != surface && !known.is_closed());
            surfaces.shown_in.push((surface, redraw.clone()));
        }
    }
    /// `surface` shows another buffer now.
    #[cfg(feature = "components")]
    pub(crate) fn forget(&self, surface: SurfaceId) {
        if let Ok(mut surfaces) = self.surfaces.lock() {
            surfaces.shown_in.retain(|(id, _redraw)| *id != surface);
        }
    }
    #[cfg(feature = "components")]
    fn caret_is_of(&self, surface: SurfaceId) {
        if let Ok(mut surfaces) = self.surfaces.lock() {
            surfaces.caret_of = Some(surface);
        }
    }
    /// The text now, and what has changed in the one `surface` shows, that of `revision`.
    #[cfg(feature = "components")]
    pub(crate) fn news(&self, revision: u64, surface: SurfaceId) -> Result<News, TextBufferError> {
        let buffer = self.state.lock().map_err(|_| TextBufferError::LockFailed)?;
        let surfaces = self
            .surfaces
            .lock()
            .map_err(|_| TextBufferError::LockFailed)?;
        // One that is gone has left its caret to whoever shows the text now.
        let caret_of_another = surfaces.shown_in.iter().any(|(id, redraw)| {
            *id != surface && Some(*id) == surfaces.caret_of && !redraw.is_closed()
        });
        Ok(News {
            snapshot: from_core_snapshot(buffer.snapshot()),
            since: buffer.changes_since(revision),
            caret_of_another,
        })
    }
    /// What somebody typed into `before`, the text at `revision`, in the newest text
    /// (`crate::text_merge`).
    #[cfg(feature = "components")]
    pub(crate) fn merge_from_surface(
        &self,
        surface: SurfaceId,
        revision: u64,
        id: String,
        before: &str,
        after: &str,
    ) -> Result<MergedEdit, TextBufferError> {
        let mut buffer = self.state.lock().map_err(|_| TextBufferError::LockFailed)?;
        let newest = buffer.snapshot().text;
        let since = crate::text_merge::since(before, &newest, buffer.changes_since(revision));
        let merged = crate::text_merge::merge(before, after, &newest, &since)
            .ok_or(TextBufferError::NoChange)?;
        let (transaction, revision) = buffer
            .apply_from_surface(id, merged.edits.clone(), merged.caret)
            .map_err(map_error)?;
        let transaction = from_core_transaction(transaction);
        self.caret_is_of(surface);
        drop(buffer);
        self.tell_all_but(Some(surface));
        Ok(MergedEdit {
            since,
            newest,
            edits: merged.edits,
            caret: merged.caret,
            selection: transaction.selections[0].clone(),
            transaction,
            revision,
        })
    }
    #[cfg(feature = "components")]
    pub(crate) fn replace_from_surface(
        &self,
        surface: SurfaceId,
        revision: u64,
        id: String,
        text: String,
        selection: TextSelection,
    ) -> Result<(TextTransaction, u64), TextBufferError> {
        let mut buffer = self.state.lock().map_err(|_| TextBufferError::LockFailed)?;
        let (transaction, revision) = buffer
            .replace_from_surface(revision, id, text, to_core_selection(selection))
            .map_err(map_error)?;
        self.caret_is_of(surface);
        drop(buffer);
        self.tell_all_but(Some(surface));
        Ok((from_core_transaction(transaction), revision))
    }
    #[cfg(feature = "components")]
    pub(crate) fn update_selection_from_surface(
        &self,
        surface: SurfaceId,
        revision: u64,
        selection: TextSelection,
    ) -> Result<u64, TextBufferError> {
        let mut buffer = self.state.lock().map_err(|_| TextBufferError::LockFailed)?;
        let revision = buffer
            .update_selection_from_surface(revision, to_core_selection(selection))
            .map_err(map_error)?;
        self.caret_is_of(surface);
        Ok(revision)
    }
}

include!("generated/text_conversions.rs");

#[cfg(any(test, feature = "components"))]
pub(crate) fn position_to_byte_offset(
    text: &str,
    position: &TextPosition,
) -> Result<usize, TextBufferError> {
    core::position_to_byte_offset(text, &to_core_position(position.clone())).map_err(map_error)
}
#[cfg(any(test, feature = "components"))]
pub(crate) fn range_to_byte_range(
    text: &str,
    range: &TextRange,
) -> Result<std::ops::Range<usize>, TextBufferError> {
    core::range_to_byte_range(text, &to_core_range(range.clone())).map_err(map_error)
}
#[cfg(any(test, feature = "components"))]
pub(crate) fn selection_to_byte_range(
    text: &str,
    selection: &TextSelection,
) -> Result<std::ops::Range<usize>, TextBufferError> {
    core::selection_to_byte_range(text, &to_core_selection(selection.clone())).map_err(map_error)
}
#[cfg(any(test, feature = "components"))]
pub(crate) fn byte_range_to_selection(
    text: &str,
    range: std::ops::Range<usize>,
) -> Result<TextSelection, TextBufferError> {
    core::byte_range_to_selection(text, range)
        .map(from_core_selection)
        .map_err(map_error)
}

#[cfg(test)]
mod conversion_tests {
    use super::*;

    #[test]
    fn core_errors_preserve_boundary_variants() {
        let cases = [
            (
                core::Error::InvalidPosition,
                TextBufferError::InvalidPosition,
            ),
            (core::Error::InvalidRange, TextBufferError::InvalidRange),
            (
                core::Error::InvalidSelection,
                TextBufferError::InvalidSelection,
            ),
            (
                core::Error::OverlappingEdits,
                TextBufferError::OverlappingEdits,
            ),
            (
                core::Error::TransactionConflict,
                TextBufferError::TransactionConflict,
            ),
            (core::Error::NothingToUndo, TextBufferError::NothingToUndo),
            (core::Error::NothingToRedo, TextBufferError::NothingToRedo),
            (
                core::Error::StaleRevision(u64::MAX),
                TextBufferError::StaleRevision(u64::MAX),
            ),
        ];
        for (source, expected) in cases {
            assert_eq!(map_error(source), expected);
        }
        #[cfg(feature = "components")]
        assert_eq!(map_error(core::Error::NoChange), TextBufferError::NoChange);
        #[cfg(not(feature = "components"))]
        assert_eq!(
            map_error(core::Error::NoChange),
            TextBufferError::TransactionConflict
        );
    }

    #[test]
    fn transaction_and_snapshot_conversions_preserve_nested_values() {
        let selection = core::Selection {
            id: "primary".into(),
            anchor: core::Position {
                line: 2,
                utf16_offset: 3,
            },
            head: core::Position {
                line: 0,
                utf16_offset: 0,
            },
            primary: true,
        };
        let transaction = core::Transaction {
            id: "tx-λ".into(),
            base_revision: 42,
            origin: "external".into(),
            edits: vec![core::Edit {
                range: core::Range {
                    start: selection.head.clone(),
                    end: selection.anchor.clone(),
                },
                text: "hello 🎉".into(),
            }],
            selections: vec![selection.clone()],
        };
        #[cfg(feature = "components")]
        assert_eq!(
            to_core_transaction(from_core_transaction(transaction.clone())),
            transaction
        );
        #[cfg(not(feature = "components"))]
        let _ = transaction;

        let snapshot = from_core_snapshot(core::Snapshot {
            revision: 43,
            text: "hello 🎉".into(),
            selections: vec![selection.clone()],
            can_undo: true,
            can_redo: false,
        });
        assert_eq!(snapshot.revision, 43);
        assert_eq!(snapshot.text, "hello 🎉");
        assert!(snapshot.can_undo);
        assert!(!snapshot.can_redo);
        assert_eq!(to_core_selection(snapshot.selections[0].clone()), selection);
        let result = from_core_result(core::TransactionResult {
            revision: 43,
            duplicate: true,
            selections: vec![selection.clone()],
        });
        assert_eq!(result.revision, 43);
        assert!(result.duplicate);
        assert_eq!(to_core_selection(result.selections[0].clone()), selection);
    }

    #[test]
    fn selection_round_trip_preserves_identity_direction_and_primary_flag() {
        let selection = TextSelection {
            id: "secondary-λ".into(),
            anchor: TextPosition {
                line: u64::MAX,
                utf16_offset: 4,
            },
            head: TextPosition {
                line: 2,
                utf16_offset: 1,
            },
            primary: false,
        };
        assert_eq!(
            from_core_selection(to_core_selection(selection.clone())),
            selection
        );
    }

    #[test]
    fn range_conversion_preserves_endpoints_without_normalizing() {
        let range = TextRange {
            start: TextPosition {
                line: 9,
                utf16_offset: 4,
            },
            end: TextPosition {
                line: 2,
                utf16_offset: 1,
            },
        };
        let converted = to_core_range(range.clone());
        assert_eq!(converted.start.line, range.start.line);
        assert_eq!(converted.start.utf16_offset, range.start.utf16_offset);
        assert_eq!(converted.end.line, range.end.line);
        assert_eq!(converted.end.utf16_offset, range.end.utf16_offset);
        #[cfg(feature = "components")]
        assert_eq!(from_core_range(converted), range);
    }
}
