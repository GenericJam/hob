use std::collections::VecDeque;
use std::sync::{Arc, Mutex};

/// A control's value as the view last rendered it, and the native edits sent since.
///
/// Every edit is sent with the sequence number of its event. A rendered tree carries
/// the sequence of the last event drained to the view before it was rendered: edits up
/// to it have been seen, and the rendered value is the view's answer to them (taken,
/// refused or rewritten). Edits after it haven't, so the rendered value is older than
/// the control's and the control keeps its own.
#[derive(Clone)]
pub struct ControlledBinding<T> {
    pub event: Option<String>,
    confirmed_value: T,
    /// Values sent with their event sequence, oldest first.
    pending_values: VecDeque<(T, u64)>,
    /// For `reconcile_unless_repeated`: the value of the last tree, the newest edit the view has
    /// seen, whether an edit was sent that no other value has answered since, and whether that
    /// value is the view's own and still has to be shown, because an edit was on its way.
    rendered_value: T,
    seen_edit: Option<T>,
    unanswered: bool,
    unshown: bool,
}

impl<T> ControlledBinding<T>
where
    T: Clone + PartialEq,
{
    pub fn new(event: Option<String>, value: T) -> Self {
        Self {
            event,
            confirmed_value: value.clone(),
            pending_values: VecDeque::new(),
            rendered_value: value,
            seen_edit: None,
            unanswered: false,
            unshown: false,
        }
    }

    /// Records an edit sent to the view as the event numbered `sequence`.
    pub fn push_pending(&mut self, value: T, sequence: u64) {
        self.pending_values.push_back((value, sequence));
        self.unanswered = true;
    }

    /// Whether `value` is the view's own: no edit is waiting for it and it is the value
    /// it rendered last. A control setting it reports a change that isn't the user's.
    pub fn is_confirmed(&self, value: &T) -> bool {
        self.pending_values.is_empty() && value == &self.confirmed_value
    }

    /// The value the view was last told of: the newest edit sent, else the value it
    /// rendered last.
    pub fn reported(&self) -> &T {
        self.pending_values
            .back()
            .map_or(&self.confirmed_value, |(value, _sequence)| value)
    }

    /// Takes a rendered `value`, drawn after the view saw the events up to
    /// `acknowledged`. Returns whether it is authoritative: the control must show it.
    pub fn reconcile(&mut self, value: &T, acknowledged: u64) -> bool {
        if !self.acknowledge(acknowledged) {
            return false;
        }
        self.confirmed_value = value.clone();
        true
    }

    /// `reconcile` for a control whose view need not answer: rendering the value it rendered
    /// before says nothing about the edits since, and the control keeps them. Any other value is
    /// the view's answer to the edits it has seen, and is shown once it has seen them all.
    pub fn reconcile_unless_repeated(&mut self, value: &T, acknowledged: u64) -> bool {
        let reported = self.reported().clone();
        let seen_all = self.acknowledge(acknowledged);
        let repeated = self.rendered_value == *value;
        if !repeated {
            self.rendered_value = value.clone();
            // The newest edit it has seen is the view following the user, not its own value.
            self.unshown = self.seen_edit.as_ref() != Some(value);
        }
        if reported == *value {
            self.unshown = false;
        }
        if repeated && seen_all && self.unanswered && !self.unshown {
            // What the view was last told of, though it doesn't show it.
            self.confirmed_value = reported;
            return false;
        }
        if !seen_all {
            return false;
        }
        self.confirmed_value = value.clone();
        self.seen_edit = None;
        self.unanswered = false;
        self.unshown = false;
        true
    }

    /// Forgets the edits the view has seen. Returns whether those were all.
    fn acknowledge(&mut self, acknowledged: u64) -> bool {
        while self
            .pending_values
            .front()
            .is_some_and(|(_value, sequence)| *sequence <= acknowledged)
        {
            self.seen_edit = self.pending_values.pop_front().map(|(value, _)| value);
        }
        self.pending_values.is_empty()
    }
}

pub type SharedBinding<T> = Arc<Mutex<ControlledBinding<T>>>;

