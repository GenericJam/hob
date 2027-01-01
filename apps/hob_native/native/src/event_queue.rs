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
//!
//! A window outlives its process. While it waits for the next one, and until that one's first
//! picture is on the screen, nothing the user does gets in: it was meant for a picture that the
//! next process doesn't know. Only a request to close the window always reaches somebody, and a
//! new UI scale the next process as soon as there is one: its first tree may have been read before.
//!
//! An answer, as from a dialog for files, isn't about a picture. It is for the process that asked, from
//! the moment that has the window (`EventQueue::push_answer`).

use crate::event::{superseded, NativeEvent};
use rustler::LocalPid;
use std::sync::{Mutex, MutexGuard, PoisonError};

/// `P` is a process; the tests have their own.
pub(crate) struct EventQueue<P = LocalPid>(Mutex<Queued<P>>);

struct Queued<P> {
    events: Vec<NativeEvent>,
    /// How many events were ever queued: an event's sequence number is the count after it.
    queued: u64,
    /// `queued` as it was at the last drain.
    drained: u64,
    closed: bool,
    /// Whom to tell. Nobody on the old path, where a timer drains the queue.
    reader: Option<Reader<P>>,
    /// The tree generation last drawn, and the one from which on events are heard.
    drawn: u64,
    heard_from: u64,
    /// See `EventQueue::listener`.
    listener: u64,
    /// The process is new, and nothing has been drawn for it yet.
    new_listener: bool,
}

#[derive(Clone, Copy)]
enum Reader<P> {
    /// The window's process, which drains the queue.
    Process(P),
    /// The window has no process. This one keeps it for the next.
    Keeper(P),
}

pub(crate) struct Pushed<P = LocalPid> {
    /// A tree drawn after this many events were drained was drawn after this one.
    pub(crate) sequence: u64,
    /// Whom to tell what.
    pub(crate) tell: Option<(P, Told)>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Told {
    /// The queue was empty and isn't any more.
    Events,
    /// The user asks to close a window that has no process. This isn't in the queue.
    CloseRequest,
}

/// The event comes to nothing: the window has closed, or its next process isn't there yet.
#[derive(Debug, PartialEq)]
pub(crate) struct Unheard;

/// Nobody will drain the queue any more.
#[derive(Debug, PartialEq)]
pub(crate) struct Closed;

/// What `keep` found in the queue.
#[cfg(any(test, feature = "real-gpui"))]
#[derive(Debug, PartialEq)]
pub(crate) struct Kept {
    pub(crate) dropped: usize,
    pub(crate) close_requested: bool,
}

impl<P> Default for EventQueue<P> {
    fn default() -> Self {
        Self::read_by(None)
    }
}

impl<P> EventQueue<P> {
    fn read_by(reader: Option<Reader<P>>) -> Self {
        Self(Mutex::new(Queued {
            events: Vec::new(),
            queued: 0,
            drained: 0,
            closed: false,
            reader,
            drawn: 0,
            heard_from: 0,
            listener: 0,
            new_listener: false,
        }))
    }

    /// The queue of a window whose process is `process`.
    #[cfg(any(test, feature = "real-gpui"))]
    pub(crate) fn of_window(process: P) -> Self {
        Self::read_by(Some(Reader::Process(process)))
    }

