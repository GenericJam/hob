//! HOB PATCH: files dragged from another program over X11 (XDND), as a state machine that talks to
//! nobody. `client.rs` does what it says.
//!
//! The other program is a stranger. It says how much it sends, when, and whether at all, and any
//! program can send any message to any window. So:
//!
//! - every message must name the source and the window of the drag that is under way;
//! - each drag gets its list on a window made for it (`Request::requestor`), which goes when the
//!   list has come or was given up. What an earlier drag still sends finds no window;
//! - no more than `MAX_LIST_BYTES` are read from the X server, and the server is not asked for
//!   what is over. Of what was read no more than `MAX_FILES` are made paths;
//! - the list has `TIME_LIMIT` to come. The one timer for that runs only while it is awaited.
//!
//! What this costs the thread that draws: each piece is one question to the X server for at most
//! what is left of `MAX_LIST_BYTES`, and the list is read into paths once.

use gpui_util::collections::FxHashSet;
use smallvec::SmallVec;
use std::{
    borrow::Cow, ffi::OsStr, fmt, os::unix::ffi::OsStrExt, path::PathBuf, time::Duration,
};
use x11rb::protocol::xproto::{Atom, SelectionNotifyEvent, Window};

/// The longest list of files that is taken, as the other program writes it.
pub(super) const MAX_LIST_BYTES: usize = 16 * 1024 * 1024;

/// The most files that are taken. A short name takes many times its bytes in memory.
pub(super) const MAX_FILES: usize = 100_000;

/// From asking for the list until all of it has to be there.
pub(super) const TIME_LIMIT: Duration = Duration::from_secs(10);

/// The atoms that matter here.
#[derive(Clone, Copy, Debug)]
pub(super) struct Names {
    pub(super) selection: Atom,
    pub(super) data: Atom,
    pub(super) uri_list: Atom,
    pub(super) incr: Atom,
}

/// One drag over one window, from XdndEnter on.
#[derive(Debug)]
pub(super) struct Drag {
    /// The other program's window.
    pub(super) source: Window,
    /// Ours.
    pub(super) target: Window,
    /// Whether it offers a list of files. A drag of anything else is not taken.
    offers_files: bool,
    /// It was let go before the list was there.
    pub(super) dropped: bool,
    stage: Stage,
}

#[derive(Debug)]
enum Stage {
    /// Not asked for yet.
    Idle,
    /// Asked for.
    Requested(Request),
    /// Coming in pieces (INCR).
    Receiving(Request, Vec<u8>),
    Done(Outcome),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Request {
    /// The window the list comes to.
    pub(super) requestor: Window,
    /// The time it was asked with, which the answer repeats.
    pub(super) time: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Outcome {
    /// Our window was given the files.
    Files,
    /// Our window was told that they are too many.
    TooLarge,
    /// Our window knows nothing of it.
    Failed,
}

/// Why there are no files.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Failure {
    TooLarge,
    /// The source answered that it gives none.
    NotGiven,
    /// What came is no list of files.
    WrongType,
    /// None of it is a file of this computer.
    NoFiles,
    /// Not all of it came in `TIME_LIMIT`.
    Late,
    /// The X server gave an error.
    Unreadable,
}

impl fmt::Display for Failure {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(match self {
            Self::TooLarge => "it has more than 100,000 files, or a list of them longer than 16 MiB",
            Self::NotGiven => "the other program gave no list of its files",
            Self::WrongType => "the other program sent something else than a list of files",
            Self::NoFiles => "nothing in it is a file of this computer",
            Self::Late => "the other program didn't send all of its list of files in 10 seconds",
            Self::Unreadable => "its list of files couldn't be read",
        })
    }
}

/// What the X server had on the requestor's window.
#[derive(Debug)]
pub(super) struct Piece {
    pub(super) kind: Atom,
    /// Bits in a unit of it: 8, 16 or 32.
    pub(super) format: u8,
    pub(super) bytes: Vec<u8>,
    /// There is more than was asked for.
    pub(super) more: bool,
}

/// What a piece leads to.
#[derive(Debug, PartialEq, Eq)]
pub(super) enum Step {
    Wait,
    /// It is over: with the whole list, or without.
    End(Result<Vec<u8>, Failure>),
}

/// What becomes of the files when they are let go.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Dropped {
    /// The list isn't there yet. `Drag::settle` says what then.
    Wait,
    /// Our window has them, and is told of the drop.
    Taken,
    /// Our window was told that they are too many, and is told of the drop. The source hears that
    /// nothing was taken.
    Refused,
    /// The source hears that nothing was taken.
    Nothing,
}