#[cfg(test)]
#[path = "controlled_orders_tests.rs"]
mod orders_tests;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renders_older_than_an_edit_keep_it_until_the_view_has_seen_it() {
        let mut binding = ControlledBinding::new(Some("change".into()), String::new());
        binding.push_pending("a".into(), 1);
        binding.push_pending("ab".into(), 2);
        // Drawn before the view had either edit, then after it had only the first.
        assert!(!binding.reconcile(&String::new(), 0));
        assert!(!binding.reconcile(&"a".into(), 1));
        assert!(binding.reconcile(&"ab".into(), 2));
        assert!(binding.is_confirmed(&"ab".into()));
    }

    #[test]
    fn the_view_answering_an_edit_with_its_previous_value_is_authoritative() {
        let mut binding = ControlledBinding::new(Some("change".into()), "X".to_string());
        binding.push_pending("X\n".into(), 5);
        assert!(binding.reconcile(&"X".into(), 5));
        assert!(binding.is_confirmed(&"X".into()));
        assert!(!binding.is_confirmed(&"X\n".into()));
    }

    #[test]
    fn a_view_that_repeats_its_value_leaves_an_edit_where_it_may() {
        let binding = || ControlledBinding::new(Some("change".into()), "X".to_string());
        let (mut answered, mut kept) = (binding(), binding());
        answered.push_pending("Xy".into(), 1);
        kept.push_pending("Xy".into(), 1);
        assert!(answered.reconcile(&"X".into(), 1));

        for _frame in 0..2 {
            assert!(!kept.reconcile_unless_repeated(&"X".into(), 1));
            assert_eq!(kept.reported(), "Xy");
        }
        // Another value is an answer, and once there is one, the view's value holds.
        assert!(kept.reconcile_unless_repeated(&"cleared".into(), 1));
        assert!(kept.reconcile_unless_repeated(&"cleared".into(), 1));
    }

    #[test]
    fn a_value_the_view_sets_while_an_edit_is_on_its_way_is_shown_after_it() {
        // Drawn before the view has seen the first edit, or the second, or none of three.
        for (seen_first, edits) in [(0, 1), (1, 2), (0, 3)] {
            let mut binding = ControlledBinding::new(Some("change".into()), String::new());
            for sequence in 1..=edits {
                binding.push_pending("a".repeat(sequence as usize), sequence);
            }
            for acknowledged in seen_first..edits {
                assert!(!binding.reconcile_unless_repeated(&"set".into(), acknowledged));
            }
            assert!(binding.reconcile_unless_repeated(&"set".into(), edits));
            // It was shown: the edits after it are the user's again.
            binding.push_pending("setb".into(), edits + 1);
            assert!(!binding.reconcile_unless_repeated(&"set".into(), edits + 1));
        }
    }

    #[test]
    fn a_view_that_shows_an_edit_late_and_then_stops_leaves_the_rest() {
        let mut binding = ControlledBinding::new(Some("change".into()), String::new());
        for (value, sequence) in [("a", 1), ("ab", 2)] {
            binding.push_pending(value.into(), sequence);
        }
        // As it would be without the second edit on its way: "a" is no news to the field.
        assert!(!binding.reconcile_unless_repeated(&"a".into(), 1));
        assert!(!binding.reconcile_unless_repeated(&"a".into(), 2));
        assert_eq!(binding.reported(), "ab");
    }

    #[test]
    fn a_view_that_need_not_answer_is_still_waited_for() {
        let mut binding = ControlledBinding::new(Some("change".into()), String::new());
        // An "a", taken back and typed again. The view has seen one edit, then two.
        for (value, sequence) in [("a", 1), ("", 2), ("a", 3)] {
            binding.push_pending(value.into(), sequence);
        }
        assert!(!binding.reconcile_unless_repeated(&"a".into(), 1));
        assert!(!binding.reconcile_unless_repeated(&String::new(), 2));
        assert!(binding.reconcile_unless_repeated(&"a".into(), 3));
    }

    #[test]
    fn a_value_the_view_sets_wins_once_every_edit_is_seen() {
        let mut binding = ControlledBinding::new(Some("change".into()), 0.0);
        binding.push_pending(1.0, 3);
        assert!(!binding.reconcile(&9.0, 2));
        assert!(binding.reconcile(&9.0, 7));
        assert!(binding.reconcile(&9.0, 7));
    }
}
