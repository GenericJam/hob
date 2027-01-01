#[cfg(not(feature = "components"))]
use super::render_component_fallback;
#[cfg(feature = "components")]
use super::{
    apply_component_styles, component_input_height, constrain_full_size_component,
    forward_component_width,
};
#[cfg(feature = "components")]
use crate::element::component_registry::{
    filter_options, ComponentCombobox, ComponentInput, ComponentSelect, InputLines,
    NativeComboboxDelegate, NativeSelectOption, OptionRecorder, SharedEvent, SharedQuery,
    TextInput,
};
#[cfg(feature = "components")]
use crate::element::controlled::{ControlledBinding, SharedBinding};
#[cfg(not(feature = "components"))]
use crate::InputNode;
use crate::{
    gpui, ComboboxComponentNode, ElementRenderContext, InputComponentNode, SelectComponentNode,
};
#[cfg(feature = "components")]
use crate::{RadioOptionNode, SelectOptionNode};
#[cfg(feature = "components")]
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex,
};

/// Runs `$body` with `$state` bound to the editor of either kind of input.
#[cfg(feature = "components")]
macro_rules! with_input {
    ($input:expr, |$state:ident| $body:expr) => {
        match $input {
            TextInput::Line($state) => $body,
            TextInput::Lines($state) => $body,
        }
    };
}

#[cfg(feature = "components")]
impl TextInput {
    /// The editor for `node`: of one line without `lines`.
    fn new(
        node: &InputComponentNode,
        lines: Option<InputLines>,
        window: &mut gpui::Window,
        cx: &mut gpui::App,
    ) -> Self {
        use gpui::AppContext;
        use gpui_component::input::{InputState, TextareaState};

        let placeholder = node.placeholder.clone().unwrap_or_default();
        match lines {
            None => Self::Line(cx.new(|cx| {
                InputState::new(window, cx)
                    .default_value(node.value.clone())
                    .placeholder(placeholder)
                    .masked(node.masked)
            })),
            Some(lines) => Self::Lines(cx.new(|cx| {
                TextareaState::new(window, cx)
                    .auto_grow(lines.min, lines.max)
                    .submit_on_enter(lines.submit_on_enter)
                    .default_value(node.value.clone())
                    .placeholder(placeholder)
            })),
        }
    }

    pub(crate) fn focus_handle(&self, cx: &gpui::App) -> gpui::FocusHandle {
        use gpui::Focusable;

        with_input!(self, |state| state.focus_handle(cx))
    }

    fn value(&self, cx: &gpui::App) -> gpui::SharedString {
        with_input!(self, |state| state.read(cx).value())
    }

    fn is_composing(&self, cx: &gpui::App) -> bool {
        with_input!(self, |state| state.read(cx).is_composing())
    }

    /// Shows the value the view gave. Focused, only what differs is replaced: the caret and
    /// the undo history stay. Otherwise the value is set anew, scrolled to its start.
    fn show(&self, value: &str, window: &mut gpui::Window, cx: &mut gpui::App) {
        let focused = self.focus_handle(cx).is_focused(window);
        with_input!(self, |state| state.update(cx, |state, cx| {
            if focused {
                replace_input_value(state, value, window, cx)
            } else {
                state.set_value(value.to_string(), window, cx)
            }
        }))
    }

    fn set_placeholder(&self, placeholder: String, window: &mut gpui::Window, cx: &mut gpui::App) {
        with_input!(self, |state| state.update(cx, |state, cx| {
            state.set_placeholder(placeholder, window, cx)
        }))
    }
}

/// How an input's edits and Enter reach the view.
#[cfg(feature = "components")]
struct InputEvents {
    runtime: crate::SharedRuntime,
    window_id: u64,
    field_id: String,
    lines: Option<InputLines>,
    binding: SharedBinding<String>,
    submit: SharedEvent,
    masked: Arc<AtomicBool>,
}

#[cfg(feature = "components")]
impl InputEvents {
    fn subscribe(
        self,
        input: &TextInput,
        window: &mut gpui::Window,
        cx: &mut gpui::Context<crate::window::ElixirRoot>,
    ) -> gpui::Subscription {
        with_input!(input, |state| cx.subscribe_in(
            state,
            window,
            move |_root, state, event, window, cx| self.report(state, event, window, cx)
        ))
    }

    fn report<M: gpui_component::input::InputModeKind>(
        &self,
        state: &gpui::Entity<gpui_base::input::InputBaseState<M>>,
        event: &gpui_component::input::InputEvent,
        window: &mut gpui::Window,
        cx: &mut gpui::App,
    ) {
        use crate::{push_event, push_event_sequenced, EventValue, InputKind, NativeEvent};
        use gpui_component::input::InputEvent;

        let value = state.read(cx).value().to_string();
        let masked = self.masked.load(Ordering::Acquire);

        match event {
            InputEvent::Change => {
                if !masked {
                    publish_input_value(&self.runtime, self.window_id, &self.field_id, &value);
                }
                // The view's own value, set by a render, is no edit to report.
                let event = self
                    .binding
                    .lock()
                    .ok()
                    .filter(|binding| !binding.is_confirmed(&value))
                    .and_then(|binding| binding.event.clone());
                let Some(event) = event else {
                    return;
                };
                // Pasted or dropped line breaks in a field that takes none, or a zero byte:
                // the edit with what it takes instead follows as its own change.
                if let Some(corrected) = InputLines::corrected(self.lines, &value) {
                    state.update(cx, |state, cx| {
                        replace_input_value(state, &corrected, window, cx)
                    });
                    return;
                }
                let sequence = push_event_sequenced(
                    &self.runtime,
                    NativeEvent::Input {
                        kind: InputKind::Change,
                        window_id: self.window_id,
                        event,
                        value: Some(EventValue::String(value.clone())),
                        masked,
                    },
                );
                if let (Ok(sequence), Ok(mut binding)) = (sequence, self.binding.lock()) {
                    binding.push_pending(value, sequence);
                }
            }
            // A multi-line input's Enter that inserted a newline submits nothing.
            InputEvent::PressEnter { shift, .. } if InputLines::submits(self.lines, *shift) => {
                let event = self.submit.lock().ok().and_then(|event| event.clone());
                if let Some(event) = event {
                    let _ = push_event(
                        &self.runtime,
                        NativeEvent::Input {
                            kind: InputKind::Submit,
                            window_id: self.window_id,
                            event,
                            value: Some(EventValue::String(value)),
                            masked,
                        },
                    );
                }
            }
            InputEvent::PressEnter { .. } | InputEvent::Focus | InputEvent::Blur => {}
        }
    }
}

