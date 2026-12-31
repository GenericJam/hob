use crate::{gpui, DropTargetComponentNode, ElementRenderContext};

#[cfg(feature = "components")]
use std::sync::atomic::{AtomicU64, Ordering};
#[cfg(feature = "components")]
use std::sync::{Arc, Mutex};

#[cfg(feature = "components")]
static NEXT_TRANSFER_SESSION_ID: AtomicU64 = AtomicU64::new(1);

#[cfg(feature = "components")]
pub(crate) struct ComponentDropTarget {
    id: String,
    session: Arc<Mutex<Option<TransferSession>>>,
    runtime: crate::SharedRuntime,
    window_id: u64,
    leave_event: Option<String>,
}

#[cfg(feature = "components")]
impl ComponentDropTarget {
    fn new(node: &DropTargetComponentNode, context: &ElementRenderContext<'_, '_>) -> Self {
        Self {
            id: node.id.clone(),
            session: Arc::new(Mutex::new(None)),
            runtime: context.runtime.clone(),
            window_id: context.window_id,
            leave_event: node.drag_leave.clone(),
        }
    }

    fn update(&mut self, node: &DropTargetComponentNode) {
        self.leave_event.clone_from(&node.drag_leave);
    }

    pub(crate) fn terminate_removed(&self) {
        let Ok(mut session) = self.session.lock() else {
            return;
        };
        if let (Some(active), Some(event)) = (
            session.take().filter(TransferSession::entered),
            self.leave_event.as_deref(),
        ) {
            emit_transfer(
                &self.runtime,
                crate::InputKind::DragLeave,
                self.window_id,
                event,
                TransferEmission {
                    target_id: &self.id,
                    session_id: active.session_id,
                    position: active.last_position,
                    offer: None,
                },
            );
        }
    }
}