impl Drag {
    pub(super) fn new(source: Window, target: Window, offers_files: bool) -> Self {
        Self {
            source,
            target,
            offers_files,
            dropped: false,
            stage: Stage::Idle,
        }
    }

    /// Whether a message about a drag from `source` over `target` is about this one.
    pub(super) fn is(&self, source: Window, target: Window) -> bool {
        self.source == source && self.target == target
    }

    /// Whether the source is told that it may drop here.
    pub(super) fn welcome(&self) -> bool {
        self.offers_files && !matches!(self.stage, Stage::Done(Outcome::Failed))
    }

    /// Whether the list has yet to be asked for.
    pub(super) fn wants_list(&self) -> bool {
        self.offers_files && matches!(self.stage, Stage::Idle)
    }

    pub(super) fn requested(&mut self, request: Request) {
        self.stage = Stage::Requested(request);
    }

    /// The request under way.
    pub(super) fn request(&self) -> Option<Request> {
        match &self.stage {
            Stage::Requested(request) | Stage::Receiving(request, _) => Some(*request),
            Stage::Idle | Stage::Done(_) => None,
        }
    }

    /// Whether our window was told that something is over it, and so has to be told that it left.
    pub(super) fn announced(&self) -> bool {
        matches!(
            self.stage,
            Stage::Done(Outcome::Files | Outcome::TooLarge)
        )
    }

    /// The source says that the list is there, or that there is none. `None`: that is no answer to
    /// what was asked. Otherwise whether there is something to read.
    pub(super) fn answered(&self, notice: &SelectionNotifyEvent, names: &Names) -> Option<bool> {
        let Stage::Requested(request) = &self.stage else {
            return None;
        };
        let ours = notice.requestor == request.requestor
            && notice.selection == names.selection
            && notice.target == names.uri_list
            && notice.time == request.time;
        match notice.property {
            x11rb::NONE if ours => Some(false),
            property if ours && property == names.data => Some(true),
            _other => None,
        }
    }

    /// Whether a change of `property` on `window` is the next piece of the list.
    pub(super) fn awaits_piece(&self, window: Window, property: Atom, names: &Names) -> bool {
        matches!(&self.stage, Stage::Receiving(request, _) if request.requestor == window)
            && property == names.data
    }

    /// How many bytes may still come. One more is asked for, to see that there is more.
    pub(super) fn room(&self) -> usize {
        match &self.stage {
            Stage::Receiving(_, list) => MAX_LIST_BYTES - list.len(),
            _other => MAX_LIST_BYTES,
        }
    }

    /// Takes what was read.
    pub(super) fn read(&mut self, piece: Piece, names: &Names) -> Step {
        if piece.more || piece.bytes.len() > self.room() {
            return Step::End(Err(Failure::TooLarge));
        }
        let is_list = piece.kind == names.uri_list && piece.format == 8;
        match &mut self.stage {
            Stage::Requested(request) if piece.kind == names.incr && piece.format == 32 => {
                // At least so much will come, says the source.
                let announced = piece.bytes.first_chunk().copied().map(u32::from_ne_bytes);
                if announced.is_some_and(|bytes| bytes as usize > MAX_LIST_BYTES) {
                    return Step::End(Err(Failure::TooLarge));
                }
                self.stage = Stage::Receiving(*request, Vec::new());
                Step::Wait
            }
            Stage::Requested(_) if is_list => Step::End(Ok(piece.bytes)),
            // Told of a piece that was read with the one before.
            Stage::Receiving(..) if piece.kind == x11rb::NONE => Step::Wait,
            Stage::Receiving(_, list) if is_list && piece.bytes.is_empty() => {
                Step::End(Ok(std::mem::take(list)))
            }
            Stage::Receiving(_, list) if is_list => {
                list.extend_from_slice(&piece.bytes);
                Step::Wait
            }
            _other => Step::End(Err(Failure::WrongType)),
        }
    }

    /// The end of the request, with what became of it. Says what becomes of a drop that was
    /// waiting for it, or `None` if the files haven't been let go.
    pub(super) fn settle(&mut self, result: Result<(), Failure>) -> Option<Dropped> {
        self.stage = Stage::Done(match result {
            Ok(()) => Outcome::Files,
            Err(Failure::TooLarge) => Outcome::TooLarge,
            Err(_) => Outcome::Failed,
        });
        self.dropped.then(|| self.let_go())
    }

