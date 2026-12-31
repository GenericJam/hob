//! The queue between the thread that draws and the process that handles its events, and the
//! count that says which events a tree was drawn after.
//!
//! The old path (`Hob.Runtime`) has one for all its windows, which a timer drains. A window
//! with a process of its own (`crate::window_process`) has one to itself, and its process is
//! told when it stops being empty. For that, queueing an event and seeing that the queue was
//! empty is one step under the lock, and so is draining and counting: an event that arrives
//! during a drain is either in it or causes the next notice.
//!
//! It has no limit. A click or an edit can't be left out, so a limit could only stop the user
//! from typing. Moves are merged (`event::superseded`), and what is left comes no faster than
//! a person's hands.

use crate::event::{superseded, NativeEvent};
use std::sync::{Mutex, MutexGuard, PoisonError};

#[derive(Default)]
pub(crate) struct EventQueue(Mutex<Queued>);

#[derive(Default)]
struct Queued {
    events: Vec<NativeEvent>,
    /// How many events were ever queued: an event's sequence number is the count after it.
    queued: u64,
    /// `queued` as it was at the last drain.
    drained: u64,
    closed: bool,
}

#[derive(Debug, PartialEq)]
pub(crate) struct Pushed {
    /// A tree drawn after this many events were drained was drawn after this one.
    pub(crate) sequence: u64,
    /// The queue was empty: whoever drains it has to be told.
    pub(crate) first: bool,
}

/// Nobody will drain the queue any more.
#[derive(Debug, PartialEq)]
pub(crate) struct Closed;

impl EventQueue {
    pub(crate) fn push(&self, event: NativeEvent) -> Result<Pushed, Closed> {
        let mut queue = self.lock();
        if queue.closed {
            return Err(Closed);
        }
        let first = queue.events.is_empty();
        match superseded(&queue.events, &event) {
            Some(older) => queue.events[older] = event,
            None => queue.events.push(event),
        }
        queue.queued += 1;
        Ok(Pushed {
            sequence: queue.queued,
            first,
        })
    }

    /// Takes every event, oldest first.
    pub(crate) fn drain(&self) -> Result<Vec<NativeEvent>, Closed> {
        let mut queue = self.lock();
        if queue.closed {
            return Err(Closed);
        }
        queue.drained = queue.queued;
        Ok(std::mem::take(&mut queue.events))
    }

    /// The sequence number of the last event drained.
    #[cfg(any(test, feature = "real-gpui"))]
    pub(crate) fn drained(&self) -> u64 {
        self.lock().drained
    }

    /// Ends the queue: how many events nobody will see, or `Closed` if it had ended already.
    #[cfg(any(test, feature = "real-gpui"))]
    pub(crate) fn close(&self) -> Result<usize, Closed> {
        let mut queue = self.lock();
        if std::mem::replace(&mut queue.closed, true) {
            return Err(Closed);
        }
        Ok(std::mem::take(&mut queue.events).len())
    }

    #[cfg(any(test, feature = "real-gpui"))]
    pub(crate) fn is_closed(&self) -> bool {
        self.lock().closed
    }