#[cfg(feature = "components")]
pub(crate) fn render(
    element_id: usize,
    node: DropTargetComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    use crate::element::apply_generated_render_styles;
    use gpui::{InteractiveElement, IntoElement, ParentElement};

    // Recorded before its children, as a container is: they are drawn over it.
    let observer = context.runtime.inspector.enabled().then(|| {
        crate::inspect::element_observer(
            crate::inspect::InspectMeta {
                id: Some(node.id.clone()),
                features: vec!["file_drop".to_string()],
                ..crate::inspect::InspectMeta::leaf(element_id, "ui_drop_target", None, None)
            },
            context.runtime.clone(),
            context.window_id,
        )
    });

    if context.components.drop_target_mut(&node.id).is_none() {
        let component = ComponentDropTarget::new(&node, context);
        context.components.insert_drop_target(&node.id, component);
    }
    let component = context
        .components
        .drop_target_mut(&node.id)
        .expect("drop target must exist after insertion");
    component.update(&node);
    let move_session = component.session.clone();
    let drop_session = component.session.clone();
    let exit_session = component.session.clone();

    let children = node
        .children
        .into_iter()
        .map(|child| child.render(context))
        .collect::<Vec<_>>();
    let move_runtime = context.runtime.clone();
    let drop_runtime = context.runtime.clone();
    let exit_runtime = context.runtime.clone();
    let window_id = context.window_id;
    let target_id = node.id.clone();
    let move_target_id = target_id.clone();
    let exit_target_id = target_id.clone();
    let move_event = node.drag_move.clone();
    let enter_event = node.drag_enter.clone();
    let leave_event = node.drag_leave.clone();
    let exit_event = node.drag_leave.clone();
    let drop_event = node.drop.clone();

    apply_generated_render_styles(gpui::div(), node.style)
        .id(node.id)
        .children(observer)
        .children(children)
        .child(gpui::canvas(
            |_bounds, _window, _cx| (),
            move |_bounds, (), window, _cx| {
                let session = exit_session.clone();
                let runtime = exit_runtime.clone();
                let event = exit_event.clone();
                let target_id = exit_target_id.clone();
                window.on_mouse_event(
                    move |file_event: &gpui::FileDropEvent, phase, _window, _cx| {
                        if phase != gpui::DispatchPhase::Bubble
                            || !matches!(file_event, gpui::FileDropEvent::Exited)
                        {
                            return;
                        }
                        let Ok(mut session) = session.lock() else {
                            return;
                        };
                        let position = session.as_ref().map(|active| active.last_position);
                        if let Some(position) = position {
                            terminate_session(
                                &mut session,
                                &runtime,
                                window_id,
                                event.as_deref(),
                                &target_id,
                                position,
                            );
                        }
                    },
                );
            },
        ))
        .can_drop(|value, _window, _cx| value.is::<gpui::ExternalPaths>())
        .on_drag_move::<gpui::ExternalPaths>(move |event, _window, cx| {
            let Ok(mut session) = move_session.lock() else {
                return;
            };
            let position = event.event.position;
            if !event.bounds.contains(&position) {
                terminate_session(
                    &mut session,
                    &move_runtime,
                    window_id,
                    leave_event.as_deref(),
                    &move_target_id,
                    position,
                );
                return;
            }
            if session.is_none() {
                // Read once for a drag, not for each move: there may be thousands.
                let paths = event.drag(cx);
                let offer = if paths.is_too_large() {
                    Err(hob_core::transfer::TooLarge)
                } else {
                    hob_core::transfer::paths(paths.paths().iter().map(std::path::PathBuf::as_path))
                };
                // A text from another program, or nothing.
                if offer.as_ref().is_ok_and(Vec::is_empty) {
                    return;
                }
                let session_id = NEXT_TRANSFER_SESSION_ID.fetch_add(1, Ordering::Relaxed);
                *session = Some(TransferSession {
                    session_id,
                    last_position: position,
                    offer: offer.clone(),
                });
                // One that is too large is only told when it is dropped.
                if let (Some(event_name), Ok(_paths)) = (enter_event.as_deref(), &offer) {
                    emit_transfer(
                        &move_runtime,
                        crate::InputKind::DragEnter,
                        window_id,
                        event_name,
                        TransferEmission {
                            target_id: &move_target_id,
                            session_id,
                            position,
                            offer: Some(offer),
                        },
                    );
                }
            }
            if let (Some(event_name), Some(session)) = (move_event.as_deref(), session.as_mut()) {
                if session.last_position == position || session.offer.is_err() {
                    return;
                }
                session.last_position = position;
                emit_transfer(
                    &move_runtime,
                    crate::InputKind::DragMove,
                    window_id,
                    event_name,
                    TransferEmission {
                        target_id: &move_target_id,
                        session_id: session.session_id,
                        position,
                        offer: None,
                    },
                );
            }
        })
        .on_drop::<gpui::ExternalPaths>(move |_paths, window, _cx| {
            let Ok(mut session) = drop_session.lock() else {
                return;
            };
            let Some(active) = session.take() else {
                return;
            };
            if let Some(event_name) = drop_event.as_deref() {
                emit_transfer(
                    &drop_runtime,
                    crate::InputKind::Drop,
                    window_id,
                    event_name,
                    TransferEmission {
                        target_id: &target_id,
                        session_id: active.session_id,
                        position: window.mouse_position(),
                        offer: Some(active.offer),
                    },
                );
            }
        })
        .into_any_element()
}

#[cfg(feature = "components")]
#[derive(Clone)]
struct TransferSession {
    session_id: u64,
    last_position: gpui::Point<gpui::Pixels>,
    offer: Offer,
}

/// The paths of a drag, or that they are too large.
#[cfg(feature = "components")]
type Offer = Result<Vec<Vec<u8>>, hob_core::transfer::TooLarge>;

#[cfg(feature = "components")]
impl TransferSession {
    /// Whether the app was told that it came, and so has to be told that it left.
    fn entered(&self) -> bool {
        self.offer.is_ok()
    }
}

#[cfg(feature = "components")]
fn terminate_session(
    session: &mut Option<TransferSession>,
    runtime: &crate::SharedRuntime,
    window_id: u64,
    event: Option<&str>,
    target_id: &str,
    position: gpui::Point<gpui::Pixels>,
) {
    if let (Some(active), Some(event)) = (session.take().filter(TransferSession::entered), event) {
        emit_transfer(
            runtime,
            crate::InputKind::DragLeave,
            window_id,
            event,
            TransferEmission {
                target_id,
                session_id: active.session_id,
                position,
                offer: None,
            },
        );
    }
}

#[cfg(feature = "components")]
struct TransferEmission<'a> {
    target_id: &'a str,
    session_id: u64,
    position: gpui::Point<gpui::Pixels>,
    offer: Option<Offer>,
}