    /// The files were let go over our window.
    pub(super) fn let_go(&mut self) -> Dropped {
        match self.stage {
            Stage::Requested(_) | Stage::Receiving(..) => {
                self.dropped = true;
                Dropped::Wait
            }
            Stage::Done(Outcome::Files) => Dropped::Taken,
            Stage::Done(Outcome::TooLarge) => Dropped::Refused,
            Stage::Done(Outcome::Failed) | Stage::Idle => Dropped::Nothing,
        }
    }
}

/// The paths in a `text/uri-list`, each once, and how many of its lines are no file of this computer.
///
/// Byte for byte: a name needn't be UTF-8, whether the source writes such a byte as `%E9` or as it
/// is. `computer` is this one's name, which some programs put into a `file://` address.
pub(super) fn uri_list_paths(
    list: &[u8],
    computer: &[u8],
) -> Result<(SmallVec<[PathBuf; 2]>, usize), Failure> {
    let mut others = 0;
    let mut paths = SmallVec::new();
    let mut seen = FxHashSet::default();
    let lines = list
        .split(|byte| matches!(byte, b'\r' | b'\n'))
        .map(<[u8]>::trim_ascii)
        .filter(|line| !line.is_empty() && !line.starts_with(b"#"));
    for line in lines {
        let Some(path) = file_path(line, computer) else {
            others += 1;
            continue;
        };
        if seen.contains(&path) {
            continue;
        }
        if paths.len() == MAX_FILES {
            return Err(Failure::TooLarge);
        }
        paths.push(PathBuf::from(OsStr::from_bytes(&path)));
        seen.insert(path);
    }
    Ok((paths, others))
}

fn file_path<'a>(uri: &'a [u8], computer: &[u8]) -> Option<Cow<'a, [u8]>> {
    let (scheme, rest) = uri.split_at_checked(b"file:".len())?;
    if !scheme.eq_ignore_ascii_case(b"file:") {
        return None;
    }
    let path = match rest.strip_prefix(b"//") {
        Some(rest) => {
            let (host, path) = rest.split_at(rest.iter().position(|byte| *byte == b'/')?);
            let here = host.is_empty()
                || host.eq_ignore_ascii_case(b"localhost")
                || host.eq_ignore_ascii_case(computer);
            here.then_some(path)?
        }
        None => rest,
    };
    let path = unescaped(path);
    // No path has a zero in it. A made-up one could pass for something else further on.
    (path.starts_with(b"/") && !path.contains(&0)).then_some(path)
}

/// `%E9` as its byte. A `%` that isn't followed by two hex digits stays.
fn unescaped(text: &[u8]) -> Cow<'_, [u8]> {
    if !text.contains(&b'%') {
        return Cow::Borrowed(text);
    }
    let digit = |at: usize| char::from(*text.get(at)?).to_digit(16);
    let mut bytes = Vec::with_capacity(text.len());
    let mut at = 0;
    while let Some(byte) = text.get(at) {
        match (byte, digit(at + 1), digit(at + 2)) {
            (b'%', Some(high), Some(low)) => {
                bytes.push((high * 16 + low) as u8);
                at += 3;
            }
            _plain => {
                bytes.push(*byte);
                at += 1;
            }
        }
    }
    Cow::Owned(bytes)
}

