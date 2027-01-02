//! Files copied in another program, as a file manager does it, and as one that is broken or means harm.

use crate::{
    atom,
    drag::{took, Source, PIECE},
};
use std::{error::Error, io, process, thread, time::Duration};
use x11rb::{
    connection::Connection,
    protocol::{
        xproto::{
            ChangeWindowAttributesAux, ConnectionExt, EventMask, PropMode, SelectionRequestEvent,
        },
        Event,
    },
    wrapper::ConnectionExt as _,
    CURRENT_TIME,
};

/// The text beside the files.
const TEXT: &[u8] = b"beside them";

/// What a list is sent in.
type Pieces<'a> = Box<dyn Iterator<Item = &'a [u8]> + 'a>;

/// Owns the clipboard, with `list` as a `text/uri-list` and, except for `no-text`, a text. `how`:
///
/// - `at-once`, `in-pieces` (INCR), `no-text`: as file managers do;
/// - `slowly`: in pieces, with pauses of half a second;
/// - `picture`: with a picture too;
/// - `other-type`: in pieces that say they are a text;
/// - `announces-1gb`: says that a gigabyte will come;
/// - `endless`: says that little will come, and sends pieces for ever;
/// - `trickles`: says that little will come, and sends a byte now and then;
/// - `silent`: offers the list and never gives it.
///
/// Prints `ready` once it is the owner. Ends with a line on its input, or when another owns it.
pub fn own(list: &[u8], how: &str) -> Result<(), Box<dyn Error>> {
    let source = Source::idle()?;
    let connection = &source.connection;
    let clipboard = atom(connection, b"CLIPBOARD")?;
    let targets = atom(connection, b"TARGETS")?;
    connection
        .set_selection_owner(source.window, clipboard, CURRENT_TIME)?
        .check()?;
    println!("ready");
    thread::spawn(|| {
        let _line = io::stdin().read_line(&mut String::new());
        process::exit(0);
    });

    let mut sending: Option<(SelectionRequestEvent, Pieces)> = None;
    loop {
        match connection.wait_for_event()? {
            Event::SelectionClear(_) => return Ok(()),
            Event::SelectionRequest(request) if request.target == targets => {
                let png = atom(connection, b"image/png")?;
                let offered: &[u32] = match how {
                    "no-text" => &[targets, source.uri_list],
                    "picture" => &[targets, png, source.uri_list, source.text],
                    _with_text => &[targets, source.uri_list, source.text],
                };
                let (to, property) = (request.requestor, request.property);
                let kind = atom(connection, b"ATOM")?;
                connection
                    .change_property32(PropMode::REPLACE, to, property, kind, offered)?
                    .check()?;
                source.answer(&request, request.time)?;
            }
            Event::SelectionRequest(request) if request.target == source.uri_list => {
                if matches!(how, "at-once" | "no-text" | "picture") {
                    source.give(&request, request.target, list)?;
                    source.answer(&request, request.time)?;
                    continue;
                }
                let (size, pieces): (usize, Pieces) = match how {
                    "in-pieces" | "slowly" | "other-type" => {
                        (list.len(), Box::new(list.chunks(PIECE).chain([&[][..]])))
                    }
                    "announces-1gb" => (1 << 30, Box::new(std::iter::repeat(&b"a"[..]))),
                    "endless" => (1_000, Box::new(std::iter::repeat(&[b'a'; PIECE][..]))),
                    "trickles" => (1_000, Box::new(std::iter::repeat(&b"a"[..]))),
                    "silent" => continue,
                    _other => return Err(io::Error::new(io::ErrorKind::InvalidInput, how).into()),
                };
                let watch = ChangeWindowAttributesAux::new().event_mask(EventMask::PROPERTY_CHANGE);
                connection
                    .change_window_attributes(request.requestor, &watch)?
                    .check()?;
                source.announce(&request, size)?;
                sending = Some((request, pieces));
            }
            Event::SelectionRequest(request)
                if request.target == source.text && how != "no-text" =>
            {
                source.give(&request, request.target, TEXT)?;
                source.answer(&request, request.time)?;
            }
            Event::SelectionRequest(mut request) => {
                request.property = x11rb::NONE;
                source.answer(&request, request.time)?;
            }
            event => {
                let Some((request, pieces)) = &mut sending else {
                    continue;
                };
                if !took(&event, request) {
                    continue;
                }
                match how {
                    "trickles" => thread::sleep(Duration::from_millis(5)),
                    "slowly" => thread::sleep(Duration::from_millis(500)),
                    _at_once => {}
                }
                let kind = if how == "other-type" {
                    source.text
                } else {
                    source.uri_list
                };
                // The window has given up if it is gone.
                match pieces.next() {
                    Some(piece) if source.give(request, kind, piece).is_ok() => {}
                    _ended => sending = None,
                }
            }
        }
    }
}
