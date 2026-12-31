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
}

impl<T> ControlledBinding<T>
where
    T: Clone + PartialEq,
{
    pub fn new(event: Option<String>, value: T) -> Self {
        Self {
            event,
            confirmed_value: value,
            pending_values: VecDeque::new(),
        }
    }

    /// Records an edit sent to the view as the event numbered `sequence`.
    pub fn push_pending(&mut self, value: T, sequence: u64) {
        self.pending_values.push_back((value, sequence));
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
    fn a_value_the_view_sets_wins_once_every_edit_is_seen() {
        let mut binding = ControlledBinding::new(Some("change".into()), 0.0);
        binding.push_pending(1.0, 3);
        assert!(!binding.reconcile(&9.0, 2));
        assert!(binding.reconcile(&9.0, 7));
        assert!(binding.reconcile(&9.0, 7));
    }
}
