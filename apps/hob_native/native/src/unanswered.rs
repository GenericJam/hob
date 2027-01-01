//! The question about a window whose process doesn't answer its close button (`Hob.Native`, "A window
//! that doesn't answer"). `Hob.Windows` keeps the time and says when to ask; here it is drawn over the
//! window, and answered. All of that happens on the thread that draws, so it needs nothing of the
//! process that hangs.
//!
//! While it is there it has the keyboard to itself: what is behind it belongs to a process that wouldn't
//! hear of it.

use crate::gpui;
use crate::window::ElixirRoot;
use crate::{atoms, window_process};
use rustler::{Encoder, Env, OwnedEnv};

/// The texts of the question and of its two buttons, as `Hob.Windows` gives them.
#[derive(Clone, Debug, PartialEq, rustler::NifMap)]
pub(crate) struct Texts {
    pub(crate) title: String,
    pub(crate) text: String,
    pub(crate) wait: String,
    pub(crate) close: String,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Answer {
    Wait,
    Close,
}

/// A question on the screen.
pub(crate) struct Question {
    texts: Texts,
    wait: gpui::FocusHandle,
    close: gpui::FocusHandle,
    /// What had the focus before, and gets it back.
    before: Option<gpui::FocusHandle>,
}

/// What a key does to the question.
#[derive(Debug, PartialEq)]
enum Pressed {
    Answers(Answer),
    /// To the other button. There are two, so both directions are the same.
    Moves,
    Nothing,
}

/// `chosen` is the button that has the focus. A key that is held answers nothing: it was pressed for what
/// was there before.
fn pressed(key: &str, held: bool, chosen: Answer) -> Pressed {
    match key {
        "tab" | "left" | "right" | "up" | "down" => Pressed::Moves,
        _key if held => Pressed::Nothing,
        "enter" | "space" => Pressed::Answers(chosen),
        "escape" => Pressed::Answers(Answer::Wait),
        _key => Pressed::Nothing,
    }
}

/// Tells `Hob.Windows` that the user asked window `window_id` to close. From the thread that draws,
/// before the window's own process can hear of it: its answer mustn't come first.
pub(crate) fn tell_close_clicked(window_id: u64) {
    tell((atoms::hob_close_clicked(), window_id));
}

/// The same from a NIF, whose environment is `env`.
pub(crate) fn tell_close_clicked_from(env: Env, window_id: u64) {
    if let Some(process) = window_process::follower() {
        let _ = env.send(
            &process,
            (atoms::hob_close_clicked(), window_id).encode(env),
        );
    }
}

fn tell(message: impl Encoder) {
    if let Some(process) = window_process::follower() {
        let _ = OwnedEnv::new().send_and_clear(&process, |env| message.encode(env));
    }
}

impl ElixirRoot {
    /// Shows the question, or takes it away.
    pub(crate) fn ask_unanswered(
        &mut self,
        texts: Option<Texts>,
        window: &mut gpui::Window,
        cx: &mut gpui::Context<Self>,
    ) {
        let Some(texts) = texts else {
            self.end_question(window, cx);
            return;
        };
        if let Some(question) = &mut self.question {
            question.texts = texts;
        } else {
            let question = Question {
                texts,
                wait: cx.focus_handle(),
                close: cx.focus_handle(),
                before: window.focused(cx),
            };
            // The button that loses nothing: who is typing just now may press Enter or Space.
            window.focus(&question.wait, cx);
            self.question = Some(question);
        }
        cx.notify();
    }

    /// Returns whether there was one.
    fn end_question(&mut self, window: &mut gpui::Window, cx: &mut gpui::Context<Self>) -> bool {
        let Some(question) = self.question.take() else {
            return false;
        };
        match question.before {
            Some(before) => window.focus(&before, cx),
            None => window.blur(cx),
        }
        cx.notify();
        true
    }

    fn answer_question(
        &mut self,
        answer: Answer,
        window: &mut gpui::Window,
        cx: &mut gpui::Context<Self>,
    ) {
        if self.end_question(window, cx) {
            let answer = match answer {
                Answer::Wait => atoms::wait(),
                Answer::Close => atoms::close(),
            };
            tell((atoms::hob_question_answered(), self.window_id, answer));
        }
    }

    /// Whether the key was for the question: all are while it is there.
    pub(crate) fn question_key(
        &mut self,
        event: &gpui::KeystrokeEvent,
        window: &mut gpui::Window,
        cx: &mut gpui::Context<Self>,
    ) -> bool {
        let Some(question) = &self.question else {
            return false;
        };
        let (chosen, other) = if question.close.is_focused(window) {
            (Answer::Close, &question.wait)
        } else {
            (Answer::Wait, &question.close)
        };
        match pressed(&event.keystroke.key, event.is_held, chosen) {
            Pressed::Answers(answer) => self.answer_question(answer, window, cx),
            Pressed::Moves => {
                let other = other.clone();
                window.focus(&other, cx);
                cx.notify();
            }
            Pressed::Nothing => {}
        }
        true
    }