#[cfg(feature = "components")]
fn emit_transfer(
    runtime: &crate::SharedRuntime,
    kind: crate::InputKind,
    window_id: u64,
    event: &str,
    emission: TransferEmission<'_>,
) {
    let payload = emission
        .offer
        .map(|offer| crate::TransferPayload::of(offer.map(|paths| (None, paths))));
    // Template points, like the app's own lengths (window points at UI scale 1).
    let scale = f64::from(runtime.ui_scale());
    let _ = crate::push_event(
        runtime,
        crate::NativeEvent::Transfer {
            kind,
            window_id,
            event: event.to_string(),
            value: crate::TransferEventValue {
                session_id: emission.session_id,
                target_id: emission.target_id.to_string(),
                x: f32::from(emission.position.x) as f64 / scale,
                y: f32::from(emission.position.y) as f64 / scale,
                coordinate_space: crate::ui_scale::APP_COORDINATE_SPACE.to_string(),
                payload,
            },
        },
    );
}

#[cfg(not(feature = "components"))]
pub(crate) fn render(
    _element_id: usize,
    node: DropTargetComponentNode,
    context: &mut ElementRenderContext<'_, '_>,
) -> gpui::AnyElement {
    super::render_component_fallback(node.style, None, node.children, context)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(feature = "components")]
    #[gpui::test]
    fn removing_an_active_target_emits_leave_and_rejects_submit(cx: &mut gpui::TestAppContext) {
        use gpui::{point, px, size, FileDropEvent, IntoElement};
        use smallvec::smallvec;
        use std::path::PathBuf;

        let runtime = std::sync::Arc::new(crate::runtime::RuntimeState::new());
        let state = std::sync::Arc::new(crate::WindowState::new(drop_target_tree(), Vec::new()));
        let runtime_for_view = runtime.clone();
        let state_for_view = state.clone();
        let (view, cx) = cx.add_window_view(move |_window, _cx| {
            crate::ElixirRoot::new(state_for_view, runtime_for_view, 7, false, false, false)
        });
        cx.draw(
            point(px(0.0), px(0.0)),
            size(px(200.0), px(120.0)),
            |_window, _cx| view.clone().into_any_element(),
        );
        cx.simulate_event(FileDropEvent::Entered {
            position: point(px(20.0), px(20.0)),
            paths: gpui::ExternalPaths(smallvec![PathBuf::from("/display/a")]),
        });

        assert!(state
            .replace_tree(crate::ElementNode::empty_root(), 0)
            .is_some());
        cx.update(|window, cx| window.draw(cx).clear(cx));
        cx.simulate_event(FileDropEvent::Submit {
            position: point(px(20.0), px(20.0)),
        });

        assert_eq!(
            transfer_kinds(&runtime.events.waiting()),
            vec!["enter", "leave"]
        );
    }

    /// The system may deliver a whole drag between two frames.
    #[cfg(feature = "components")]
    #[gpui::test]
    fn files_dropped_on_a_scrollbar_before_another_frame_reach_the_target_under_it(
        cx: &mut gpui::TestAppContext,
    ) {
        use gpui::{point, px, size, FileDropEvent, IntoElement, PlatformInput};
        use smallvec::smallvec;
        use std::path::PathBuf;

        let filler = crate::ElementNode::Div(crate::ContainerNode::plain_div(
            crate::StyleAttrs {
                height: Some(px(400.0).into()),
                flex_shrink: Some(0.0),
                ..Default::default()
            },
            Vec::new(),
        ));
        let mut scroll = crate::ContainerNode::plain_div(
            crate::StyleAttrs {
                width: Some(px(160.0).into()),
                height: Some(px(80.0).into()),
                ..Default::default()
            },
            vec![filler],
        );
        scroll.tag = crate::GeneratedElementTag::Scroll;
        scroll.scrollbar_always = true;
        let mut target = drop_target_tree();
        let crate::ElementNode::DropTargetComponent(node) = &mut target else {
            panic!("a drop target");
        };
        node.children = vec![crate::ElementNode::Div(scroll)];

        let runtime = std::sync::Arc::new(crate::runtime::RuntimeState::new());
        let state = std::sync::Arc::new(crate::WindowState::new(target, Vec::new()));
        let runtime_for_view = runtime.clone();
        cx.update(gpui_component::init);
        let (view, cx) = cx.add_window_view(move |_window, _cx| {
            crate::ElixirRoot::new(state, runtime_for_view, 7, false, false, false)
        });
        cx.draw(
            point(px(0.0), px(0.0)),
            size(px(200.0), px(120.0)),
            |_window, _cx| view.clone().into_any_element(),
        );

        // On the strip, below the thumb.
        let position = point(px(153.0), px(60.0));
        cx.update(|window, cx| {
            let paths = gpui::ExternalPaths(smallvec![PathBuf::from("/display/a")]);
            for event in [
                FileDropEvent::Entered { position, paths },
                FileDropEvent::Submit { position },
            ] {
                window.dispatch_event(PlatformInput::FileDrop(event), cx);
            }
        });
        assert_eq!(
            transfer_kinds(&runtime.events.waiting()),
            vec!["enter", "drop"]
        );
    }

    #[cfg(feature = "components")]
    #[gpui::test]
    fn stable_target_identity_survives_rerender(cx: &mut gpui::TestAppContext) {
        use gpui::{point, px, size, FileDropEvent, IntoElement};
        use smallvec::smallvec;
        use std::path::PathBuf;

        let runtime = std::sync::Arc::new(crate::runtime::RuntimeState::new());
        let state = std::sync::Arc::new(crate::WindowState::new(drop_target_tree(), Vec::new()));
        let runtime_for_view = runtime.clone();
        let state_for_view = state.clone();
        let (view, cx) = cx.add_window_view(move |_window, _cx| {
            crate::ElixirRoot::new(state_for_view, runtime_for_view, 7, false, false, false)
        });
        cx.draw(
            point(px(0.0), px(0.0)),
            size(px(200.0), px(120.0)),
            |_window, _cx| view.clone().into_any_element(),
        );
        cx.simulate_event(FileDropEvent::Entered {
            position: point(px(20.0), px(20.0)),
            paths: gpui::ExternalPaths(smallvec![PathBuf::from("/display/a")]),
        });

        assert!(state.replace_tree(drop_target_tree(), 0).is_some());
        cx.update(|window, cx| window.draw(cx).clear(cx));
        cx.simulate_event(FileDropEvent::Pending {
            position: point(px(30.0), px(25.0)),
        });
        cx.simulate_event(FileDropEvent::Submit {
            position: point(px(30.0), px(25.0)),
        });

        let events = runtime.events.waiting();
        assert_eq!(transfer_kinds(&events), vec!["enter", "move", "drop"]);
        let ids = events
            .iter()
            .filter_map(|event| match event {
                crate::NativeEvent::Transfer { value, .. } => Some(value.session_id),
                _ => None,
            })
            .collect::<Vec<_>>();
        assert!(ids.iter().all(|id| *id == ids[0]));
    }

    #[cfg(feature = "components")]
    #[gpui::test]
    fn rendered_target_routes_enter_move_drop_and_rejects_stale_submit(
        cx: &mut gpui::TestAppContext,
    ) {
        use gpui::{point, px, size, FileDropEvent, IntoElement};
        use smallvec::smallvec;
        use std::path::PathBuf;

        let runtime = std::sync::Arc::new(crate::runtime::RuntimeState::new());
        let state = std::sync::Arc::new(crate::WindowState::new(drop_target_tree(), Vec::new()));
        let runtime_for_view = runtime.clone();
        let state_for_view = state;
        let (view, cx) = cx.add_window_view(move |_window, _cx| {
            crate::ElixirRoot::new(state_for_view, runtime_for_view, 7, false, false, false)
        });
        cx.draw(
            point(px(0.0), px(0.0)),
            size(px(200.0), px(120.0)),
            |_window, _cx| view.clone().into_any_element(),
        );

        let position = point(px(20.0), px(20.0));
        cx.simulate_event(FileDropEvent::Entered {
            position,
            paths: gpui::ExternalPaths(smallvec![PathBuf::from("/display/a")]),
        });
        cx.simulate_event(FileDropEvent::Pending {
            position: point(px(30.0), px(25.0)),
        });
        cx.simulate_event(FileDropEvent::Submit {
            position: point(px(30.0), px(25.0)),
        });
        cx.simulate_event(FileDropEvent::Submit {
            position: point(px(30.0), px(25.0)),
        });

        let events = runtime.events.waiting();
        assert_eq!(transfer_kinds(&events), vec!["enter", "move", "drop"]);
        let session_ids = events
            .iter()
            .filter_map(|event| match event {
                crate::NativeEvent::Transfer { value, .. } => Some(value.session_id),
                _ => None,
            })
            .collect::<Vec<_>>();
        assert_eq!(session_ids.len(), 3);
        assert!(session_ids.iter().all(|id| *id == session_ids[0]));
    }

    #[cfg(feature = "components")]
    #[gpui::test]
    fn rendered_target_routes_platform_exit(cx: &mut gpui::TestAppContext) {
        use gpui::{point, px, size, FileDropEvent, IntoElement};
        use smallvec::smallvec;
        use std::path::PathBuf;

        let runtime = std::sync::Arc::new(crate::runtime::RuntimeState::new());
        let state = std::sync::Arc::new(crate::WindowState::new(drop_target_tree(), Vec::new()));
        let runtime_for_view = runtime.clone();
        let (view, cx) = cx.add_window_view(move |_window, _cx| {
            crate::ElixirRoot::new(state, runtime_for_view, 7, false, false, false)
        });
        cx.draw(
            point(px(0.0), px(0.0)),
            size(px(200.0), px(120.0)),
            |_window, _cx| view.clone().into_any_element(),
        );
        cx.simulate_event(FileDropEvent::Entered {
            position: point(px(20.0), px(20.0)),
            paths: gpui::ExternalPaths(smallvec![PathBuf::from("/display/a")]),
        });
        cx.simulate_event(FileDropEvent::Exited);

        assert_eq!(
            transfer_kinds(&runtime.events.waiting()),
            vec!["enter", "leave"]
        );
    }

    #[cfg(feature = "components")]
    fn drop_target_tree() -> crate::ElementNode {
        let style = crate::StyleAttrs {
            width: Some(gpui::px(160.0).into()),
            height: Some(gpui::px(80.0).into()),
            ..Default::default()
        };
        crate::ElementNode::DropTargetComponent(crate::DropTargetComponentNode {
            style,
            id: "drop-zone".to_string(),
            children: Vec::new(),
            drag_enter: Some("enter".to_string()),
            drag_move: Some("move".to_string()),
            drag_leave: Some("leave".to_string()),
            drop: Some("drop".to_string()),
        })
    }

    #[cfg(feature = "components")]
    fn transfer_kinds(events: &[crate::NativeEvent]) -> Vec<&str> {
        events
            .iter()
            .filter_map(|event| match event {
                crate::NativeEvent::Transfer { event, .. } => Some(event.as_str()),
                _ => None,
            })
            .collect()
    }

    /// The window has to hear of it, or the user drops and nothing happens.
    #[cfg(feature = "components")]
    #[gpui::test]
    fn a_drag_that_is_too_large_is_told_when_it_is_dropped(cx: &mut gpui::TestAppContext) {
        use gpui::{point, px, size, FileDropEvent, IntoElement};
        use smallvec::smallvec;
        use std::path::PathBuf;

        let runtime = std::sync::Arc::new(crate::runtime::RuntimeState::new());
        let state = std::sync::Arc::new(crate::WindowState::new(drop_target_tree(), Vec::new()));
        let runtime_for_view = runtime.clone();
        let (view, cx) = cx.add_window_view(move |_window, _cx| {
            crate::ElixirRoot::new(state, runtime_for_view, 7, false, false, false)
        });
        cx.draw(
            point(px(0.0), px(0.0)),
            size(px(200.0), px(120.0)),
            |_window, _cx| view.clone().into_any_element(),
        );
        let position = point(px(20.0), px(20.0));
        let long = "a".repeat(hob_core::transfer::MAX_TRANSFER_BYTES + 1);
        let entered = || FileDropEvent::Entered {
            position,
            paths: gpui::ExternalPaths(smallvec![PathBuf::from(&long)]),
        };

        cx.simulate_event(entered());
        cx.simulate_event(FileDropEvent::Exited);
        assert!(runtime.events.waiting().is_empty());

        cx.simulate_event(entered());
        cx.simulate_event(FileDropEvent::Pending {
            position: point(px(30.0), px(25.0)),
        });
        cx.simulate_event(FileDropEvent::Submit { position });
        let events = runtime.events.waiting();
        assert_eq!(transfer_kinds(&events), vec!["drop"]);
        let [crate::NativeEvent::Transfer { value, .. }] = &events[..] else {
            panic!("one event");
        };
        let payload = value.payload.as_ref().expect("a payload");
        assert_eq!(
            payload.refused,
            Some(crate::event::TransferRefusal::TooLarge)
        );
        assert!(payload.external_paths.is_empty());
    }
}