#[cfg(feature = "components")]
#[derive(Debug, PartialEq)]
struct ChoiceAccessibility {
    label: String,
    value: Option<String>,
    placeholder: Option<String>,
}

#[cfg(feature = "components")]
fn choice_accessibility(
    label: String,
    value: Option<&str>,
    placeholder: Option<String>,
    options: &[NativeSelectOption],
) -> ChoiceAccessibility {
    ChoiceAccessibility {
        label,
        value: selected_choice_label(value, options),
        placeholder,
    }
}

#[cfg(feature = "components")]
fn selected_choice_label(value: Option<&str>, options: &[NativeSelectOption]) -> Option<String> {
    value.and_then(|value| {
        options
            .iter()
            .find(|option| option.value == value)
            .map(|option| option.label.to_string())
    })
}

#[cfg(feature = "components")]
pub(crate) fn render_input_component(
    element_id: usize,
    mut node: InputComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    use gpui::{prelude::FluentBuilder, InteractiveElement, IntoElement, ParentElement, Styled};
    use gpui_component::{
        input::{Enter, Input, InputEvent, Textarea},
        spinner::Spinner,
        ActiveTheme, Sizable,
    };

    let component_height = component_input_height(node.size.as_deref(), node.style.height, context);
    let lines = node.multiline.then(|| InputLines {
        min: node.min_lines as usize,
        max: node.max_lines.max(node.min_lines) as usize,
        // A field that takes no line break submits on Enter whatever its policy.
        submit_on_enter: !node.newlines || node.submit_policy.as_deref() != Some("newline"),
        newlines: node.newlines,
    });
    // gpui-base takes these out of a single line's text. Compared with what the field shows,
    // the view's own value would never be there: setting it again would be an edit.
    if lines.is_none() {
        node.value.retain(|c| !matches!(c, '\n' | '\r' | '\t'));
    }
    // An input's line mode is fixed when its state is made: a change makes it anew (and
    // its focus observers with it), keeping its focus without telling the view.
    let previous = context
        .components
        .input_mut(&node.id)
        .filter(|input| input.lines != lines)
        .map(|input| {
            let focused = input
                .state
                .focus_handle(context.cx)
                .is_focused(context.window);
            (input.focus_request, focused)
        });
    let remade = previous.is_some();
    if remade {
        if let Ok(mut observers) = context.runtime.focus_observers.lock() {
            observers.remove(&(context.window_id, node.id.clone()));
        }
    }
    let created = context.components.input_mut(&node.id).is_none();
    if remade || created {
        let state = TextInput::new(&node, lines, context.window, context.cx);
        let binding: SharedBinding<String> = Arc::new(Mutex::new(ControlledBinding::new(
            node.change.clone(),
            node.value.clone(),
        )));
        let submit_event: SharedEvent = Arc::new(Mutex::new(node.submit.clone()));
        let masked = Arc::new(AtomicBool::new(node.masked));
        let runtime = context.runtime.clone();
        let window_id = context.window_id;
        let subscription = InputEvents {
            runtime: runtime.clone(),
            window_id,
            field_id: node.id.clone(),
            lines,
            binding: binding.clone(),
            submit: submit_event.clone(),
            masked: masked.clone(),
        }
        .subscribe(&state, context.window, context.cx);

        let input_id = node.id.clone();
        let focus_event = node.focus.clone();
        let blur_event = node.blur.clone();
        let runtime_for_focus = runtime.clone();
        let focus_handle = state.focus_handle(context.cx);
        if let Ok(mut bindings) = runtime_for_focus.focus_bindings.lock() {
            bindings.insert((window_id, input_id.clone()), (focus_event, blur_event));
        }
        let install_focus = runtime_for_focus
            .focus_observers
            .lock()
            .map(|mut observers| observers.insert((window_id, input_id.clone())))
            .unwrap_or(false);
        if previous.is_some_and(|(_request, focused)| focused) {
            if let Ok(mut refocusing) = runtime_for_focus.refocusing.lock() {
                refocusing.insert((window_id, input_id.clone()));
            }
            // In this frame, before its predecessor's focus is found lost.
            context.window.focus(&focus_handle, context.cx);
        }
        if install_focus {
            crate::element::install_focus_observers(
                focus_handle,
                input_id,
                runtime_for_focus,
                window_id,
                context.window,
                context.cx,
            );
        }
        context.components.insert_input(
            &node.id,
            ComponentInput {
                lines,
                state,
                binding,
                submit_event,
                focus_request: previous.map_or(0, |(request, _focused)| request),
                placeholder: node.placeholder.clone().unwrap_or_default(),
                masked,
                loading: false,
                composing: false,
                _subscription: subscription,
            },
        );
    }

    let input = context
        .components
        .input_mut(&node.id)
        .expect("component input should exist");
    // `told`: the rendered value is the one the view was last told of. While text is
    // being composed it is older than the field's (marked text isn't reported, as a
    // browser fires no change for it), and the composition stays.
    let (apply_value, told) = input
        .binding
        .lock()
        .map(|mut binding| {
            binding.event = node.change.clone();
            let told = binding.reported() == &node.value;
            (
                binding.reconcile(&node.value, context.acknowledged_events),
                told,
            )
        })
        .unwrap_or((true, false));
    if let Ok(mut submit_event) = input.submit_event.lock() {
        *submit_event = node.submit.clone();
    }
    if let Ok(mut bindings) = context.runtime.focus_bindings.lock() {
        bindings.insert(
            (context.window_id, node.id.clone()),
            (node.focus.clone(), node.blur.clone()),
        );
    }
    let request_focus = input.focus_request != node.focus_request;
    input.focus_request = node.focus_request;
    // What the field shows, for the inspector and the recorder (`text_fields`).
    // Masked inputs are never published to `input_values`.
    let value_key = input_value_key(context.window_id, &context.id_namespace, &node.id);
    if !node.masked {
        context.active_input_ids.insert(value_key.clone());
    } else if let Ok(mut values) = context.runtime.input_values.lock() {
        values.remove(&value_key);
    }
    if let Ok(mut fields) = context.runtime.text_fields.lock() {
        fields.insert(
            (context.window_id, node.id.clone()),
            (value_key, node.masked),
        );
    }
    let current_value = input.state.value(context.cx);
    let composing = input.state.is_composing(context.cx);
    // Marked text changes no value the view hears of: what the field shows while (and
    // right after) composing is noted here.
    if !node.masked && (remade || created || composing || input.composing) {
        publish_input_value(
            &context.runtime,
            context.window_id,
            &node.id,
            &current_value,
        );
    }
    input.composing = composing;
    if apply_value && !(composing && told) && current_value.as_ref() != node.value {
        input.state.show(&node.value, context.window, context.cx);
        // `set_value` reports no change: note what the field shows now.
        if !node.masked {
            let shown = input.state.value(context.cx);
            publish_input_value(&context.runtime, context.window_id, &node.id, &shown);
        }
    }

    let placeholder = node.placeholder.unwrap_or_default();
    if input.placeholder != placeholder {
        input.placeholder = placeholder.clone();
        input
            .state
            .set_placeholder(placeholder, context.window, context.cx);
    }
    if input.masked.load(Ordering::Acquire) != node.masked {
        input.masked.store(node.masked, Ordering::Release);
        if let TextInput::Line(state) = &input.state {
            state.update(context.cx, |state, cx| {
                state.set_masked(node.masked, context.window, cx)
            });
        }
        if !node.masked {
            let shown = input.state.value(context.cx);
            publish_input_value(&context.runtime, context.window_id, &node.id, &shown);
        }
    }
    if input.loading != node.loading {
        input.loading = node.loading;
        if let TextInput::Line(state) = &input.state {
            state.update(context.cx, |state, cx| {
                state.set_loading(node.loading, context.window, cx)
            });
        }
    }

    let focus_handle = input.state.focus_handle(context.cx);
    // Registered under its id, so the inspector can focus it and report whether it is.
    if let Ok(mut handles) = context.runtime.focus_handles.lock() {
        handles.insert((context.window_id, node.id.clone()), focus_handle.clone());
    }
    if request_focus && node.focus_request > 0 {
        crate::element::focus_after_frame(focus_handle.clone(), context.window, context.cx);
    }

    let selector = node.id.clone();
    let mut field = gpui::div()
        .debug_selector(move || selector)
        .on_key_down(|event, _window, cx| {
            if event.keystroke.key == "enter" {
                cx.stop_propagation();
            }
        })
        .flex()
        .w_full();
    // A field that takes no line breaks submits on Shift+Enter too, before the input
    // would insert one.
    if InputLines::shift_enter_submits(lines) {
        let state = input.state.clone();
        field = field.capture_action(move |action: &Enter, _window, cx| {
            if action.shift {
                cx.stop_propagation();
                let event = InputEvent::PressEnter {
                    secondary: action.secondary,
                    shift: true,
                };
                with_input!(&state, |state| state
                    .update(cx, |_state, cx| cx.emit(event)));
            }
        });
    }
    // A multi-line input is as tall as its lines; a single-line one as its size.
    if lines.is_none() {
        field = field.h(gpui::px(component_height));
    }
    let mut style = node.style;
    let field = forward_component_width(field, &mut style);

    // The editor is the text box assistive technology reads, and gives its own role, value,
    // text and actions.
    let (id, label, disabled) = (node.id, node.label, node.disabled);
    macro_rules! control {
        ($element:expr) => {{
            let element = $element
                .accessibility_id(id)
                .aria_label(label)
                .disabled(disabled);
            match node.size.as_deref() {
                Some("xs") => element.xsmall(),
                Some("sm") => element.small(),
                Some("lg") => element.large(),
                _ => element,
            }
        }};
    }
    match &input.state {
        TextInput::Line(state) => {
            let mut element = control!(Input::new(state)).cleanable(node.cleanable);
            if let Some(observer) = button_observer(element_id, context) {
                element = element.observe_buttons(observer);
            }
            if node.masked {
                // Shown by its eye button, it is still a password to assistive technology.
                element = element
                    .mask_toggle()
                    .role(gpui::Role::PasswordInput)
                    .value_exposed(false);
            }
            field.child(apply_component_styles(element, style))
        }
        // gpui-component draws a busy single-line input's spinner itself.
        TextInput::Lines(state) => field
            .relative()
            .child(apply_component_styles(
                control!(Textarea::new(state)).when(node.loading, |area| area.pr_6()),
                style,
            ))
            .children(node.loading.then(|| {
                gpui::div()
                    .absolute()
                    .top_0()
                    .bottom_0()
                    .right_2()
                    .flex()
                    .items_center()
                    .child(Spinner::new().color(context.cx.theme().muted_foreground))
            })),
    }
    .into_any_element()
}

