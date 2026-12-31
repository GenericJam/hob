use std::collections::VecDeque;
use std::sync::{Arc, Mutex};

/// A control's value as the view last rendered it, and the native edits sent since.
///
/// Every edit is sent with the sequence number of its event. A rendered tree carries
/// the sequence of the last event drained to the view before it was rendered: edits up
/// to it have been seen, and the rendered value is the view's answer to them (taken,
/// refused or rewritten). Edits after it haven't, so the rendered value is older than
/// the control's and the control keeps its own.
pub struct ControlledBinding<T> {
    pub event: Option<String>,
    confirmed_value: T,
    /// Values sent with their event sequence, oldest first.
    pending_values: VecDeque<(T, u64)>,
    /// The value of the last tree, and whether an edit was sent that no other value has
    /// answered since (`reconcile_unless_repeated`).
    rendered_value: T,
    unanswered: bool,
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
            unanswered: false,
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
        while self
            .pending_values
            .front()
            .is_some_and(|(_value, sequence)| *sequence <= acknowledged)
        {
            self.pending_values.pop_front();
        }
        if !self.pending_values.is_empty() {
            return false;
        }
        self.confirmed_value = value.clone();
        true
    }

    /// `reconcile` for a control whose view need not answer: rendering the value it rendered
    /// before says nothing about the edits since, and the control keeps them. Any other value is
    /// the view's answer, once it has seen them all.
    pub fn reconcile_unless_repeated(&mut self, value: &T, acknowledged: u64) -> bool {
        let repeated = self.rendered_value == *value;
        self.rendered_value = value.clone();
        let reported = self.reported().clone();
        if !self.reconcile(value, acknowledged) {
            return false;
        }
        if repeated && self.unanswered {
            // What the view was last told of, though it doesn't show it.
            self.confirmed_value = reported;
            return false;
        }
        self.unanswered = false;
        true
    }
}

pub type SharedBinding<T> = Arc<Mutex<ControlledBinding<T>>>;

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
