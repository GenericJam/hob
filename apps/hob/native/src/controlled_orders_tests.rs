//! What a text field promises, over the orders in which a user, a view and the screen can act:
//! every short one, and long ones at random. The model knows what the view meant by a value. The
//! field only sees the values.

use super::ControlledBinding;
use std::collections::VecDeque;

/// What the same value again says about the edits since.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Repeated {
    /// `ControlledBinding::reconcile`, for `UI.input`.
    Refuses,
    /// `ControlledBinding::reconcile_unless_repeated`, for `<text_input>`.
    MeansNothing,
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Step {
    /// The user types a letter, or takes the last one back.
    Type,
    Erase,
    /// The view handles the oldest edit it hasn't seen: takes it, leaves its value alone, or
    /// makes something else of it.
    Follow,
    Ignore,
    Answer,
    /// The view gives a new value, or none, for a reason of its own.
    Set,
    Clear,
    /// The view renders a tree, in place of one that hasn't been drawn yet.
    Render,
    /// The newest tree is drawn. It may have been drawn before.
    Draw,
}

const STEPS: [Step; 9] = [
    Step::Type,
    Step::Erase,
    Step::Follow,
    Step::Ignore,
    Step::Answer,
    Step::Set,
    Step::Clear,
    Step::Render,
    Step::Draw,
];

/// Where the view has its value from.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Origin {
    /// The edit with this number.
    Edit(u64),
    Itself,
}

#[derive(Clone, Debug)]
struct Tree {
    value: String,
    origin: Origin,
    seen: u64,
    newest_seen: Option<String>,
}

#[derive(Clone)]
struct Model {
    rule: Repeated,
    binding: ControlledBinding<String>,
    text: String,
    sent: u64,
    unseen: VecDeque<String>,
    view: Tree,
    rendered: Tree,
    drawn: String,
    /// The newest edit that the field has shown an answer to.
    answered: u64,
    /// The value drawn last is news from the view, and the field hasn't shown it yet.
    owed: bool,
    /// The view's present value, if no other value was ever like it, has been in the field.
    shown: bool,
    names: u32,
}

impl Model {
    fn new(rule: Repeated) -> Self {
        let view = Tree {
            value: String::new(),
            origin: Origin::Itself,
            seen: 0,
            newest_seen: None,
        };
        Self {
            rule,
            binding: ControlledBinding::new(Some("change".into()), String::new()),
            text: String::new(),
            sent: 0,
            unseen: VecDeque::new(),
            rendered: view.clone(),
            view,
            drawn: String::new(),
            answered: 0,
            owed: false,
            shown: true,
            names: 0,
        }
    }

    /// A character that nobody has used, so that nothing passes for something else.
    fn name(&mut self, first: char) -> char {
        self.names += 1;
        char::from_u32(first as u32 + self.names).expect("a character")
    }

    /// Does the step. `Ok(false)`: there is nothing to do it with.
    fn step(&mut self, step: Step) -> Result<bool, String> {
        match step {
            Step::Type => {
                let letter = self.name('\u{4e00}');
                self.text.push(letter);
                self.send();
            }
            Step::Erase => {
                if self.text.pop().is_none() {
                    return Ok(false);
                }
                self.send();
            }
            Step::Follow | Step::Ignore | Step::Answer => {
                let Some(edit) = self.unseen.pop_front() else {
                    return Ok(false);
                };
                self.view.seen += 1;
                self.view.newest_seen = Some(edit.clone());
                match step {
                    Step::Follow => {
                        self.view.value = edit;
                        self.view.origin = Origin::Edit(self.view.seen);
                        self.shown = true;
                    }
                    Step::Answer => self.set(),
                    _ignore => {}
                }
            }
            Step::Set => self.set(),
            Step::Clear => {
                if self.view.value.is_empty() {
                    return Ok(false);
                }
                self.view.value.clear();
                self.view.origin = Origin::Itself;
                // It may look like another empty value: `owed` says what is promised.
                self.shown = true;
            }
            Step::Render => self.rendered = self.view.clone(),
            Step::Draw => self.draw()?,
        }
        if *self.binding.reported() != self.text {
            return Err(format!(
                "the field shows {:?} and takes {:?} for what the view was told",
                self.text,
                self.binding.reported()
            ));
        }
        Ok(true)
    }

    fn send(&mut self) {
        self.sent += 1;
        self.binding.push_pending(self.text.clone(), self.sent);
        self.unseen.push_back(self.text.clone());
    }

    fn set(&mut self) {
        self.view.value = self.name('\u{ac00}').to_string();
        self.view.origin = Origin::Itself;
        self.shown = false;
    }