/// Records the buttons that the field at `element_id` draws itself, as parts of it: agents find
/// what screen readers are given.
#[cfg(feature = "components")]
fn button_observer(
    element_id: usize,
    context: &ElementRenderContext<'_, '_>,
) -> Option<impl Fn(gpui::SharedString) -> gpui::AnyElement + 'static> {
    use crate::inspect::InspectMeta;

    let (runtime, window_id) = (context.runtime.clone(), context.window_id);
    runtime.inspector.enabled().then(|| {
        move |label: gpui::SharedString| {
            let meta = InspectMeta {
                owner: Some(element_id as u32),
                features: vec!["click".to_string()],
                role: Some("button".to_string()),
                ..InspectMeta::leaf(0, "field_button", Some(label.to_string()), None)
            };
            crate::inspect::element_observer(meta, runtime.clone(), window_id)
        }
    })
}

/// The `input_values` key of a `UI.input`'s text, rendered in `namespace`.
#[cfg(feature = "components")]
pub(crate) fn input_value_key(window_id: u64, namespace: &str, id: &str) -> String {
    format!("hob-input-{window_id}-{namespace}-ui-{id}")
}

/// Notes `value` as what the `UI.input` `id` shows now, unless it is masked.
#[cfg(feature = "components")]
fn publish_input_value(runtime: &crate::SharedRuntime, window_id: u64, id: &str, value: &str) {
    let field = runtime
        .text_fields
        .lock()
        .ok()
        .and_then(|fields| fields.get(&(window_id, id.to_string())).cloned());
    if let (Some((key, masked)), Ok(mut values)) = (field, runtime.input_values.lock()) {
        if masked {
            values.remove(&key);
        } else {
            values.insert(key, value.to_string());
        }
    }
}

