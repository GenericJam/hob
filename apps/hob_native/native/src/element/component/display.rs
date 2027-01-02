use crate::element::ElementRenderContext;
use crate::{gpui, ProgressComponentNode};

#[cfg(not(feature = "components"))]
use super::render_component_fallback;

#[cfg(feature = "components")]
static NEXT_FILE_OPERATION_ID: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);

#[cfg(feature = "components")]
pub(crate) fn render_progress(
    node: ProgressComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    use gpui::{
        div, prelude::FluentBuilder, relative, Animation, AnimationExt, InteractiveElement,
        IntoElement, ParentElement, Role, StatefulInteractiveElement, Styled,
    };
    use gpui_component::ActiveTheme;
    use std::time::Duration;

    let progress_color = context.cx.theme().tokens.progress_bar;
    let value = node.value.clamp(0.0, node.max);
    let percent = ((value / node.max) * 100.0).clamp(0.0, 100.0);
    let label = node.label.unwrap_or_else(|| "Progress".to_string());
    let animation_id = format!("hob-progress-animation-{}", node.id);
    let inner = div()
        .absolute()
        .top_0()
        .left_0()
        .h_full()
        .bg(progress_color)
        .rounded(gpui::px(context.points(4.0)));
    let inner = if node.indeterminate {
        inner
            .with_animation(
                animation_id,
                Animation::new(Duration::from_secs(1)).repeat(),
                move |element, delta| {
                    let start = relative(((delta - 0.5) / 0.5).clamp(0.0, 1.0));
                    let end = relative((1.0 - delta).clamp(0.0, 1.0));
                    element
                        .when(delta > 0.5, |element| element.left(start))
                        .right(end)
                },
            )
            .into_any_element()
    } else {
        inner
            .w(relative((percent as f32 / 100.0).clamp(0.0, 1.0)))
            .into_any_element()
    };

    let mut element = crate::element::apply_generated_render_styles(gpui::div(), node.style)
        .id(node.id)
        .role(Role::ProgressIndicator)
        .aria_label(label.clone())
        .flex()
        .flex_col()
        .gap(gpui::px(context.points(6.0)));
    if !node.indeterminate {
        element = element
            .aria_numeric_value(value)
            .aria_min_numeric_value(0.0)
            .aria_max_numeric_value(node.max);
    }

    element
        .child(label)
        .child(
            div()
                .relative()
                .w_full()
                .h(gpui::px(context.points(8.0)))
                .rounded(gpui::px(context.points(4.0)))
                .bg(progress_color.opacity(0.2))
                .child(inner),
        )
        .into_any_element()
}

#[cfg(feature = "components")]
pub(crate) fn start_file_read(
    event: String,
    prompt: String,
    max_bytes: usize,
    runtime: crate::SharedRuntime,
    window_id: u64,
    window: &mut gpui::Window,
    cx: &mut gpui::App,
) {
    use gpui::AppContext;

    let operation_id = NEXT_FILE_OPERATION_ID.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let receiver = cx.prompt_for_paths(gpui::PathPromptOptions {
        files: true,
        directories: false,
        multiple: false,
        prompt: Some(prompt.into()),
    });

    window
        .spawn(cx, async move |cx| {
            let result = match receiver.await {
                Ok(Ok(Some(paths))) => match paths.into_iter().next() {
                    Some(path) => {
                        cx.background_spawn(async move { read_file(path, max_bytes) })
                            .await
                    }
                    None => FileDialogResult::Cancelled,
                },
                Ok(Ok(None)) => FileDialogResult::Cancelled,
                Ok(Err(error)) => FileDialogResult::Error(error.to_string()),
                Err(error) => FileDialogResult::Error(error.to_string()),
            };

            let _ = crate::push_event(
                &runtime,
                crate::NativeEvent::FileDialog {
                    window_id,
                    event,
                    operation_id,
                    result,
                },
            );
        })
        .detach();
}

