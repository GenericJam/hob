use crate::host::ComponentHost;
use crate::host_contract::{ComponentEvent, ComponentValue, ComponentValueEvent};

use crate::SwitchNode;

pub struct SwitchRenderContext<'a> {
    pub window_id: u64,
    pub host: ComponentHost,
    pub window: &'a mut gpui::Window,
    pub cx: &'a mut gpui::App,
}

pub struct RenderedSwitch {
    pub element: gpui::AnyElement,
    pub focus_handle: gpui::FocusHandle,
    pub id: String,
}

pub fn render(node: SwitchNode, context: &mut SwitchRenderContext<'_>) -> RenderedSwitch {
    use gpui::{IntoElement, ParentElement, Styled};
    use gpui_component::{h_flex, spinner::Spinner, switch::Switch, Disableable, Sizable};

    let style = node.style.clone();
    let checked = node.checked;
    let unavailable = node.disabled || node.loading;
    let focus_handle = context
        .window
        .use_keyed_state(format!("{}-focus", node.id), context.cx, |_, cx| {
            cx.focus_handle()
        })
        .read(context.cx)
        .clone();
    let host = context.host.clone();
    let change_event = node.change.clone();
    let window_id = context.window_id;
    let element = crate::style::refine(
        Switch::new(node.id.clone())
            .checked(checked)
            .disabled(unavailable)
            .track_focus(&focus_handle)
            // The id is the control's accessibility id too: automation finds it by the id
            // the app gave it.
            .accessibility_id(node.id.clone())
            .on_click(move |checked, _window, _cx| {
                emit_change(&host, window_id, change_event.as_ref(), *checked);
            }),
        style,
    );
    let mut element = element;
    element = element.label(node.label);
    if let Some(name) = node.accessibility_label {
        element = element.accessibility_label(name);
    }
    element = match node.size.as_deref() {
        Some("xs") => element.xsmall(),
        Some("sm") => element.small(),
        Some("lg") => element.large(),
        _ => element,
    };
    let mut content = h_flex().items_center().gap_2().child(element);
    if node.loading {
        let spinner = match node.size.as_deref() {
            Some("xs") => Spinner::new().xsmall(),
            Some("lg") => Spinner::new().large(),
            _ => Spinner::new().small(),
        };
        content = content.child(spinner);
    }

    RenderedSwitch {
        element: content.into_any_element(),
        focus_handle,
        id: node.id,
    }
}

fn emit_change(host: &ComponentHost, window_id: u64, event: Option<&String>, value: bool) {
    let Some(event) = event else {
        return;
    };
    let _ = host.emit(ComponentEvent::Change(ComponentValueEvent {
        envelope: crate::host_contract::ComponentEventEnvelope {
            window_id,
            event: event.clone(),
        },
        value: ComponentValue::Boolean(value),
    }));
}