/// Turns the input's text into `value` by replacing only what differs, so the caret
/// (moved with the text around it) and the undo history stay.
#[cfg(feature = "components")]
fn replace_input_value<M: gpui_component::input::InputModeKind>(
    state: &mut gpui_base::input::InputBaseState<M>,
    value: &str,
    window: &mut gpui::Window,
    cx: &mut gpui::Context<gpui_base::input::InputBaseState<M>>,
) {
    use gpui::EntityInputHandler;

    // Text being composed is kept as typed: the replacement covers it like any other.
    state.unmark_text(window, cx);
    let current = state.value();
    let (replaced, replacement, selection) =
        hob_components::controlled::text_edit(&current, value, state.selected_range());
    state.set_selected_range(replaced, cx);
    state.replace(replacement.to_string(), window, cx);
    state.set_selected_range(selection, cx);
}

#[cfg(feature = "components")]
pub(crate) fn render_select_component(
    element_id: usize,
    node: SelectComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    use crate::{push_event_sequenced, EventValue, InputKind, NativeEvent};
    use gpui::{AppContext, Focusable, InteractiveElement, IntoElement, ParentElement, Styled};
    use gpui_component::{
        select::{Select, SelectEvent, SelectState},
        IndexPath, Sizable,
    };

    let component_height = component_input_height(node.size.as_deref(), node.style.height, context);
    let recorder = context
        .components
        .select_mut(&node.id)
        .map(|select| select.recorder.clone())
        .unwrap_or_else(|| {
            Arc::new(OptionRecorder::new(
                context.runtime.clone(),
                context.window_id,
            ))
        });
    recorder.place(element_id);
    let options = native_choice_options(&node.options, &recorder);

    if context.components.select_mut(&node.id).is_none() {
        let selected_index = node.value.as_ref().and_then(|value| {
            options
                .iter()
                .position(|option| option.value.as_ref() == value)
                .map(IndexPath::new)
        });
        let state = context
            .cx
            .new(|cx| SelectState::new(options.clone(), selected_index, context.window, cx));
        let binding: SharedBinding<Option<String>> = Arc::new(Mutex::new(ControlledBinding::new(
            node.change.clone(),
            node.value.clone(),
        )));
        let runtime = context.runtime.clone();
        let window_id = context.window_id;
        let event_binding = binding.clone();
        let subscription = context.cx.subscribe_in(
            &state,
            context.window,
            move |_root, _state, event: &SelectEvent<Vec<NativeSelectOption>>, _window, _cx| {
                let SelectEvent::Confirm(value) = event;
                let value = value.as_ref().map(ToString::to_string);
                let event = event_binding
                    .lock()
                    .ok()
                    .and_then(|binding| binding.event.clone());

                if let Some(event) = event {
                    let event_value = value
                        .clone()
                        .map(EventValue::String)
                        .unwrap_or(EventValue::Nil);
                    let sequence = push_event_sequenced(
                        &runtime,
                        NativeEvent::Input {
                            kind: InputKind::Change,
                            window_id,
                            event,
                            value: Some(event_value),
                            masked: false,
                        },
                    );
                    if let (Ok(sequence), Ok(mut binding)) = (sequence, event_binding.lock()) {
                        binding.push_pending(value, sequence);
                    }
                }
            },
        );

        context.components.insert_select(
            &node.id,
            ComponentSelect {
                state,
                binding,
                options: options.clone(),
                recorder,
                _subscription: subscription,
            },
        );
    }

    let select = context
        .components
        .select_mut(&node.id)
        .expect("component select should exist");
    let options_changed = select.options != options;
    if options_changed {
        select.options = options.clone();
        select.state.update(context.cx, |state, cx| {
            state.set_items(options, context.window, cx)
        });
    }

    let apply_value = select
        .binding
        .lock()
        .map(|mut binding| {
            binding.event = node.change.clone();
            binding.reconcile(&node.value, context.acknowledged_events)
        })
        .unwrap_or(true)
        || options_changed;
    let current_value = select
        .state
        .read(context.cx)
        .selected_value()
        .map(ToString::to_string);
    if apply_value && current_value != node.value {
        let value = node.value.clone();
        select.state.update(context.cx, |state, cx| match value {
            Some(value) => state.set_selected_value(&value.into(), context.window, cx),
            None => state.set_selected_index(None, context.window, cx),
        });
    }

    let focus_handle = select.state.focus_handle(context.cx);
    // Registered under its id, so the inspector can focus it and report whether it is.
    if let Ok(mut handles) = context.runtime.focus_handles.lock() {
        handles.insert((context.window_id, node.id.clone()), focus_handle);
    }
    let mut element = Select::new(&select.state)
        .accessibility_id(node.id.clone())
        .accessibility_label(node.label)
        .disabled(node.disabled)
        .cleanable(node.cleanable);
    // A list wider than its box, for options longer than the box (0: the box's width).
    if node.menu_width > 0.0 {
        let ui_scale = context.runtime.ui_scale();
        element = element.menu_width(gpui::px(node.menu_width as f32 * ui_scale));
    }
    if let Some(placeholder) = node.placeholder {
        element = element.placeholder(placeholder);
    }
    element = match node.size.as_deref() {
        Some("xs") => element.xsmall(),
        Some("sm") => element.small(),
        Some("lg") => element.large(),
        _ => element,
    };

    let selector = node.id.clone();
    let field = gpui::div()
        .key_context(crate::element::ACTIVATABLE_CONTEXT)
        .debug_selector(move || selector)
        .flex()
        .h(gpui::px(component_height));
    let mut style = node.style;

    forward_component_width(field, &mut style)
        .child(apply_component_styles(element, style))
        .into_any_element()
}