    /// Nothing under the lock can panic halfway, so a lock a panic left behind still holds a
    /// good queue. An error here would cost a window its state.
    fn lock(&self) -> MutexGuard<'_, Queued<P>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

#[cfg(feature = "real-gpui")]
fn is_ui_scale(event: &NativeEvent) -> bool {
    matches!(event, NativeEvent::UiScale { .. })
}

#[cfg(not(feature = "real-gpui"))]
fn is_ui_scale(_event: &NativeEvent) -> bool {
    false
}

impl<P: Copy> Queued<P> {
    /// Queues `event`, and says whom that has to be told.
    fn add(&mut self, event: NativeEvent) -> Pushed<P> {
        let first = self.events.is_empty();
        match superseded(&self.events, &event) {
            Some(older) => self.events[older] = event,
            None => self.events.push(event),
        }
        self.queued += 1;
        let tell = match self.reader {
            Some(Reader::Process(process)) if first => Some((process, Told::Events)),
            _ => None,
        };
        Pushed {
            sequence: self.queued,
            tell,
        }
    }
}

impl<P: Copy> EventQueue<P> {
    pub(crate) fn push(&self, event: NativeEvent) -> Result<Pushed<P>, Unheard> {
        let mut queue = self.lock();
        if queue.closed {
            return Err(Unheard);
        }
        if matches!(event, NativeEvent::WindowCloseRequest { .. }) {
            if let Some(Reader::Keeper(keeper)) = queue.reader {
                return Ok(Pushed {
                    sequence: queue.queued,
                    tell: Some((keeper, Told::CloseRequest)),
                });
            }
        } else if queue.drawn < queue.heard_from
            && !(is_ui_scale(&event) && matches!(queue.reader, Some(Reader::Process(_))))
        {
            return Err(Unheard);
        }
        Ok(queue.add(event))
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
}

#[cfg(any(test, feature = "real-gpui"))]
impl<P: Copy + PartialEq> EventQueue<P> {
    /// Queues the answer to something that `asker` asked for, if that still has the window. Another
    /// process doesn't know what was asked.
    pub(crate) fn push_answer(&self, event: NativeEvent, asker: P) -> Result<Pushed<P>, Unheard> {
        let mut queue = self.lock();
        match queue.reader {
            Some(Reader::Process(process)) if process == asker && !queue.closed => {
                Ok(queue.add(event))
            }
            _ => Err(Unheard),
        }
    }
}

#[cfg(any(test, feature = "real-gpui"))]
impl<P: Copy> EventQueue<P> {
    /// The sequence number of the last event drained.
    pub(crate) fn drained(&self) -> u64 {
        self.lock().drained
    }

    /// The window's process is gone, and `keeper` keeps the window for the next one. What still
    /// waits is dropped, and counts as drained: no later tree has to wait for it.
    pub(crate) fn keep(&self, keeper: P) -> Result<Kept, Closed> {
        let mut queue = self.lock();
        if queue.closed {
            return Err(Closed);
        }
        queue.reader = Some(Reader::Keeper(keeper));
        queue.heard_from = u64::MAX;
        queue.drained = queue.queued;
        let waiting = std::mem::take(&mut queue.events);
        let requests = waiting
            .iter()
            .filter(|event| matches!(event, NativeEvent::WindowCloseRequest { .. }))
            .count();
        Ok(Kept {
            dropped: waiting.len() - requests,
            close_requested: requests > 0,
        })
    }

    /// `process` has the window now. It hears of what the user does from the moment its first
    /// tree, of `generation`, is drawn.
    pub(crate) fn take_over(&self, process: P, generation: u64) -> Result<(), Closed> {
        let mut queue = self.lock();
        if queue.closed {
            return Err(Closed);
        }
        queue.reader = Some(Reader::Process(process));
        queue.heard_from = generation;
        queue.new_listener = true;
        Ok(())
    }

    /// The window is being drawn from its tree of `generation`: from now on that is what the user
    /// sees and acts on.
    pub(crate) fn drawn(&self, generation: u64) {
        let mut queue = self.lock();
        queue.drawn = generation;
        if queue.new_listener && generation >= queue.heard_from {
            queue.new_listener = false;
            queue.listener += 1;
        }
    }

    /// Another number once a new process hears of what is drawn: it knows nothing of what the one
    /// before was told. See `Reported`.
    pub(crate) fn listener(&self) -> u64 {
        self.lock().listener
    }