    /// Nothing under the lock can panic halfway, so a lock a panic left behind still holds a
    /// good queue. An error here would cost a window its state.
    fn lock(&self) -> MutexGuard<'_, Queued> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    #[cfg(test)]
    pub(crate) fn waiting(&self) -> Vec<NativeEvent> {
        self.lock().events.clone()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use hob_core::controlled::ControlledBinding;
    use proptest::prelude::*;
    use std::sync::{mpsc, Arc};

    fn edit(number: u64) -> NativeEvent {
        NativeEvent::Command {
            window_id: 1,
            event: number.to_string(),
            repeat: false,
        }
    }

    fn number(event: &NativeEvent) -> u64 {
        match event {
            NativeEvent::Command { event, .. } => event.parse().expect("a number"),
            other => panic!("not an event of this test: {other:?}"),
        }
    }

    #[test]
    fn a_closed_queue_takes_nothing_and_says_how_much_was_left() {
        let queue = EventQueue::default();
        queue.push(edit(1)).unwrap();
        queue.push(edit(2)).unwrap();
        assert_eq!(queue.close(), Ok(2));
        assert_eq!(queue.push(edit(3)), Err(Closed));
        assert!(matches!(queue.drain(), Err(Closed)));
        assert_eq!(queue.close(), Err(Closed));
    }

    proptest! {
        /// `true` queues an event, `false` drains.
        #[test]
        fn every_event_comes_out_once_in_order_and_is_told_of(
            steps in prop::collection::vec(any::<bool>(), 0..200),
        ) {
            let queue = EventQueue::default();
            let (mut pushed, mut seen, mut told) = (0, Vec::new(), false);

            for push in steps {
                if push {
                    pushed += 1;
                    let result = queue.push(edit(pushed)).unwrap();
                    prop_assert_eq!(result.sequence, pushed);
                    // One notice for each time there is something to drain, not one more.
                    prop_assert!(!(result.first && told));
                    told |= result.first;
                } else {
                    seen.extend(queue.drain().unwrap().iter().map(number));
                    prop_assert_eq!(queue.drained(), pushed);
                    told = false;
                }
                prop_assert_eq!(told, seen.len() as u64 != pushed);
            }
            seen.extend(queue.drain().unwrap().iter().map(number));
            prop_assert_eq!(seen, (1..=pushed).collect::<Vec<_>>());
        }
    }

    /// Two real threads: one queues, the other sleeps until it is told. A notice that is missed
    /// leaves it asleep, and the test fails when the wait runs out.
    #[test]
    fn a_reader_that_only_wakes_when_told_misses_nothing() {
        const EVENTS: u64 = 200_000;
        let queue = Arc::new(EventQueue::default());
        let (notice, notices) = mpsc::channel();

        let writer = std::thread::spawn({
            let queue = queue.clone();
            move || {
                for event in 1..=EVENTS {
                    if queue.push(edit(event)).unwrap().first {
                        notice.send(()).unwrap();
                    }
                }
            }
        });

        let mut seen = 0;
        while seen < EVENTS {
            notices
                .recv_timeout(std::time::Duration::from_secs(20))
                .expect("the queue has events and nobody was told");
            for event in queue.drain().unwrap() {
                seen += 1;
                assert_eq!(number(&event), seen);
            }
            // The count and the events are one step: a tree drawn now has seen exactly these.
            assert_eq!(queue.drained(), seen);
        }
        writer.join().unwrap();
    }

    /// A step of the user, of the window's process, or of the thread that draws.
    #[derive(Clone, Copy, Debug)]
    enum Step {
        /// The user types this character at the end.
        Type(char),
        /// The user takes the last character away, so the same text can come twice.
        Erase,
        /// The process takes the waiting events.
        Drain,
        /// It handles the oldest event it took. An app may take its time over each.
        Handle,
        /// It sends a tree: only once it has handled all it took.
        Render,
        /// The newest tree sent is drawn. A frame that nothing asked for draws it again.
        Draw,
    }

    fn step() -> impl Strategy<Value = Step> {
        prop_oneof![
            3 => prop::sample::select(vec!['a', 'b', '1', '2']).prop_map(Step::Type),
            1 => Just(Step::Erase),
            1 => Just(Step::Drain),
            2 => Just(Step::Handle),
            1 => Just(Step::Render),
            2 => Just(Step::Draw),
        ]
    }

    fn edit_text(text: &mut String, step: Step) {
        match step {
            Step::Type(character) => text.push(character),
            Step::Erase => drop(text.pop()),
            _ => {}
        }
    }

    /// A controlled text field, its window's queue, and an app that takes an edit through
    /// `answer`: what `Hob.Window.Server`, this queue and `ControlledBinding` do together.
    struct Typing {
        queue: EventQueue,
        binding: ControlledBinding<String>,
        shown: String,
        taken: std::collections::VecDeque<String>,
        text: String,
        tree: (String, u64),
        answer: fn(&str) -> String,
    }

    impl Typing {
        fn new(answer: fn(&str) -> String) -> Self {
            Self {
                queue: EventQueue::default(),
                binding: ControlledBinding::new(Some("text".into()), String::new()),
                shown: String::new(),
                taken: Default::default(),
                text: String::new(),
                tree: (String::new(), 0),
                answer,
            }
        }

        fn step(&mut self, step: Step) {
            match step {
                Step::Type(_) | Step::Erase => {
                    edit_text(&mut self.shown, step);
                    let event = NativeEvent::Command {
                        window_id: 1,
                        event: self.shown.clone(),
                        repeat: false,
                    };
                    let sequence = self.queue.push(event).unwrap().sequence;
                    self.binding.push_pending(self.shown.clone(), sequence);
                }
                Step::Drain if self.taken.is_empty() => {
                    let events = self.queue.drain().unwrap();
                    self.taken
                        .extend(events.into_iter().map(|event| match event {
                            NativeEvent::Command { event, .. } => event,
                            other => panic!("not an event of this test: {other:?}"),
                        }));
                }
                Step::Handle => {
                    if let Some(value) = self.taken.pop_front() {
                        self.text = (self.answer)(&value);
                    }
                }
                Step::Render if self.taken.is_empty() => {
                    self.tree = (self.text.clone(), self.queue.drained());
                }
                Step::Draw => {
                    let (value, drained) = &self.tree;
                    if self.binding.reconcile(value, *drained) {
                        self.shown.clone_from(value);
                    }
                }
                Step::Drain | Step::Render => {}
            }
        }

        fn settle(&mut self) {
            while !self.queue.waiting().is_empty() || !self.taken.is_empty() {
                self.step(Step::Drain);
                self.step(Step::Handle);
            }
            self.step(Step::Render);
            self.step(Step::Draw);
        }
    }

    proptest! {
        #![proptest_config(ProptestConfig::with_cases(2_000))]

        #[test]
        fn a_field_always_shows_what_was_typed(
            steps in prop::collection::vec(step(), 0..120),
        ) {
            let mut typing = Typing::new(str::to_string);
            let mut typed = String::new();
            for step in steps {
                edit_text(&mut typed, step);
                typing.step(step);
                prop_assert_eq!(&typing.shown, &typed);
            }
            typing.settle();
            prop_assert_eq!(&typing.text, &typed);
            prop_assert_eq!(&typing.shown, &typed);
        }

        #[test]
        fn a_field_ends_with_what_the_app_made_of_it(
            steps in prop::collection::vec(step(), 0..120),
        ) {
            // No digits, and in capitals.
            let mut typing = Typing::new(|value| {
                value.chars().filter(|c| c.is_alphabetic()).collect::<String>().to_uppercase()
            });
            for step in steps {
                typing.step(step);
            }
            typing.settle();
            prop_assert_eq!(&typing.shown, &typing.text);
            prop_assert!(typing.text.chars().all(|c| matches!(c, 'A' | 'B')));
        }
    }
}