#[cfg(feature = "components")]
pub(crate) fn render_combobox_component(
    node: ComboboxComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    use crate::{push_event_sequenced, EventValue, InputKind, NativeEvent};
    use gpui::{
        AppContext, InteractiveElement, IntoElement, ParentElement, StatefulInteractiveElement,
        Styled,
    };

    use gpui_component::{
        combobox::{Combobox, ComboboxEvent, ComboboxState},
        IndexPath, Sizable,
    };

    let component_height = component_input_height(node.size.as_deref(), node.style.height, context);
    let options = native_select_options(&node.options);
    let mut accessibility = choice_accessibility(
        node.label.clone(),
        node.value.as_deref(),
        node.placeholder.clone(),
        &options,
    );

    if context.components.combobox_mut(&node.id).is_none() {
        let selected_indices = node
            .value
            .as_ref()
            .and_then(|value| {
                options
                    .iter()
                    .position(|option| option.value.as_ref() == value)
            })
            .map(IndexPath::new)
            .into_iter()
            .collect::<Vec<_>>();
        let search_event: SharedEvent = Arc::new(Mutex::new(node.search.clone()));
        let query: SharedQuery = Arc::new(Mutex::new(String::new()));
        let delegate = NativeComboboxDelegate::new(
            options.clone(),
            context.runtime.clone(),
            context.window_id,
            search_event.clone(),
            query.clone(),
        );
        let state = context.cx.new(|cx| {
            ComboboxState::new(delegate, selected_indices, context.window, cx).searchable(true)
        });
        let binding: SharedBinding<Option<String>> = Arc::new(Mutex::new(ControlledBinding::new(
            node.change.clone(),
            node.value.clone(),
        )));
        let runtime = context.runtime.clone();
        let window_id = context.window_id;
        let event_binding = binding.clone();
        let subscription = context.cx.subscribe_in(
            &state,
            context.window,
            move |_root, _state, event: &ComboboxEvent<NativeComboboxDelegate>, _window, _cx| {
                let ComboboxEvent::Change(values) = event else {
                    return;
                };
                let value = values.first().map(ToString::to_string);
                let event = event_binding
                    .lock()
                    .ok()
                    .and_then(|binding| binding.event.clone());

                if let Some(event) = event {
                    let event_value = value
                        .clone()
                        .map(EventValue::String)
                        .unwrap_or(EventValue::Nil);
                    let sequence = push_event_sequenced(
                        &runtime,
                        NativeEvent::Input {
                            kind: InputKind::Change,
                            window_id,
                            event,
                            value: Some(event_value),
                            masked: false,
                        },
                    );
                    if let (Ok(sequence), Ok(mut binding)) = (sequence, event_binding.lock()) {
                        binding.push_pending(value, sequence);
                    }
                }
            },
        );

        context.components.insert_combobox(
            &node.id,
            ComponentCombobox {
                state,
                binding,
                search_event,
                query,
                options: options.clone(),
                _subscription: subscription,
            },
        );
    }

    let combobox = context
        .components
        .combobox_mut(&node.id)
        .expect("component combobox should exist");
    if let Ok(mut search_event) = combobox.search_event.lock() {
        *search_event = node.search.clone();
    }

    let options_changed = combobox.options != options;
    if options_changed {
        combobox.options = options.clone();
        let delegate = NativeComboboxDelegate::new(
            options.clone(),
            context.runtime.clone(),
            context.window_id,
            combobox.search_event.clone(),
            combobox.query.clone(),
        );
        combobox.state.update(context.cx, |state, cx| {
            state.set_items(delegate, context.window, cx)
        });
    }

    let apply_value = combobox
        .binding
        .lock()
        .map(|mut binding| {
            binding.event = node.change.clone();
            binding.reconcile(&node.value, context.acknowledged_events)
        })
        .unwrap_or(true)
        || options_changed;
    let current_value = combobox
        .state
        .read(context.cx)
        .selected_value()
        .map(|value| value.to_string());
    if apply_value && current_value != node.value {
        let query = combobox
            .query
            .lock()
            .map(|query| query.clone())
            .unwrap_or_default();
        let filtered = filter_options(&options, &query);
        let selected_indices = node
            .value
            .as_ref()
            .and_then(|value| {
                filtered
                    .iter()
                    .position(|option| option.value.as_ref() == value)
            })
            .map(IndexPath::new)
            .into_iter()
            .collect::<Vec<_>>();
        combobox.state.update(context.cx, |state, cx| {
            state.set_selected_indices(selected_indices, context.window, cx)
        });
    }

    let current_accessibility_value = combobox
        .state
        .read(context.cx)
        .selected_value()
        .map(|value| value.to_string());
    accessibility.value =
        selected_choice_label(current_accessibility_value.as_deref(), &combobox.options);
    let mut element = Combobox::new(&combobox.state)
        .disabled(node.disabled || node.loading)
        .cleanable(node.cleanable)
        // The pinned upstream locale uses ComboBox, but its default lookup uses Combobox.
        .placeholder("Please select")
        .search_placeholder("Search...");
    if let Some(placeholder) = node.placeholder {
        element = element.placeholder(placeholder);
    }
    if let Some(search_placeholder) = node.search_placeholder {
        element = element.search_placeholder(search_placeholder);
    }
    element = match node.size.as_deref() {
        Some("xs") => element.xsmall(),
        Some("sm") => element.small(),
        Some("lg") => element.large(),
        _ => element,
    };

    let selector = node.id.clone();
    let mut accessible_element = gpui::div()
        .id(format!("combobox-accessibility-{}", node.id))
        .key_context(crate::element::ACTIVATABLE_CONTEXT)
        .debug_selector(move || selector)
        .role(gpui::Role::Group)
        .aria_label(accessibility.label)
        .w_full();
    if let Some(value) = accessibility.value {
        accessible_element = accessible_element.aria_value(value);
    }
    if let Some(placeholder) = accessibility.placeholder {
        accessible_element = accessible_element.aria_placeholder(placeholder);
    }
    let mut style = node.style;
    let accessible_element = forward_component_width(accessible_element, &mut style);

    accessible_element
        .child(constrain_full_size_component(
            apply_component_styles(element, style),
            component_height,
        ))
        .into_any_element()
}