    /// Ends the queue: how many events nobody will see, and the process that has to be told, if
    /// there is one. `Closed` if it had ended already.
    pub(crate) fn close(&self) -> Result<(usize, Option<P>), Closed> {
        let mut queue = self.lock();
        if std::mem::replace(&mut queue.closed, true) {
            return Err(Closed);
        }
        let process = match queue.reader {
            Some(Reader::Process(process)) => Some(process),
            _ => None,
        };
        Ok((std::mem::take(&mut queue.events).len(), process))
    }

    pub(crate) fn is_closed(&self) -> bool {
        self.lock().closed
    }

    #[cfg(test)]
    pub(crate) fn waiting(&self) -> Vec<NativeEvent> {
        self.lock().events.clone()
    }
}

/// What was last told of something that is told only when it changes, such as where an element is,
/// and as which event: another one is about something else to the app.
#[cfg(feature = "real-gpui")]
#[derive(Clone, Debug)]
pub(crate) struct Reported<T>(Option<(u64, String, T)>);

#[cfg(feature = "real-gpui")]
impl<T> Default for Reported<T> {
    fn default() -> Self {
        Self(None)
    }
}

#[cfg(feature = "real-gpui")]
impl<T: PartialEq> Reported<T> {
    /// Whether `value` is news to `listener` (`EventQueue::listener`), which is told it then as
    /// `event`.
    pub(crate) fn is_news(&mut self, listener: u64, event: &str, value: T) -> bool {
        if self.knows(listener, event, &value) {
            return false;
        }
        self.0 = Some((listener, event.to_string(), value));
        true
    }