/// This computer's name, or nothing.
pub(super) fn computer_name() -> Vec<u8> {
    let mut name = [0u8; 256];
    // Safety: it writes no more than it is told there is room for.
    let status = unsafe { libc::gethostname(name.as_mut_ptr().cast(), name.len()) };
    let end = name.iter().position(|byte| *byte == 0);
    match (status, end) {
        (0, Some(end)) => name[..end].to_vec(),
        _unknown => Vec::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NAMES: Names = Names {
        selection: 1,
        data: 2,
        uri_list: 3,
        incr: 4,
    };
    const TEXT: Atom = 5;
    const REQUEST: Request = Request {
        requestor: 70,
        time: 1_000,
    };

    fn requested() -> Drag {
        let mut drag = Drag::new(50, 60, true);
        assert!(drag.wants_list());
        drag.requested(REQUEST);
        assert!(!drag.wants_list());
        drag
    }

    fn receiving() -> Drag {
        let mut drag = requested();
        assert_eq!(drag.read(incr(10), &NAMES), Step::Wait);
        drag
    }

    fn incr(size: u32) -> Piece {
        Piece {
            kind: NAMES.incr,
            format: 32,
            bytes: size.to_ne_bytes().to_vec(),
            more: false,
        }
    }

    fn list(bytes: &[u8]) -> Piece {
        Piece {
            kind: NAMES.uri_list,
            format: 8,
            bytes: bytes.to_vec(),
            more: false,
        }
    }

    fn notice() -> SelectionNotifyEvent {
        SelectionNotifyEvent {
            response_type: 31,
            sequence: 0,
            time: REQUEST.time,
            requestor: REQUEST.requestor,
            selection: NAMES.selection,
            target: NAMES.uri_list,
            property: NAMES.data,
        }
    }

    #[test]
    fn a_list_comes_at_once_or_in_pieces() {
        assert_eq!(
            requested().read(list(b"abc"), &NAMES),
            Step::End(Ok(b"abc".to_vec()))
        );
        let mut drag = receiving();
        assert_eq!(drag.read(list(b"ab"), &NAMES), Step::Wait);
        assert_eq!(drag.read(list(b"c"), &NAMES), Step::Wait);
        assert_eq!(drag.read(list(b""), &NAMES), Step::End(Ok(b"abc".to_vec())));
    }

    #[test]
    fn only_the_answer_to_this_request_is_one() {
        let drag = requested();
        assert_eq!(drag.answered(&notice(), &NAMES), Some(true));
        let none = SelectionNotifyEvent { property: x11rb::NONE, ..notice() };
        assert_eq!(drag.answered(&none, &NAMES), Some(false));

        for stranger in [
            SelectionNotifyEvent { requestor: 71, ..notice() },
            SelectionNotifyEvent { requestor: 60, ..notice() },
            SelectionNotifyEvent { selection: 9, ..notice() },
            SelectionNotifyEvent { target: TEXT, ..notice() },
            SelectionNotifyEvent { property: 9, ..notice() },
            SelectionNotifyEvent { time: 999, ..notice() },
            SelectionNotifyEvent { time: 999, property: x11rb::NONE, ..notice() },
        ] {
            assert_eq!(drag.answered(&stranger, &NAMES), None, "{stranger:?}");
        }
        // Nor a second one, or one that nobody asked for.
        assert_eq!(receiving().answered(&notice(), &NAMES), None);
        assert_eq!(Drag::new(50, 60, true).answered(&notice(), &NAMES), None);
    }

    #[test]
    fn a_piece_counts_only_on_the_window_of_this_request() {
        assert!(receiving().awaits_piece(70, NAMES.data, &NAMES));
        assert!(!receiving().awaits_piece(71, NAMES.data, &NAMES));
        assert!(!receiving().awaits_piece(60, NAMES.data, &NAMES));
        assert!(!receiving().awaits_piece(70, 9, &NAMES));
        assert!(!requested().awaits_piece(70, NAMES.data, &NAMES));
    }

    #[test]
    fn more_than_the_limit_ends_it_whoever_tells() {
        let too_large = Step::End(Err(Failure::TooLarge));
        // The X server has more than was asked for, at once or in a piece.
        let more = || Piece { more: true, ..list(b"a") };
        assert_eq!(requested().read(more(), &NAMES), too_large);
        assert_eq!(receiving().read(more(), &NAMES), too_large);
        // The source announces it, before anything has come.
        assert_eq!(requested().read(incr(1 << 30), &NAMES), too_large);
        assert_eq!(requested().read(incr(MAX_LIST_BYTES as u32), &NAMES), Step::Wait);
        // The pieces add up to it, though each is small and little was announced.
        let mut drag = receiving();
        let piece = vec![b'a'; MAX_LIST_BYTES / 4];
        for taken in 1..=4 {
            assert_eq!(drag.read(list(&piece), &NAMES), Step::Wait);
            assert_eq!(drag.room(), MAX_LIST_BYTES - taken * piece.len());
        }
        assert_eq!(drag.read(list(b"a"), &NAMES), too_large);
    }

    #[test]
    fn anything_but_a_list_of_files_ends_it() {
        let wrong = Step::End(Err(Failure::WrongType));
        let text = || Piece { kind: TEXT, ..list(b"file:///a") };
        let numbers = || Piece { format: 32, ..list(b"file:///a..") };
        let gone = || Piece { kind: x11rb::NONE, format: 0, ..list(b"") };
        for mut drag in [requested(), receiving()] {
            assert_eq!(drag.read(text(), &NAMES), wrong);
        }
        assert_eq!(requested().read(numbers(), &NAMES), wrong);
        assert_eq!(receiving().read(numbers(), &NAMES), wrong);
        assert_eq!(receiving().read(incr(5), &NAMES), wrong);
        let bytes = Piece { format: 8, ..incr(5) };
        assert_eq!(requested().read(bytes, &NAMES), wrong);
        assert_eq!(requested().read(gone(), &NAMES), wrong);
        // Its last piece may have been read with the one before.
        assert_eq!(receiving().read(gone(), &NAMES), Step::Wait);
    }

    #[test]
    fn a_drop_waits_for_the_list_and_is_told_as_it_ends() {
        for (result, dropped, welcome, announced) in [
            (Ok(()), Dropped::Taken, true, true),
            (Err(Failure::TooLarge), Dropped::Refused, true, true),
            (Err(Failure::Late), Dropped::Nothing, false, false),
            (Err(Failure::NoFiles), Dropped::Nothing, false, false),
        ] {
            for mut drag in [requested(), receiving()] {
                assert_eq!(drag.let_go(), Dropped::Wait);
                assert_eq!(drag.settle(result), Some(dropped));
            }
            let mut drag = requested();
            assert!(drag.welcome() && !drag.announced());
            assert_eq!(drag.settle(result), None);
            assert_eq!((drag.welcome(), drag.announced()), (welcome, announced));
            assert_eq!(drag.request(), None);
            assert_eq!(drag.let_go(), dropped);
        }
        assert_eq!(Drag::new(50, 60, true).let_go(), Dropped::Nothing);
    }

    #[test]
    fn a_drag_without_files_is_not_welcome_and_asked_for_nothing() {
        let mut drag = Drag::new(50, 60, false);
        assert!(!drag.welcome() && !drag.wants_list());
        assert_eq!(drag.let_go(), Dropped::Nothing);
        assert!(drag.is(50, 60) && !drag.is(51, 60) && !drag.is(50, 61));
    }

    fn paths(list: &[u8]) -> (Vec<Vec<u8>>, usize) {
        use std::os::unix::ffi::OsStringExt;

        let (paths, others) = uri_list_paths(list, b"desk.example").expect("not too many");
        let paths = paths.into_iter();
        (paths.map(|path| path.into_os_string().into_vec()).collect(), others)
    }

    #[test]
    fn a_uri_list_gives_paths_byte_for_byte() {
        let list = b"# copied\r\nfile:///tmp/a%20b.png\r\nfile:///tmp/caf%E9\nfile:///tmp/r\xe9sum\xe9\rfile:///tmp/50%\r\n\r\nfile:///tmp/%zz?#\r\nFILE:/tmp/last";
        let expected: [&[u8]; 6] = [
            b"/tmp/a b.png",
            b"/tmp/caf\xe9",
            b"/tmp/r\xe9sum\xe9",
            b"/tmp/50%",
            b"/tmp/%zz?#",
            b"/tmp/last",
        ];
        assert_eq!(paths(list), (expected.map(<[u8]>::to_vec).to_vec(), 0));
    }

    #[test]
    fn a_file_is_of_this_computer_or_is_only_counted() {
        let here = b"file://localhost/a\nfile://DESK.example/b\nfile:///c";
        let expected = [b"/a".to_vec(), b"/b".to_vec(), b"/c".to_vec()];
        assert_eq!(paths(here), (expected.to_vec(), 0));

        let others = b"file://other/a\nhttps://example.org/\nnot a uri\nfile:\nfile://\nfile:a\nfile:///a%00b\nfil";
        assert_eq!(paths(others), (Vec::new(), 8));
        // Without a name of its own no empty one is taken for it.
        assert_eq!(uri_list_paths(b"file://x/a", b"").map(|(_, others)| others), Ok(1));
    }

    #[test]
    fn a_file_comes_once_and_no_more_than_the_limit_of_them() {
        let same = b"file:///b\nfile:/b\nfile:///%62\nfile:///a\nfile:///b";
        assert_eq!(paths(same), (vec![b"/b".to_vec(), b"/a".to_vec()], 0));
        assert_eq!(paths(&b"file:/\n".repeat(MAX_FILES + 1)).0, [b"/"]);

        let list = |files: usize| {
            let lines = (0..files).map(|file| format!("file:/{file}\n"));
            lines.collect::<String>().into_bytes()
        };
        assert_eq!(paths(&list(MAX_FILES)).0.len(), MAX_FILES);
        let more = uri_list_paths(&list(MAX_FILES + 1), b"");
        assert_eq!(more, Err(Failure::TooLarge));
    }

    /// Every byte there is, written as it is or as `%XX`.
    #[test]
    fn any_name_comes_back() {
        for byte in (1..=u8::MAX).filter(|byte| !matches!(byte, b'%' | b'\r' | b'\n')) {
            let name = [b"/x", &[byte][..], b"x"].concat();
            let plain = [b"file://", &name[..]].concat();
            let escaped = format!("file:///x%{byte:02x}x\nfile:///x%{byte:02X}x");
            assert_eq!(paths(&plain).0, [name.clone()]);
            assert_eq!(paths(escaped.as_bytes()).0, [name]);
        }
    }
}