#[cfg(not(feature = "components"))]
pub(crate) fn render_combobox_component(
    node: ComboboxComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    let label = node
        .value
        .as_ref()
        .and_then(|value| node.options.iter().find(|option| &option.value == value))
        .map(|option| option.label.clone())
        .or(node.placeholder);

    render_component_fallback(node.style, label, Vec::new(), context)
}

#[cfg(not(feature = "components"))]
pub(crate) fn render_select_component(
    node: SelectComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    let label = node
        .value
        .as_ref()
        .and_then(|value| node.options.iter().find(|option| &option.value == value))
        .map(|option| option.label.clone())
        .or(node.placeholder);

    render_component_fallback(node.style, label, Vec::new(), context)
}

#[cfg(not(feature = "components"))]
pub(crate) fn render_input_component(
    element_id: usize,
    node: InputComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    super::super::render_input_primitive(
        element_id,
        element_id,
        InputNode {
            style: node.style,
            id: Some(node.id),
            value: node.value,
            placeholder: node.placeholder,
            focus_request: node.focus_request,
            change: node.change,
            keydown: None,
            keyup: None,
            focus: node.focus,
            blur: node.blur,
        },
        context,
    )
}

#[cfg(all(test, feature = "components"))]
mod tests {
    use super::{choice_accessibility, native_select_options, ChoiceAccessibility};
    use crate::{gpui, SelectOptionNode};

    #[gpui::test]
    fn a_controlled_update_while_composing_replaces_the_whole_edit(cx: &mut gpui::TestAppContext) {
        use gpui::EntityInputHandler;
        use gpui_component::input::InputState;

        cx.update(gpui_component::init);
        let (state, cx) = cx.add_window_view(InputState::new);
        cx.update(|window, cx| {
            state.update(cx, |state, cx| {
                state.set_value("ab", window, cx);
                state.set_selected_range(2..2, cx);
                // An input method composing "c" after "ab".
                state.replace_and_mark_text_in_range(None, "c", None, window, cx);
                assert_eq!(state.value().as_ref(), "abc");
                assert!(state.marked_text_range(window, cx).is_some());

                super::replace_input_value(state, "AB", window, cx);
                assert_eq!(state.value().as_ref(), "AB");
                assert_eq!(state.selected_range(), 2..2);
            })
        });
    }

    // `UI.input` and `text_surface` both edit through `InputState`.
    #[gpui::test]
    fn a_composition_selects_within_its_marked_text(cx: &mut gpui::TestAppContext) {
        use gpui::EntityInputHandler;
        use gpui_component::input::InputState;

        cx.update(gpui_component::init);
        let (state, cx) = cx.add_window_view(InputState::new);
        cx.update(|window, cx| {
            state.update(cx, |state, cx| {
                state.set_value("ab", window, cx);
                state.set_selected_range(2..2, cx);
                // The caret at the end of "に" (one UTF-16 unit, three bytes).
                state.replace_and_mark_text_in_range(None, "に", Some(1..1), window, cx);
                assert_eq!(state.selected_range(), 5..5);
                // Updated, "にほ" of "にほん" selected (as a clause being converted).
                state.replace_and_mark_text_in_range(None, "にほん", Some(0..2), window, cx);
                assert_eq!(state.value().as_ref(), "abにほん");
                assert_eq!(state.selected_range(), 2..8);
                // UTF-16 offsets past a surrogate pair.
                state.replace_and_mark_text_in_range(None, "😀か", Some(2..3), window, cx);
                assert_eq!(state.selected_range(), 6..9);
                assert_eq!(state.marked_text_range(window, cx), Some(2..5));
            })
        });
    }

    #[gpui::test]
    fn masked_input_ignores_copy_and_cut(cx: &mut gpui::TestAppContext) {
        use gpui::{ClipboardItem, Focusable, IntoElement, ParentElement, Render, Styled};
        use gpui_component::input::{Copy, Cut, Input, InputState};

        struct Host(gpui::Entity<InputState>);

        impl Render for Host {
            fn render(
                &mut self,
                _window: &mut gpui::Window,
                _cx: &mut gpui::Context<Self>,
            ) -> impl IntoElement {
                gpui::div().size_full().child(Input::new(&self.0))
            }
        }

        cx.update(gpui_component::init);
        let mut created = None;
        let (_root, cx) = cx.add_window_view(|window, cx| {
            let state = gpui::AppContext::new(cx, |cx| InputState::new(window, cx).masked(true));
            created = Some(state.clone());
            let host = gpui::AppContext::new(cx, |_cx| Host(state));
            gpui_component::Root::new(host, window, cx)
        });
        let state = created.expect("the window was built");

        cx.update(|window, cx| {
            cx.write_to_clipboard(ClipboardItem::new_string("keep-me".into()));
            state.update(cx, |state, cx| {
                state.set_value("hunter2", window, cx);
                state.set_selected_range(0..7, cx);
            });
            state.focus_handle(cx).focus(window, cx);
        });
        cx.run_until_parked();

        cx.dispatch_action(Copy);
        cx.dispatch_action(Cut);
        cx.run_until_parked();

        cx.update(|_window, cx| {
            assert_eq!(
                cx.read_from_clipboard().and_then(|item| item.text()),
                Some("keep-me".to_string())
            );
            assert_eq!(state.read(cx).value().as_ref(), "hunter2");
        });

        // Unmasking restores normal copy and cut.
        cx.update(|window, cx| {
            state.update(cx, |state, cx| {
                state.set_masked(false, window, cx);
                state.set_selected_range(0..7, cx);
            });
        });
        cx.run_until_parked();

        cx.dispatch_action(Copy);
        cx.run_until_parked();
        cx.update(|_window, cx| {
            assert_eq!(
                cx.read_from_clipboard().and_then(|item| item.text()),
                Some("hunter2".to_string())
            );
        });

        cx.dispatch_action(Cut);
        cx.run_until_parked();
        cx.update(|_window, cx| {
            assert_eq!(state.read(cx).value().as_ref(), "");
        });
    }

