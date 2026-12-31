use crate::element::ElementRenderContext;
use crate::{gpui, SwitchComponentNode};

#[cfg(not(feature = "components"))]
use super::render_component_fallback;

#[cfg(feature = "components")]
pub(crate) fn render(
    node: SwitchComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    use gpui::{InteractiveElement, IntoElement, ParentElement};

    let window_id = context.window_id;
    let owner = crate::switch_to_owner(node);
    let rendered = hob_components::switch::render(
        owner,
        &mut hob_components::switch::SwitchRenderContext {
            window_id,
            host: context.runtime.component_host().clone(),
            window: context.window,
            cx: context.cx,
        },
    );
    // Registered under its id, so the inspector can focus it and report whether it is.
    if let Ok(mut handles) = context.runtime.focus_handles.lock() {
        handles.insert((window_id, rendered.id.clone()), rendered.focus_handle);
    }
    gpui::div()
        .key_context(crate::element::ACTIVATABLE_CONTEXT)
        .debug_selector(|| rendered.id)
        .child(rendered.element)
        .into_any_element()
}

#[cfg(not(feature = "components"))]
pub(crate) fn render(
    node: SwitchComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    render_component_fallback(node.style, Some(node.label), Vec::new(), context)
}
