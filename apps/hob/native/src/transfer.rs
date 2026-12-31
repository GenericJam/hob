use std::collections::HashSet;
use std::path::Path;

/// The most a paste's text, or the paths of one drag, may take. An event is held and copied a
/// few times on its way to the app; nothing else asks for a limit.
pub const MAX_TRANSFER_BYTES: usize = 16 * 1_024 * 1_024;

/// More than `MAX_TRANSFER_BYTES`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TooLarge;

/// The text, if there is any.
pub fn text(text: Option<String>) -> Result<Option<String>, TooLarge> {
    match text {
        Some(text) if text.len() > MAX_TRANSFER_BYTES => Err(TooLarge),
        text => Ok(text.filter(|text| !text.is_empty())),
    }
}

/// Each path once, in the order given, byte for byte as the system has it: a file's name needn't
/// be UTF-8.
pub fn paths<'a>(paths: impl IntoIterator<Item = &'a Path>) -> Result<Vec<Vec<u8>>, TooLarge> {
    let mut result = Vec::new();
    let mut seen = HashSet::new();
    let mut total = 0usize;

    for path in paths {
        let path = path.as_os_str().as_encoded_bytes();
        if path.is_empty() || !seen.insert(path) {
            continue;
        }
        total += path.len();
        if total > MAX_TRANSFER_BYTES {
            return Err(TooLarge);
        }
        result.push(path.to_vec());
    }

    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_text_is_given_none_or_too_large() {
        assert_eq!(text(Some("hello".into())), Ok(Some("hello".into())));
        assert_eq!(text(Some(String::new())), Ok(None));
        assert_eq!(text(None), Ok(None));
        let most = "x".repeat(MAX_TRANSFER_BYTES);
        assert_eq!(text(Some(most.clone())), Ok(Some(most.clone())));
        assert_eq!(text(Some(most + "x")), Err(TooLarge));
    }

    #[test]
    fn each_path_comes_once_and_in_order() {
        let given = ["/tmp/b", "/tmp/a", "/tmp/b", ""].map(Path::new);
        assert_eq!(
            paths(given),
            Ok(vec![b"/tmp/b".to_vec(), b"/tmp/a".to_vec()])
        );
    }

    #[cfg(unix)]
    #[test]
    fn a_path_needs_no_utf_8() {
        use std::os::unix::ffi::OsStrExt;

        let name = b"/tmp/caf\xe9.png";
        let path = Path::new(std::ffi::OsStr::from_bytes(name));
        assert_eq!(paths([path]), Ok(vec![name.to_vec()]));
    }

    #[test]
    fn only_the_size_of_all_together_is_limited() {
        let many = (0..5_000)
            .map(|index| std::path::PathBuf::from(format!("/photos/{index}.jpg")))
            .collect::<Vec<_>>();
        assert_eq!(
            paths(many.iter().map(|path| path.as_path())).map(|paths| paths.len()),
            Ok(5_000)
        );

        let half = "a".repeat(MAX_TRANSFER_BYTES / 2);
        let (first, second) = (format!("{half}1"), format!("{half}2"));
        assert_eq!(
            paths([Path::new(&first), Path::new(&first)]).map(|paths| paths.len()),
            Ok(1)
        );
        assert_eq!(
            paths([Path::new(&first), Path::new(&second)]),
            Err(TooLarge)
        );
    }
}
