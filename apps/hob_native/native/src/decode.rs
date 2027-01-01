//! Element-tree decoding off the BEAM scheduler stack.
//!
//! The schema decoder recurses once per nesting level with large style frames,
//! and dirty IO scheduler stacks are far smaller than the stacks Rust threads
//! get. A tree deeper than the renderer can lay out is rejected up front with
//! `{:error, "native_tree_too_deep"}`; accepted trees are copied into an owned
//! environment and decoded on a worker thread with an explicit stack size, so
//! no process-bound `Env` or `Term` crosses threads.

use crate::{decode_element_node, ui_scale, ElementNode};
use rustler::env::SavedTerm;
use rustler::{Encoder, Env, NifResult, OwnedEnv, Term};

/// Deepest element nesting accepted from Elixir. The UI thread renders the
/// decoded tree recursively too, so this bounds layout/paint recursion as well.
pub(crate) const MAX_TREE_DEPTH: usize = 220;

/// The stack of every thread that decodes or renders element trees: room for a
/// tree `MAX_TREE_DEPTH` deep with a wide margin. The default 2 MiB of a spawned
/// Rust thread overflows near 120 levels. Measured on macOS (release, 8 MiB): plain
/// divs overflow at ~445 levels, frost/edge_fade components at ~580; the limit is about
/// half the smallest. On Linux plain divs at the limit need about 3.5 MiB. Each part of a tree
/// is drawn in a stack frame of its own for it (`element::apart`). macOS runs gpui on the
/// process's main thread, which has 8 MiB too.
pub(crate) const TREE_STACK_SIZE: usize = 8 * 1024 * 1024;

/// A tree for an app that is light, and another where it has `dark:` classes. They differ in their
/// styles only.
#[derive(Clone, Debug)]
pub(crate) struct Tree {
    pub(crate) light: ElementNode,
    pub(crate) dark: Option<ElementNode>,
}

impl Tree {
    /// The one to draw.
    pub(crate) fn of(&self, dark: bool) -> &ElementNode {
        self.dark
            .as_ref()
            .filter(|_tree| dark)
            .unwrap_or(&self.light)
    }
}

impl From<ElementNode> for Tree {
    fn from(light: ElementNode) -> Self {
        Self { light, dark: None }
    }
}

/// What the styles that are decoded now are for, and whether one had a dark one of its own.
#[derive(Clone, Copy, Default)]
struct Decoding {
    dark: bool,
    found_dark: bool,
}

thread_local! {
    static DECODING: std::cell::Cell<Decoding> = const {
        std::cell::Cell::new(Decoding { dark: false, found_dark: false })
    };
}

/// A tree without `dark:` is decoded once, as ever. With it, once for each mode.
fn decode_modes(tree: Term<'_>) -> NifResult<Tree> {
    DECODING.set(Decoding::default());
    let light = decode_element_node(tree)?;
    let dark = if DECODING.get().found_dark {
        DECODING.set(Decoding {
            dark: true,
            found_dark: true,
        });
        Some(decode_element_node(tree)?)
    } else {
        None
    };
    Ok(Tree { light, dark })
}

/// The entries of a style in the mode that is decoded. Its last one is `dark`, with the whole style
/// for a dark app, if it has `dark:` classes (`Hob.Tailwind`).
pub(crate) fn style_entries<'a>(style: Term<'a>) -> NifResult<Vec<(rustler::Atom, Term<'a>)>> {
    let mut entries = style.decode::<Vec<(rustler::Atom, Term<'a>)>>()?;
    if let Some((_dark, style)) = entries.pop_if(|(key, _value)| *key == crate::atoms::dark()) {
        let decoding = DECODING.get();
        if decoding.dark {
            return style.decode();
        }
        DECODING.set(Decoding {
            found_dark: true,
            ..decoding
        });
    }
    Ok(entries)
}

pub(crate) fn decode_tree(tree: Term<'_>) -> NifResult<Tree> {
    check_depth(tree)?;
    let owned = OwnedEnv::new();
    let saved = owned.save(tree);
    // Template lengths decode at the caller's UI scale (thread-local).
    let scale = ui_scale::decoding_scale();
    let (owned, result) = std::thread::Builder::new()
        .name("hob-decode".into())
        .stack_size(TREE_STACK_SIZE)
        .spawn(move || {
            let result = owned.run(|env| {
                ui_scale::decoding(scale, || decode_modes(saved.load(env)))
                    .map_err(|error| SentError::save(&owned, env, error))
            });
            (owned, result)
        })
        .map_err(|_| rustler::Error::Term(Box::new("native_decode_worker_unavailable")))?
        .join()
        .map_err(|_| rustler::Error::Term(Box::new("native_decode_worker_failed")))?;
    result.map_err(|error| error.into_error(owned))
}

fn check_depth(tree: Term<'_>) -> NifResult<()> {
    let children = crate::atoms::children();
    let mut pending = vec![(tree, 1usize)];
    while let Some((node, depth)) = pending.pop() {
        if depth > MAX_TREE_DEPTH {
            return Err(rustler::Error::Term(Box::new("native_tree_too_deep")));
        }
        if let Ok(nested) = node
            .map_get(children)
            .and_then(|c| c.decode::<Vec<Term<'_>>>())
        {
            pending.extend(nested.into_iter().map(|child| (child, depth + 1)));
        }
    }
    Ok(())
}

/// A decode error moved back from the worker thread; boxed encoders are not
/// `Send`, so error terms travel as terms saved in the worker's owned env.
enum SentError {
    BadArg,
    Atom(&'static str),
    RaiseAtom(&'static str),
    Term(SavedTerm),
    RaiseTerm(SavedTerm),
}

impl SentError {
    fn save(owned: &OwnedEnv, env: Env<'_>, error: rustler::Error) -> Self {
        match error {
            rustler::Error::BadArg => Self::BadArg,
            rustler::Error::Atom(atom) => Self::Atom(atom),
            rustler::Error::RaiseAtom(atom) => Self::RaiseAtom(atom),
            rustler::Error::Term(term) => Self::Term(owned.save(term.encode(env))),
            rustler::Error::RaiseTerm(term) => Self::RaiseTerm(owned.save(term.encode(env))),
        }
    }

    fn into_error(self, owned: OwnedEnv) -> rustler::Error {
        match self {
            Self::BadArg => rustler::Error::BadArg,
            Self::Atom(atom) => rustler::Error::Atom(atom),
            Self::RaiseAtom(atom) => rustler::Error::RaiseAtom(atom),
            Self::Term(saved) => rustler::Error::Term(Box::new(OwnedTerm { owned, saved })),
            Self::RaiseTerm(saved) => {
                rustler::Error::RaiseTerm(Box::new(OwnedTerm { owned, saved }))
            }
        }
    }
}

struct OwnedTerm {
    owned: OwnedEnv,
    saved: SavedTerm,
}

impl Encoder for OwnedTerm {
    fn encode<'a>(&self, env: Env<'a>) -> Term<'a> {
        self.owned.run(|owned| self.saved.load(owned).in_env(env))
    }
}
