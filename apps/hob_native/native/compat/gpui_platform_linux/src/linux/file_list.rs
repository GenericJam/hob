//! HOB PATCH: the lists of files (`text/uri-list`) that other programs give, dragged or copied, over X11
//! and Wayland. The other program is a stranger, so a list has limits.

use gpui::{ClipboardEntry, ClipboardItem, ExternalPaths};
use gpui_util::collections::FxHashSet;
use smallvec::SmallVec;
use std::{borrow::Cow, ffi::OsStr, os::unix::ffi::OsStrExt, path::PathBuf, time::Duration};

/// The longest list of files that is taken, as the other program writes it.
pub(crate) const MAX_LIST_BYTES: usize = 16 * 1024 * 1024;

/// The most files that are taken. A short name takes many times its bytes in memory.
pub(crate) const MAX_FILES: usize = 100_000;

/// From asking for the list until all of it has to be there.
pub(crate) const TIME_LIMIT: Duration = Duration::from_secs(10);

/// It is longer than `MAX_LIST_BYTES`, or has more than `MAX_FILES`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct TooLarge;

/// The files of a list that was read, for an application. `None` if none of it is a file of this
/// computer, such as the address of a web page.
pub(crate) fn files(list: Result<Vec<u8>, TooLarge>) -> Option<ExternalPaths> {
    match list.and_then(|list| uri_list_paths(&list, &computer_name())) {
        Ok((paths, _others)) if paths.is_empty() => None,
        Ok((paths, others)) => {
            if others > 0 {
                log::warn!("{others} of what was copied or dragged are no files of this computer");
            }
            Some(ExternalPaths(paths))
        }
        Err(TooLarge) => Some(ExternalPaths::too_large()),
    }
}

/// What is on the clipboard: `files` were copied, or something else. The text stays beside the files,
/// as on macOS, for a field that takes only text.
pub(crate) fn clipboard_item(
    files: Option<ExternalPaths>,
    other: Option<ClipboardItem>,
) -> Option<ClipboardItem> {
    let Some(files) = files else {
        return other;
    };
    let texts = other
        .into_iter()
        .flat_map(|item| item.entries)
        .filter(|entry| matches!(entry, ClipboardEntry::String(_)));
    Some(ClipboardItem {
        entries: std::iter::once(ClipboardEntry::ExternalPaths(files))
            .chain(texts)
            .collect(),
    })
}

/// The paths in a `text/uri-list`, each once, and how many of its lines are no file of this computer.
///
/// Byte for byte: a name needn't be UTF-8, whether the source writes such a byte as `%E9` or as it
/// is. `computer` is this one's name, which some programs put into a `file://` address.
pub(crate) fn uri_list_paths(
    list: &[u8],
    computer: &[u8],
) -> Result<(SmallVec<[PathBuf; 2]>, usize), TooLarge> {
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
            return Err(TooLarge);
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
pub(crate) fn computer_name() -> Vec<u8> {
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

    #[test]
    fn files_come_with_the_text_and_nothing_else() {
        let list = |text: &[u8]| files(Ok(text.to_vec()));
        let text = || ClipboardItem::new_string("/a".into());
        assert_eq!(list(b"https://example.org/"), None);
        assert_eq!(list(b""), None);
        assert_eq!(files(Err(TooLarge)), Some(ExternalPaths::too_large()));

        let both = clipboard_item(list(b"file:///a"), Some(text())).unwrap();
        let paths = ExternalPaths(SmallVec::from_iter([PathBuf::from("/a")]));
        let first = ClipboardEntry::ExternalPaths(paths);
        assert_eq!(both.entries[0], first);
        assert_eq!(both.entries[1..], text().entries);

        let image = gpui::Image {
            format: gpui::ImageFormat::Png,
            bytes: Vec::new(),
            id: 0,
        };
        let picture = Some(ClipboardItem::new_image(&image));
        assert_eq!(clipboard_item(list(b"file:///a"), picture).unwrap().entries, [first]);
        assert_eq!(clipboard_item(None, Some(text())), Some(text()));
        assert_eq!(clipboard_item(None, None), None);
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
        assert_eq!(more, Err(TooLarge));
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
