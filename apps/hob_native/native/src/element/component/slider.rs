use crate::element::ElementRenderContext;
use crate::{gpui, SliderComponentNode};

#[cfg(not(feature = "components"))]
use super::render_component_fallback;

#[cfg(feature = "components")]
pub(crate) fn render(
    node: SliderComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    use gpui::{InteractiveElement, IntoElement, ParentElement, Styled};

    let owner = crate::slider_to_owner(node);
    let config = hob_components::slider::config(&owner);
    if !config.accepts(owner.value as f32) {
        return hob_core::style::apply(gpui::div(), owner.style).into_any_element();
    }
    let rebuild = context
        .components
        .slider_mut(&owner.id)
        .map(|slider| slider.config != config)
        .unwrap_or(true);
    if rebuild {
        let slider = hob_components::slider::create(
            &owner,
            context.runtime.component_host().clone(),
            context.window_id,
            context.window,
            context.cx,
        );
        context.components.insert_slider(&owner.id, slider);
    }
    let id = owner.id.clone();
    let ui_scale = context.runtime.ui_scale();
    let height = hob_components::slider::height(&owner, ui_scale);
    let slider = context
        .components
        .slider_mut(&owner.id)
        .expect("component slider should exist");
    let element = hob_components::slider::render(
        &owner,
        slider,
        context.acknowledged_events,
        ui_scale,
        context.window,
        context.cx,
    );
    // No node of its own for screen readers: the slider has the name.
    gpui::div()
        .id(format!("slider-{id}"))
        .debug_selector(|| id)
        .w_full()
        .h(gpui::px(height))
        .child(element)
        .into_any_element()
}

#[cfg(not(feature = "components"))]
pub(crate) fn render(
    node: SliderComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    render_component_fallback(
        node.style,
        Some(node.value.to_string()),
        Vec::new(),
        context,
    )
}