    /// A window showing the element a closure draws, as `render_input_component` draws a
    /// field: named, with the field's id.
    struct Field(Box<dyn Fn() -> gpui::AnyElement>);

    impl gpui::Render for Field {
        fn render(
            &mut self,
            _window: &mut gpui::Window,
            _cx: &mut gpui::Context<Self>,
        ) -> impl gpui::IntoElement {
            (self.0)()
        }
    }

    fn show_field(
        cx: &mut gpui::TestAppContext,
        draw: impl FnOnce(&mut gpui::Window, &mut gpui::App) -> Box<dyn Fn() -> gpui::AnyElement>,
    ) -> &mut gpui::VisualTestContext {
        use gpui::AppContext;

        cx.update(gpui_component::init);
        let (_root, cx) = cx.add_window_view(|window, cx| {
            let draw = draw(window, cx);
            let field = cx.new(|_cx| Field(draw));
            gpui_component::Root::new(field, window, cx)
        });
        assert!(cx.simulate_a11y_activation());
        cx.run_until_parked();
        cx
    }

    /// The tree's only text box, with its id.
    fn text_box(
        cx: &mut gpui::VisualTestContext,
    ) -> (gpui::accesskit::NodeId, gpui::accesskit::Node) {
        let tree = cx.a11y_tree().expect("an accessibility tree");
        let mut boxes = tree.nodes.into_iter().filter(|(_id, node)| {
            matches!(
                node.role(),
                gpui::Role::TextInput | gpui::Role::MultilineTextInput | gpui::Role::PasswordInput
            )
        });
        let found = boxes.next().expect("a text box");
        assert!(boxes.next().is_none(), "the field is one text box");
        found
    }

    /// The text box's runs: their ids, text and the bytes of each character.
    fn text_runs(
        cx: &mut gpui::VisualTestContext,
    ) -> Vec<(gpui::accesskit::NodeId, String, Vec<u8>)> {
        let (_id, field) = text_box(cx);
        let tree = cx.a11y_tree().expect("an accessibility tree");
        field
            .children()
            .iter()
            .filter_map(|child| tree.nodes.iter().find(|(id, _node)| id == child))
            .filter(|(_id, node)| node.role() == gpui::Role::TextRun)
            .map(|(id, node)| {
                (
                    *id,
                    node.value().unwrap_or_default().to_string(),
                    node.character_lengths().to_vec(),
                )
            })
            .collect()
    }

    fn act(
        cx: &mut gpui::VisualTestContext,
        action: gpui::accesskit::Action,
        data: gpui::accesskit::ActionData,
    ) {
        let (target_node, _node) = text_box(cx);
        let target_tree = cx.a11y_tree().expect("an accessibility tree").tree_id;
        assert!(cx.simulate_a11y_action(gpui::accesskit::ActionRequest {
            action,
            target_tree,
            target_node,
            data: Some(data),
        }));
        cx.run_until_parked();
    }

    fn selection(
        anchor: (gpui::accesskit::NodeId, usize),
        focus: (gpui::accesskit::NodeId, usize),
    ) -> gpui::accesskit::ActionData {
        let position = |(node, character_index)| gpui::accesskit::TextPosition {
            node,
            character_index,
        };
        gpui::accesskit::ActionData::SetTextSelection(gpui::accesskit::TextSelection {
            anchor: position(anchor),
            focus: position(focus),
        })
    }

    #[gpui::test]
    fn a_line_input_is_one_text_box_assistive_technology_reads_and_edits(
        cx: &mut gpui::TestAppContext,
    ) {
        use gpui::accesskit::{Action, ActionData};
        use gpui::{AppContext, Focusable, IntoElement};
        use gpui_component::input::{Input, InputEvent, InputState};

        let changes = std::rc::Rc::new(std::cell::RefCell::new(Vec::<String>::new()));
        let mut created = None;
        let heard = changes.clone();
        let cx = show_field(cx, |window, cx| {
            let state = cx.new(|cx| {
                InputState::new(window, cx)
                    .default_value("héllo 😀")
                    .placeholder("Name")
            });
            cx.subscribe(&state, move |state, event: &InputEvent, cx| {
                if matches!(event, InputEvent::Change) {
                    heard.borrow_mut().push(state.read(cx).value().to_string());
                }
            })
            .detach();
            created = Some(state.clone());
            Box::new(move || {
                Input::new(&state)
                    .accessibility_id("display-name")
                    .aria_label("Display name")
                    .into_any_element()
            })
        });
        let state = created.expect("the window was built");
        cx.update(|window, cx| window.focus(&state.focus_handle(cx), cx));
        cx.run_until_parked();

        let (id, field) = text_box(cx);
        assert_eq!(cx.a11y_tree().unwrap().focus, id);
        assert_eq!(field.role(), gpui::Role::TextInput);
        assert_eq!(field.label(), Some("Display name"));
        assert_eq!(field.author_id(), Some("display-name"));
        assert_eq!(field.value(), Some("héllo 😀"));
        assert_eq!(field.placeholder(), Some("Name"));
        assert!(field.text_selection().is_some());
        let runs = text_runs(cx);
        let [(run, text, lengths)] = &runs[..] else {
            panic!("a line is one run: {runs:?}");
        };
        assert_eq!(text, "héllo 😀");
        assert_eq!(lengths, &[1, 2, 1, 1, 1, 1, 4]);

        // From before "é" (byte 1) to after the second "l" (byte 5).
        act(
            cx,
            Action::SetTextSelection,
            selection((*run, 1), (*run, 4)),
        );
        assert_eq!(state.read_with(cx, |state, _| state.selected_range()), 1..5);
        assert_eq!(state.read_with(cx, |state, _| state.cursor()), 5);

        act(cx, Action::SetValue, ActionData::Value("Grace".into()));
        assert_eq!(state.read_with(cx, |state, _| state.value()), "Grace");
        assert_eq!(changes.borrow().as_slice(), &["Grace".to_string()]);
    }