    fn draw(&mut self) -> Result<(), String> {
        let tree = self.rendered.clone();
        if tree.value != self.drawn {
            // A view that follows an edit and has seen a later one has made its choice too.
            let follows = tree.origin == Origin::Edit(tree.seen);
            // Giving what the user has typed can't be told from following it, until the field has
            // shown an answer to it.
            let looks_like_it =
                tree.seen > self.answered && tree.newest_seen.as_ref() == Some(&tree.value);
            self.owed = !follows && !looks_like_it;
            self.drawn = tree.value.clone();
        }

        let before = self.text.clone();
        let applies = match self.rule {
            Repeated::Refuses => self.binding.reconcile(&tree.value, tree.seen),
            Repeated::MeansNothing => self
                .binding
                .reconcile_unless_repeated(&tree.value, tree.seen),
        };
        if applies {
            self.text = tree.value.clone();
            self.answered = tree.seen;
        }
        if self.text != before {
            if tree.seen < self.sent {
                return Err(format!("{before:?} undone by a tree that hadn't seen it"));
            }
            if self.rule == Repeated::MeansNothing && !self.owed {
                return Err(format!(
                    "{before:?} became {:?}, which is no news",
                    self.text
                ));
            }
        }
        if self.text == tree.value {
            self.owed = false;
        }
        if self.text == self.view.value {
            self.shown = true;
        }
        Ok(())
    }

    /// Everything comes to rest: the view sees the last edits and says no more, and is drawn.
    fn rest(mut self) -> Result<(), String> {
        while self.step(Step::Ignore)? {}
        self.step(Step::Render)?;
        self.step(Step::Draw)?;
        let resting = self.text.clone();
        self.step(Step::Draw)?;

        let value = &self.view.value;
        if self.text != resting {
            return Err(format!("{resting:?} changed when it was drawn again"));
        }
        if !self.shown || self.owed {
            return Err(format!("{value:?} is new and was never shown"));
        }
        let must_agree =
            self.rule == Repeated::Refuses || self.view.origin == Origin::Edit(self.sent);
        if must_agree && self.text != *value {
            return Err(format!("the view has {value:?}, the field {:?}", self.text));
        }
        Ok(())
    }
}

/// Every order of up to `left` more steps.
fn every_order(model: &Model, left: usize, taken: &mut Vec<Step>) -> Result<(), String> {
    for step in STEPS {
        let mut next = model.clone();
        taken.push(step);
        let done = next.step(step).and_then(|possible| {
            if !possible {
                return Ok(());
            }
            next.clone().rest()?;
            if left > 1 {
                every_order(&next, left - 1, taken)?;
            }
            Ok(())
        });
        done?;
        taken.pop();
    }
    Ok(())
}

fn check_every_order(rule: Repeated, longest: usize) {
    // Shorter ones first: what fails is as short as it can be.
    for length in 1..=longest {
        let mut taken = Vec::new();
        if let Err(problem) = every_order(&Model::new(rule), length, &mut taken) {
            panic!("{problem}, after {taken:?} ({rule:?})");
        }
    }
}

fn problem_after(rule: Repeated, steps: &[Step]) -> Option<String> {
    let mut model = Model::new(rule);
    steps
        .iter()
        .try_for_each(|step| model.step(*step).map(|_possible| ()))
        .and_then(|()| model.rest())
        .err()
}

fn check_long_orders(rule: Repeated) {
    // xorshift64: the same orders in every run.
    let mut random = 0x9e37_79b9_7f4a_7c15_u64;
    for _order in 0..5_000 {
        let mut steps: Vec<Step> = (0..60)
            .map(|_step| {
                random ^= random << 13;
                random ^= random >> 7;
                random ^= random << 17;
                STEPS[(random % STEPS.len() as u64) as usize]
            })
            .collect();
        let Some(mut problem) = problem_after(rule, &steps) else {
            continue;
        };
        // Leaves out what it fails without.
        let mut at = 0;
        while at < steps.len() {
            let mut fewer = steps.clone();
            fewer.remove(at);
            match problem_after(rule, &fewer) {
                Some(still) => (steps, problem, at) = (fewer, still, 0),
                None => at += 1,
            }
        }
        panic!("{problem}, after {steps:?} ({rule:?})");
    }
}

#[test]
fn a_field_keeps_its_promises_in_every_short_order_when_the_same_value_means_nothing() {
    check_every_order(Repeated::MeansNothing, 7);
}

#[test]
fn a_field_keeps_its_promises_in_every_short_order_when_the_same_value_refuses() {
    check_every_order(Repeated::Refuses, 7);
}

#[test]
fn a_field_keeps_its_promises_in_long_orders() {
    check_long_orders(Repeated::MeansNothing);
    check_long_orders(Repeated::Refuses);
}