/// The text on the clipboard, and the files that were copied to it. `ClipboardItem::text` would
/// give the files' names as a text if there is none.
#[cfg(feature = "components")]
pub(crate) fn clipboard_payload(item: Option<gpui::ClipboardItem>) -> crate::TransferPayload {
    let entries = || item.iter().flat_map(|item| item.entries());
    let texts = || {
        entries().filter_map(|entry| match entry {
            gpui::ClipboardEntry::String(string) => Some(string.text().as_str()),
            _other => None,
        })
    };
    let too_many = |entry: &gpui::ClipboardEntry| matches!(entry, gpui::ClipboardEntry::ExternalPaths(paths) if paths.is_too_large());
    // Before anything is copied.
    if entries().any(too_many)
        || texts().map(str::len).sum::<usize>() > hob_core::transfer::MAX_TRANSFER_BYTES
    {
        return crate::TransferPayload::of(Err(hob_core::transfer::TooLarge));
    }
    let files = entries().filter_map(|entry| match entry {
        gpui::ClipboardEntry::ExternalPaths(paths) => Some(paths.paths()),
        _other => None,
    });
    let files = files.flatten().map(std::path::PathBuf::as_path);
    crate::TransferPayload::of(
        hob_core::transfer::text(Some(texts().collect()))
            .and_then(|text| Ok((text, hob_core::transfer::paths(files)?))),
    )
}

#[cfg(any(feature = "components", test))]
#[derive(Clone, Debug)]
pub(crate) enum FileDialogResult {
    Selected { name: Vec<u8>, data: Vec<u8> },
    Cancelled,
    Error(String),
}

#[cfg(any(feature = "components", test))]
fn read_file(path: std::path::PathBuf, max_bytes: usize) -> FileDialogResult {
    use std::io::Read;

    let name = path
        .file_name()
        .map(|name| name.as_encoded_bytes().to_vec())
        .unwrap_or_else(|| b"selected-file".to_vec());
    let file = match std::fs::File::open(path) {
        Ok(file) => file,
        Err(error) => return FileDialogResult::Error(error.to_string()),
    };
    let mut data = Vec::new();

    match file.take(max_bytes as u64 + 1).read_to_end(&mut data) {
        Ok(_) if data.len() > max_bytes => {
            FileDialogResult::Error(format!("selected file exceeds the {max_bytes} byte limit"))
        }
        Ok(_) => FileDialogResult::Selected { name, data },
        Err(error) => FileDialogResult::Error(error.to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(feature = "components")]
    #[test]
    fn the_clipboard_gives_its_text_or_the_files_copied_to_it() {
        use gpui::{ClipboardEntry, ClipboardItem, ExternalPaths};

        let text = clipboard_payload(Some(ClipboardItem::new_string("hello".into())));
        assert_eq!(text.text.as_deref(), Some("hello"));
        assert!(text.external_paths.is_empty());

        let paths = ExternalPaths(smallvec::smallvec!["/tmp/a".into(), "/tmp/b".into()]);
        let files = clipboard_payload(Some(ClipboardItem {
            entries: vec![ClipboardEntry::ExternalPaths(paths)],
        }));
        assert_eq!(files.text, None);
        let files = files.external_paths.iter().map(|path| &path.0[..]);
        assert_eq!(files.collect::<Vec<_>>(), [&b"/tmp/a"[..], b"/tmp/b"]);

        let long = "x".repeat(hob_core::transfer::MAX_TRANSFER_BYTES + 1);
        let refused = clipboard_payload(Some(ClipboardItem::new_string(long)));
        assert_eq!(refused.text, None);
        assert_eq!(
            refused.refused,
            Some(crate::event::TransferRefusal::TooLarge)
        );
        let refused = clipboard_payload(Some(ClipboardItem {
            entries: vec![ClipboardEntry::ExternalPaths(ExternalPaths::too_large())],
        }));
        assert!(refused.external_paths.is_empty());
        assert_eq!(
            refused.refused,
            Some(crate::event::TransferRefusal::TooLarge)
        );
        assert_eq!(clipboard_payload(None).refused, None);
    }

    #[test]
    fn bounds_selected_file_reads() {
        let path = std::env::temp_dir().join(format!("hob-file-picker-{}", std::process::id()));
        std::fs::write(&path, [1, 2, 3]).expect("fixture should be writable");

        match read_file(path.clone(), 2) {
            FileDialogResult::Error(reason) => assert!(reason.contains("2 byte limit")),
            other => panic!("expected bounded read error, got {other:?}"),
        }
        match read_file(path.clone(), 3) {
            FileDialogResult::Selected { name, data } => {
                assert!(name.starts_with(b"hob-file-picker-"));
                assert_eq!(data, vec![1, 2, 3]);
            }
            other => panic!("expected selected file, got {other:?}"),
        }
        assert!(matches!(
            FileDialogResult::Cancelled,
            FileDialogResult::Cancelled
        ));

        std::fs::remove_file(path).expect("fixture should be removable");
    }
}

#[cfg(not(feature = "components"))]
pub(crate) fn render_progress(
    node: ProgressComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    render_component_fallback(node.style, node.label, Vec::new(), context)
}