    /// The question, over everything else in the window.
    pub(crate) fn question_element(
        &self,
        window: &gpui::Window,
        cx: &mut gpui::Context<Self>,
    ) -> Option<gpui::AnyElement> {
        use gpui::{
            InteractiveElement, IntoElement, ParentElement, StatefulInteractiveElement, Styled,
        };
        use hob_core::theme::ThemeColor;

        let question = self.question.as_ref()?;
        let Texts {
            title,
            text,
            wait,
            close,
        } = question.texts.clone();
        let size = crate::window::content_bounds(window).size;

        let buttons = gpui::div()
            .flex()
            .flex_wrap()
            .justify_end()
            .gap_2()
            .child(button(wait, Answer::Wait, &question.wait, cx))
            .child(button(close, Answer::Close, &question.close, cx));

        let panel = gpui::div()
            .id("hob-unanswered")
            .role(gpui::Role::AlertDialog)
            // Read out as the focus comes to a button in it.
            .aria_label(format!("{title}. {text}"))
            .a11y_synthetic_children(|builder| builder.parent_node().set_modal())
            .flex()
            .flex_col()
            .gap_3()
            .p_4()
            .max_w(gpui::rems(26.))
            .rounded_lg()
            .border_1()
            .border_color(color(ThemeColor::Border))
            .bg(color(ThemeColor::Popover))
            .text_color(color(ThemeColor::PopoverForeground))
            .text_sm()
            .child(
                gpui::div()
                    .text_base()
                    .font_weight(gpui::FontWeight::SEMIBOLD)
                    .child(title),
            )
            .child(
                gpui::div()
                    .text_color(color(ThemeColor::MutedForeground))
                    .child(text),
            )
            .child(buttons);

        let over_all = gpui::div()
            .absolute()
            .top_0()
            .left_0()
            .w(size.width)
            .h(size.height)
            .occlude()
            .flex()
            .items_center()
            .justify_center()
            .p_4()
            .bg(gpui::black().opacity(0.5))
            .child(panel);

        // Dialogs, menus and tooltips of the window are behind it too.
        Some(
            gpui::deferred(over_all)
                .with_priority(usize::MAX)
                .into_any_element(),
        )
    }
}

fn color(name: hob_core::theme::ThemeColor) -> gpui::Rgba {
    gpui::rgba(hob_core::theme::Palette::installed().get(name))
}

fn button(
    label: String,
    answer: Answer,
    focus: &gpui::FocusHandle,
    cx: &mut gpui::Context<ElixirRoot>,
) -> gpui::AnyElement {
    use gpui::{
        InteractiveElement, IntoElement, ParentElement, StatefulInteractiveElement, Styled,
    };
    use hob_core::theme::ThemeColor;

    let (id, background, foreground) = match answer {
        Answer::Wait => (
            "hob-unanswered-wait",
            ThemeColor::Secondary,
            ThemeColor::SecondaryForeground,
        ),
        Answer::Close => (
            "hob-unanswered-close",
            ThemeColor::Destructive,
            ThemeColor::DestructiveForeground,
        ),
    };
    // Seen on the red of Close too.
    let ring = color(ThemeColor::PopoverForeground);
    gpui::div()
        .id(id)
        .role(gpui::Role::Button)
        .aria_label(label.clone())
        .track_focus(focus)
        .px_3()
        .py_1()
        .rounded_md()
        .border_2()
        .border_color(gpui::transparent_black())
        .bg(color(background))
        .text_color(color(foreground))
        .cursor_pointer()
        // Always, not only after a key: Enter takes the one that has it.
        .focus(move |style| style.border_color(ring))
        .on_click(
            cx.listener(move |root, _event, window, cx| root.answer_question(answer, window, cx)),
        )
        .child(label)
        .into_any_element()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn enter_and_space_take_the_button_that_has_the_focus_and_escape_waits() {
        for chosen in [Answer::Wait, Answer::Close] {
            assert_eq!(pressed("enter", false, chosen), Pressed::Answers(chosen));
            assert_eq!(pressed("space", false, chosen), Pressed::Answers(chosen));
            assert_eq!(
                pressed("escape", false, chosen),
                Pressed::Answers(Answer::Wait)
            );
            assert_eq!(pressed("tab", false, chosen), Pressed::Moves);
            assert_eq!(pressed("a", false, chosen), Pressed::Nothing);
        }
    }

    #[test]
    fn a_key_that_was_held_before_answers_nothing() {
        for key in ["enter", "space", "escape"] {
            assert_eq!(pressed(key, true, Answer::Close), Pressed::Nothing);
        }
    }
}