    #[gpui::test]
    fn a_multi_line_input_gives_its_lines_and_takes_a_selection_across_them(
        cx: &mut gpui::TestAppContext,
    ) {
        use gpui::accesskit::{Action, ActionData, NodeId};
        use gpui::{AppContext, IntoElement};
        use gpui_component::input::{Textarea, TextareaState};

        let mut created = None;
        let disabled = std::rc::Rc::new(std::cell::Cell::new(false));
        let is_disabled = disabled.clone();
        let cx = show_field(cx, |window, cx| {
            let state = cx.new(|cx| {
                TextareaState::new(window, cx)
                    .auto_grow(2, 6)
                    .default_value("a\né\n")
            });
            created = Some(state.clone());
            Box::new(move || {
                Textarea::new(&state)
                    .disabled(is_disabled.get())
                    .aria_label("Notes")
                    .into_any_element()
            })
        });
        let state = created.expect("the window was built");

        let (_id, field) = text_box(cx);
        assert_eq!(field.role(), gpui::Role::MultilineTextInput);
        assert_eq!(field.value(), Some("a\né\n"));
        assert!(!field.is_disabled());
        assert!(field.supports_action(Action::SetTextSelection));
        assert!(field.supports_action(Action::SetValue));
        let runs = text_runs(cx);
        assert_eq!(
            runs.iter()
                .map(|(_id, text, lengths)| (text.as_str(), lengths.as_slice()))
                .collect::<Vec<_>>(),
            [("a\n", &[1, 1][..]), ("é\n", &[2, 1]), ("", &[])]
        );

        // Backwards, from the last, empty line to the first line's end.
        let (first, last) = (runs[0].0, runs[2].0);
        act(
            cx,
            Action::SetTextSelection,
            selection((last, 0), (first, 1)),
        );
        let (range, cursor) =
            state.read_with(cx, |state, _| (state.selected_range(), state.cursor()));
        assert_eq!((range, cursor), (1..5, 1));
        let given = *text_box(cx).1.text_selection().expect("a selection");
        assert_eq!((given.anchor.node, given.anchor.character_index), (last, 0));
        assert_eq!((given.focus.node, given.focus.character_index), (first, 1));

        // A run that isn't the field's changes nothing.
        act(
            cx,
            Action::SetTextSelection,
            selection((NodeId(999_999), 0), (first, 0)),
        );
        assert_eq!(state.read_with(cx, |state, _| state.selected_range()), 1..5);

        // Disabled, it says so and takes no value.
        disabled.set(true);
        cx.update(|window, _cx| window.refresh());
        cx.run_until_parked();
        let (_id, field) = text_box(cx);
        assert!(field.is_disabled());
        assert!(!field.supports_action(Action::SetValue));
        act(cx, Action::SetValue, ActionData::Value("blocked".into()));
        assert_eq!(state.read_with(cx, |state, _| state.value()), "a\né\n");
    }

    #[gpui::test]
    fn a_masked_input_is_a_password_field_that_gives_no_text(cx: &mut gpui::TestAppContext) {
        use gpui::{AppContext, IntoElement};
        use gpui_component::input::{Input, InputState};

        let cx = show_field(cx, |window, cx| {
            let state = cx.new(|cx| {
                InputState::new(window, cx)
                    .masked(true)
                    .default_value("secret")
            });
            Box::new(move || {
                Input::new(&state)
                    .aria_label("Password")
                    .mask_toggle()
                    .into_any_element()
            })
        });
        let (_id, field) = text_box(cx);
        assert_eq!(field.role(), gpui::Role::PasswordInput);
        assert_eq!(field.label(), Some("Password"));
        assert_eq!(field.value(), None);
        assert!(text_runs(cx).is_empty());
    }

    #[test]
    fn choice_accessibility_uses_the_selected_visible_label() {
        let options = native_select_options(&[SelectOptionNode {
            label: "Elixir".to_string(),
            value: "ex".to_string(),
        }]);

        assert_eq!(
            choice_accessibility(
                "Language".to_string(),
                Some("ex"),
                Some("Choose a language".to_string()),
                &options,
            ),
            ChoiceAccessibility {
                label: "Language".to_string(),
                value: Some("Elixir".to_string()),
                placeholder: Some("Choose a language".to_string()),
            }
        );
    }
}

#[cfg(feature = "components")]
fn native_select_options(options: &[SelectOptionNode]) -> Vec<NativeSelectOption> {
    options
        .iter()
        .map(|option| NativeSelectOption {
            label: option.label.clone().into(),
            value: option.value.clone().into(),
            disabled: false,
            recorder: None,
        })
        .collect()
}

/// A select's options, each recording itself through `recorder` while its list is open.
#[cfg(feature = "components")]
fn native_choice_options(
    options: &[RadioOptionNode],
    recorder: &Arc<OptionRecorder>,
) -> Vec<NativeSelectOption> {
    options
        .iter()
        .enumerate()
        .map(|(row, option)| NativeSelectOption {
            label: option.label.clone().into(),
            value: option.value.clone().into(),
            disabled: option.disabled,
            recorder: Some((row, recorder.clone())),
        })
        .collect()
}