    pub(crate) fn knows(&self, listener: u64, event: &str, value: &T) -> bool {
        self.0
            .as_ref()
            .is_some_and(|(told, name, last)| *told == listener && name == event && last == value)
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

    /// The processes of these tests are names.
    type Queue = EventQueue<&'static str>;

    #[test]
    fn a_closed_queue_takes_nothing_and_says_how_much_was_left() {
        let queue = Queue::of_window("window");
        queue.push(edit(1)).ok().unwrap();
        queue.push(edit(2)).ok().unwrap();
        assert_eq!(queue.close(), Ok((2, Some("window"))));
        assert!(queue.push(edit(3)).is_err());
        assert!(matches!(queue.drain(), Err(Closed)));
        assert_eq!(queue.keep("windows"), Err(Closed));
        assert_eq!(queue.close(), Err(Closed));
    }

    #[test]
    fn a_window_without_a_process_can_be_asked_to_close_and_nothing_else() {
        let ask = || NativeEvent::WindowCloseRequest { window_id: 1 };
        let tell = |queue: &Queue, event| queue.push(event).ok().and_then(|pushed| pushed.tell);

        let queue = Queue::of_window("first");
        queue.push(edit(1)).ok().unwrap();
        queue.push(ask()).ok().unwrap();
        let kept = Kept {
            dropped: 1,
            close_requested: true,
        };
        assert_eq!(queue.keep("windows"), Ok(kept));
        assert_eq!(tell(&queue, ask()), Some(("windows", Told::CloseRequest)));
        assert!(queue.push(edit(2)).is_err());

        // The next process is there, and its picture isn't.
        queue.take_over("second", 7).unwrap();
        queue.drawn(6);
        assert!(queue.push(edit(3)).is_err());
        assert_eq!(tell(&queue, ask()), Some(("second", Told::Events)));
        assert_eq!(queue.drain().unwrap().len(), 1);

        queue.drawn(7);
        assert_eq!(tell(&queue, edit(4)), Some(("second", Told::Events)));
    }

    #[cfg(feature = "real-gpui")]
    #[test]
    fn a_new_scale_reaches_a_process_whose_first_picture_isnt_there_yet() {
        let scale = |scale| NativeEvent::UiScale {
            window_id: 1,
            scale,
        };
        let queue = Queue::of_window("first");
        queue.keep("windows").unwrap();
        // The next process's tree will be read at this one.
        assert!(queue.push(scale(1.5)).is_err());

        queue.take_over("second", 7).unwrap();
        let pushed = queue.push(scale(2.0)).ok().unwrap();
        assert_eq!(pushed.tell, Some(("second", Told::Events)));
        queue.push(scale(3.0)).ok().unwrap();
        let events = queue.drain().unwrap();
        assert!(matches!(
            events[..],
            [NativeEvent::UiScale { scale: 3.0, .. }]
        ));
    }

    #[test]
    fn an_answer_is_for_who_asked_from_the_moment_that_has_the_window() {
        let tell = |queue: &Queue, asker| {
            let pushed = queue.push_answer(edit(1), asker);
            pushed.ok().map(|pushed| pushed.tell)
        };
        let heard = |process| Some(Some((process, Told::Events)));

        let queue = Queue::of_window("first");
        assert_eq!(tell(&queue, "first"), heard("first"));
        queue.keep("windows").unwrap();
        assert_eq!(tell(&queue, "first"), None);
        assert_eq!(tell(&queue, "windows"), None);

        // Nothing is drawn for it yet: a click isn't heard, an answer is.
        queue.take_over("second", 7).unwrap();
        assert_eq!(tell(&queue, "first"), None);
        assert!(queue.push(edit(2)).is_err());
        assert_eq!(tell(&queue, "second"), heard("second"));
        assert_eq!(tell(&queue, "second"), Some(None));
        assert_eq!(queue.drain().unwrap().len(), 2);

        queue.close().unwrap();
        assert_eq!(tell(&queue, "second"), None);
    }

    #[test]
    fn a_new_process_is_a_new_listener_from_its_first_picture_on() {
        let queue = Queue::of_window("first");
        queue.drawn(6);
        let first = queue.listener();
        queue.keep("windows").unwrap();
        // Its tree may be drawn before it has the window. What that told nobody heard.
        queue.drawn(7);
        assert_eq!(queue.listener(), first);
        queue.take_over("second", 7).unwrap();
        assert_eq!(queue.listener(), first);

        queue.drawn(7);
        let second = queue.listener();
        assert_ne!(second, first);
        queue.drawn(7);
        queue.drawn(8);
        assert_eq!(queue.listener(), second);
    }

    #[cfg(feature = "real-gpui")]
    #[test]
    fn a_report_is_news_once_for_each_listener_and_event() {
        let mut reported = Reported::default();
        assert!(reported.is_news(0, "a", "here"));
        assert!(!reported.is_news(0, "a", "here"));
        assert!(reported.is_news(1, "a", "here"));
        assert!(!reported.is_news(1, "a", "here"));
        assert!(reported.is_news(1, "a", "there"));
        assert!(reported.is_news(1, "b", "there"));
        assert!(!reported.is_news(1, "b", "there"));
    }

    proptest! {
        /// `true` queues an event, `false` drains.
        #[test]
        fn every_event_comes_out_once_in_order_and_is_told_of(
            steps in prop::collection::vec(any::<bool>(), 0..200),
        ) {
            let queue = Queue::of_window("window");
            let (mut pushed, mut seen, mut told) = (0, Vec::new(), false);

            for push in steps {
                if push {
                    pushed += 1;
                    let result = queue.push(edit(pushed)).ok().unwrap();
                    prop_assert_eq!(result.sequence, pushed);
                    // One notice for each time there is something to drain, not one more.
                    prop_assert!(!(result.tell.is_some() && told));
                    told |= result.tell.is_some();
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
        let queue = Arc::new(Queue::of_window("window"));
        let (notice, notices) = mpsc::channel();

        let writer = std::thread::spawn({
            let queue = queue.clone();
            move || {
                for event in 1..=EVENTS {
                    if queue.push(edit(event)).ok().unwrap().tell.is_some() {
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
        /// The process dies, and with it all it took. The window waits for the next one.
        Die,
        /// The next process sends its first tree, of the text the app kept somewhere.
        Restart,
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

    fn step_with_deaths() -> impl Strategy<Value = Step> {
        prop_oneof![
            12 => step(),
            1 => Just(Step::Die),
            2 => Just(Step::Restart),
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
        queue: Queue,
        binding: ControlledBinding<String>,
        shown: String,
        taken: std::collections::VecDeque<String>,
        text: String,
        tree: Tree,
        answer: fn(&str) -> String,
        alive: bool,
        edits: Edits,
    }

    #[derive(Clone, Default)]
    struct Tree {
        value: String,
        drained: u64,
        generation: u64,
    }

    /// What became of the edits.
    #[derive(Debug, Default)]
    struct Edits {
        typed: usize,
        dropped: usize,
        lost_with_a_process: usize,
        handled: usize,
    }

    impl Typing {
        fn new(answer: fn(&str) -> String) -> Self {
            Self {
                queue: Queue::of_window("process"),
                binding: ControlledBinding::new(Some("text".into()), String::new()),
                shown: String::new(),
                taken: Default::default(),
                text: String::new(),
                tree: Tree::default(),
                answer,
                alive: true,
                edits: Edits::default(),
            }
        }

        fn send_tree(&mut self) -> u64 {
            let generation = self.tree.generation + 1;
            self.tree = Tree {
                value: self.text.clone(),
                drained: self.queue.drained(),
                generation,
            };
            generation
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
                    self.edits.typed += 1;
                    match self.queue.push(event) {
                        Ok(pushed) => self
                            .binding
                            .push_pending(self.shown.clone(), pushed.sequence),
                        Err(Unheard) => self.edits.dropped += 1,
                    }
                }
                Step::Drain if self.alive && self.taken.is_empty() => {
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
                        self.edits.handled += 1;
                    }
                }
                Step::Render if self.alive && self.taken.is_empty() => {
                    self.send_tree();
                }
                Step::Draw => {
                    self.queue.drawn(self.tree.generation);
                    if self.binding.reconcile(&self.tree.value, self.tree.drained) {
                        self.shown.clone_from(&self.tree.value);
                    }
                }
                Step::Die if self.alive => {
                    self.alive = false;
                    self.edits.lost_with_a_process += self.taken.len();
                    self.taken.clear();
                    self.edits.dropped += self.queue.keep("windows").unwrap().dropped;
                }
                Step::Restart if !self.alive => {
                    self.alive = true;
                    let generation = self.send_tree();
                    self.queue.take_over("process", generation).unwrap();
                }
                Step::Drain | Step::Render | Step::Die | Step::Restart => {}
            }
        }

        fn settle(&mut self) {
            self.step(Step::Restart);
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

        /// Whatever the user does, and whenever the process dies: a field shows what the app has
        /// once both have settled, and right after the first picture of a new process. Every edit
        /// was handled, or it is known what became of it.
        #[test]
        fn a_new_process_never_gets_the_text_of_the_one_before(
            steps in prop::collection::vec(step_with_deaths(), 0..160),
        ) {
            let mut typing = Typing::new(str::to_string);
            let mut first_tree = None;
            for step in steps {
                let restarts = matches!(step, Step::Restart) && !typing.alive;
                typing.step(step);
                match step {
                    _ if restarts => first_tree = Some(typing.tree.clone()),
                    Step::Die => first_tree = None,
                    Step::Draw => if let Some(tree) = first_tree.take() {
                        prop_assert_eq!(&typing.shown, &tree.value);
                    },
                    // Nothing typed before that picture is on the screen gets to the process.
                    Step::Drain if first_tree.is_some() => {
                        prop_assert!(typing.taken.is_empty());
                    }
                    _ => {}
                }
            }
            typing.settle();
            prop_assert_eq!(&typing.shown, &typing.text);
            let Edits { typed, dropped, lost_with_a_process, handled } = typing.edits;
            prop_assert_eq!(typed, dropped + lost_with_a_process + handled);
        }
    }
}
