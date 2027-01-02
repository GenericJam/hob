mod clipboard;
mod drag;

use std::{
    collections::HashMap,
    env,
    error::Error,
    fs::File,
    io,
    io::Write,
    process,
    sync::{Arc, Mutex},
    thread,
    time::Duration,
};
use x11rb::{
    connection::Connection,
    properties::WmSizeHints,
    protocol::{
        xinput,
        xproto::{
            AtomEnum, ChangeWindowAttributesAux, ClientMessageEvent, ConfigureWindowAux,
            ConnectionExt, CreateWindowAux, EventMask, ImageFormat, PropMode, WindowClass,
            KEY_PRESS_EVENT, KEY_RELEASE_EVENT,
        },
        xtest::ConnectionExt as _,
        Event,
    },
    rust_connection::RustConnection,
    wrapper::ConnectionExt as _,
    CURRENT_TIME,
};
use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value};

fn main() -> Result<(), Box<dyn Error>> {
    let args = env::args().skip(1).collect::<Vec<_>>();

    match args.as_slice() {
        [command, window] if command == "close-window" => close_window(window.parse()?),
        [command, window] if command == "minimum-size" => minimum_size(window.parse()?),
        [command, window, path] if command == "capture-window" => {
            capture_window(window.parse()?, path)
        }
        [command] if command == "window-manager" => window_manager(),
        [command] if command == "stale-window-manager" => stale_window_manager(),
        [command] if command == "clear-window-manager" => clear_window_manager(),
        [command, actions @ ..] if command == "keys" => keys(actions),
        [command, window] if command == "watch-keys" => watch_keys(window.parse()?),
        [command, delay, names @ ..] if command == "tap-keys" => tap_keys(delay.parse()?, names),
        [command, delay] if command == "dark-portal" => dark_portal(delay.parse()?, false),
        [command, delay] if command == "late-portal" => dark_portal(delay.parse()?, true),
        [command] if command == "file-portal" => file_portal(false),
        [command, more] if command == "file-portal" && more == "file-manager" => file_portal(true),
        [command] if command == "screen-reader" => screen_reader(),
        [command, delay] if command == "turning-portal" => turning_portal(delay.parse()?),
        [command] if command == "window-colors" => window_colors(),
        [command, window, x, y, list, how @ ..] if command == "drag-files" => drag::files(
            window.parse()?,
            (x.parse()?, y.parse()?),
            &std::fs::read(list)?,
            how.first().map_or("at-once", String::as_str),
        ),
        [command, list, how] if command == "own-clipboard" => {
            clipboard::own(&std::fs::read(list)?, how)
        }
        _ => Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "usage: hob-e2e-driver close-window WINDOW_ID | minimum-size WINDOW_ID | \
             capture-window WINDOW_ID PATH | window-manager | stale-window-manager | \
             clear-window-manager | keys (down|up KEY)... | watch-keys WINDOW_ID | \
             tap-keys DELAY_MS KEY... | dark-portal DELAY_MS | late-portal DELAY_MS | turning-portal DELAY_MS | window-colors | \
              file-portal [file-manager] | screen-reader | \
             drag-files WINDOW_ID X Y LIST_PATH [HOW] | own-clipboard LIST_PATH HOW",
        )
        .into()),
    }
}

/// The settings of a desktop that is dark, as xdg-desktop-portal gives them. That it is dark it says
/// after `delay` ms, counted from the question or from when the window is there, and it answers one question at a time, so nothing else may be slow here: the
/// app asks for the text size too. Prints `ready` once it can be asked, and as it says that it is dark whether a window
/// 431 pixels wide is `open` by then, or `none`. Stays until it is killed.
fn dark_portal(delay: u64, after_window: bool) -> Result<(), Box<dyn Error>> {
    let _connection = zbus::blocking::connection::Builder::session()?
        .serve_at(
            "/org/freedesktop/portal/desktop",
            DarkSettings {
                delay,
                after_window,
                turns: None,
            },
        )?
        .name("org.freedesktop.portal.Desktop")?
        .build()?;
    println!("ready");
    loop {
        thread::park();
    }
}

/// The same of a desktop that is light when it is asked, and turns dark right after it has said so.
fn turning_portal(delay: u64) -> Result<(), Box<dyn Error>> {
    let (turn, turned) = std::sync::mpsc::channel();
    let connection = zbus::blocking::connection::Builder::session()?
        .serve_at(
            "/org/freedesktop/portal/desktop",
            DarkSettings {
                delay,
                after_window: false,
                turns: Some(std::sync::Mutex::new(turn)),
            },
        )?
        .name("org.freedesktop.portal.Desktop")?
        .build()?;
    println!("ready");
    while turned.recv().is_ok() {
        thread::sleep(Duration::from_millis(50));
        connection.emit_signal(
            None::<&str>,
            "/org/freedesktop/portal/desktop",
            "org.freedesktop.portal.Settings",
            "SettingChanged",
            &(
                "org.freedesktop.appearance",
                "color-scheme",
                zbus::zvariant::Value::from(1_u32),
            ),
        )?;
    }
    Ok(())
}

struct DarkSettings {
    delay: u64,
    /// Count the delay from when the window is there, however long the app takes to start.
    after_window: bool,
    turns: Option<std::sync::Mutex<std::sync::mpsc::Sender<()>>>,
}

#[zbus::interface(name = "org.freedesktop.portal.Settings")]
impl DarkSettings {
    fn read(&self, namespace: &str, key: &str) -> zbus::fdo::Result<zbus::zvariant::OwnedValue> {
        match (namespace, key) {
            // Here every answer is slow, or the app would listen before the change comes.
            (_namespace, key) if self.turns.is_some() => {
                thread::sleep(Duration::from_millis(self.delay));
                if key != "color-scheme" {
                    return Err(zbus::fdo::Error::Failed("no such setting".into()));
                }
                if let Some(Ok(turns)) = self.turns.as_ref().map(std::sync::Mutex::lock) {
                    let _ = turns.send(());
                }
                Ok(0_u32.into())
            }
            ("org.freedesktop.appearance", "color-scheme") => {
                let (connection, screen) = x11rb::connect(None)
                    .map_err(|error| zbus::fdo::Error::Failed(error.to_string()))?;
                let window = || {
                    window_as_wide_as(&connection, screen, 431)
                        .map_err(|error| zbus::fdo::Error::Failed(error.to_string()))
                };
                // An app that waits for the answer shows none, and has it after a minute.
                let mut tries = if self.after_window { 1_200 } else { 0 };
                while tries > 0 && window()?.is_none() {
                    thread::sleep(Duration::from_millis(50));
                    tries -= 1;
                }
                thread::sleep(Duration::from_millis(self.delay));
                let window = window()?;
                println!("{}", if window.is_some() { "open" } else { "none" });
                Ok(1_u32.into())
            }
            _ => Err(zbus::fdo::Error::Failed("no such setting".into())),
        }
    }

    #[zbus(property)]
    fn version(&self) -> u32 {
        2
    }
}

/// Says on the session bus that a screen reader is on, and that the accessibility bus is that same bus.
/// The desktop's own launcher would say it by a setting of the whole desktop. Prints `ready`, and stays
/// until it is killed.
fn screen_reader() -> Result<(), Box<dyn Error>> {
    let address = env::var("DBUS_SESSION_BUS_ADDRESS")?;
    let _connection = zbus::blocking::connection::Builder::session()?
        .serve_at("/org/a11y/bus", AccessibilityBus { address })?
        .serve_at("/org/a11y/bus", ScreenReaderOn)?
        .name("org.a11y.Bus")?
        .build()?;
    println!("ready");
    loop {
        thread::park();
    }
}

struct AccessibilityBus {
    address: String,
}

#[zbus::interface(name = "org.a11y.Bus")]
impl AccessibilityBus {
    fn get_address(&self) -> &str {
        &self.address
    }
}

struct ScreenReaderOn;

#[zbus::interface(name = "org.a11y.Status")]
impl ScreenReaderOn {
    #[zbus(property)]
    fn is_enabled(&self) -> bool {
        true
    }

    #[zbus(property)]
    fn screen_reader_enabled(&self) -> bool {
        true
    }
}

/// The dialogs for files of xdg-desktop-portal, without a dialog. Prints `ready`, and for each that is
/// asked for `ask NUMBER METHOD KEY=VALUE...`, counted from 1. A line `NUMBER CODE URI...` on its input
/// answers one: code 0 is chosen, 1 is cancelled, 2 ended by itself. Ends with its input, or at once
/// with the line `die`.
fn file_portal(with_file_manager: bool) -> Result<(), Box<dyn Error>> {
    let asks = Arc::new(Mutex::new(Vec::new()));
    let portal = FilePortal { asks: asks.clone() };
    let mut builder = zbus::blocking::connection::Builder::session()?
        .serve_at("/org/freedesktop/portal/desktop", portal.clone())?
        .serve_at("/org/freedesktop/portal/desktop", OpensWithPortal(portal))?
        .name("org.freedesktop.portal.Desktop")?;
    if with_file_manager {
        builder = builder
            .serve_at("/org/freedesktop/FileManager1", FileManager)?
            .name("org.freedesktop.FileManager1")?;
    }
    let connection = builder.build()?;
    println!("ready");
    for line in io::stdin().lines() {
        let line = line?;
        if line == "die" {
            return Ok(());
        }
        let mut words = line.split_whitespace();
        let number: usize = words.next().ok_or("no number")?.parse()?;
        let code: u32 = words.next().ok_or("no code")?.parse()?;
        let uris = words.collect::<Vec<_>>();
        let results = HashMap::from([("uris", Value::from(uris))]);
        let (sender, path) = asks.lock().unwrap()[number - 1].clone();
        connection.emit_signal(
            Some(sender.as_str()),
            path.as_str(),
            "org.freedesktop.portal.Request",
            "Response",
            &(code, results),
        )?;
    }
    Ok(())
}

#[derive(Clone)]
struct FilePortal {
    /// Who asked, and the path of the request.
    asks: Arc<Mutex<Vec<(String, String)>>>,
}

impl FilePortal {
    fn ask(
        &self,
        method: &str,
        parent: &str,
        options: &HashMap<String, OwnedValue>,
        header: &zbus::message::Header<'_>,
    ) -> zbus::fdo::Result<OwnedObjectPath> {
        let failed = |reason: &str| zbus::fdo::Error::Failed(reason.into());
        let sender = header.sender().ok_or_else(|| failed("no sender"))?;
        let token = options
            .get("handle_token")
            .and_then(|token| <&str>::try_from(token).ok())
            .ok_or_else(|| failed("no token"))?;
        let path = format!(
            "/org/freedesktop/portal/desktop/request/{}/{token}",
            sender.trim_start_matches(':').replace('.', "_")
        );
        let mut told = vec![format!("parent={parent}")];
        for (key, value) in options {
            match &**value {
                Value::Bool(value) => told.push(format!("{key}={value}")),
                Value::Str(value) if key != "handle_token" => told.push(format!("{key}={value}")),
                Value::Array(bytes) if key == "current_folder" => {
                    let bytes = bytes
                        .iter()
                        .filter_map(|byte| u8::try_from(byte).ok())
                        .collect::<Vec<_>>();
                    let folder = String::from_utf8_lossy(&bytes);
                    told.push(format!("{key}={}", folder.trim_end_matches('\0')));
                }
                Value::Array(filters) if key == "filters" => {
                    for filter in filters.iter() {
                        told.push(format!("type={}", type_of_file(filter).unwrap_or_default()));
                    }
                }
                _ => {}
            }
        }
        told.sort();
        let mut asks = self.asks.lock().unwrap();
        asks.push((sender.to_string(), path.clone()));
        println!("ask {} {method} {}", asks.len(), told.join(" "));
        OwnedObjectPath::try_from(path).map_err(|error| failed(&error.to_string()))
    }
}

/// `LABEL:PATTERN,PATTERN` of a type of file, `(sa(us))`.
fn type_of_file(filter: &Value) -> Option<String> {
    let Value::Structure(filter) = filter else {
        return None;
    };
    let [Value::Str(label), Value::Array(patterns)] = filter.fields() else {
        return None;
    };
    let patterns = patterns.iter().filter_map(|pattern| match pattern {
        Value::Structure(pattern) => match pattern.fields() {
            [Value::U32(0), Value::Str(glob)] => Some(glob.to_string()),
            _ => None,
        },
        _ => None,
    });
    Some(format!(
        "{label}:{}",
        patterns.collect::<Vec<_>>().join(",")
    ))
}

/// What opens links and files. Its requests are numbered with those for dialogs.
struct OpensWithPortal(FilePortal);

impl OpensWithPortal {
    fn ask(
        &self,
        method: &str,
        file: &zbus::zvariant::Fd<'_>,
        parent: &str,
        options: &HashMap<String, OwnedValue>,
        header: &zbus::message::Header<'_>,
    ) -> zbus::fdo::Result<OwnedObjectPath> {
        use std::os::fd::AsRawFd;
        let path = std::fs::read_link(format!("/proc/self/fd/{}", file.as_raw_fd()))
            .map_err(|error| zbus::fdo::Error::Failed(error.to_string()))?;
        self.0
            .ask(&format!("{method} {path:?}"), parent, options, header)
    }
}

#[zbus::interface(name = "org.freedesktop.portal.OpenURI")]
impl OpensWithPortal {
    #[zbus(name = "OpenURI")]
    fn open_uri(
        &self,
        parent: &str,
        uri: &str,
        options: HashMap<String, OwnedValue>,
        #[zbus(header)] header: zbus::message::Header<'_>,
    ) -> zbus::fdo::Result<OwnedObjectPath> {
        self.0.ask(&format!("uri {uri}"), parent, &options, &header)
    }

    fn open_file(
        &self,
        parent: &str,
        file: zbus::zvariant::Fd<'_>,
        options: HashMap<String, OwnedValue>,
        #[zbus(header)] header: zbus::message::Header<'_>,
    ) -> zbus::fdo::Result<OwnedObjectPath> {
        self.ask("file", &file, parent, &options, &header)
    }

    fn open_directory(
        &self,
        parent: &str,
        file: zbus::zvariant::Fd<'_>,
        options: HashMap<String, OwnedValue>,
        #[zbus(header)] header: zbus::message::Header<'_>,
    ) -> zbus::fdo::Result<OwnedObjectPath> {
        self.ask("directory", &file, parent, &options, &header)
    }
}

struct FileManager;

#[zbus::interface(name = "org.freedesktop.FileManager1")]
impl FileManager {
    fn show_items(&self, uris: Vec<String>, _startup_id: &str) {
        println!("show {}", uris.join(" "));
    }
}

#[zbus::interface(name = "org.freedesktop.portal.FileChooser")]
impl FilePortal {
    fn open_file(
        &self,
        parent: &str,
        _title: &str,
        options: HashMap<String, OwnedValue>,
        #[zbus(header)] header: zbus::message::Header<'_>,
    ) -> zbus::fdo::Result<OwnedObjectPath> {
        self.ask("open", parent, &options, &header)
    }

    fn save_file(
        &self,
        parent: &str,
        _title: &str,
        options: HashMap<String, OwnedValue>,
        #[zbus(header)] header: zbus::message::Header<'_>,
    ) -> zbus::fdo::Result<OwnedObjectPath> {
        self.ask("save", parent, &options, &header)
    }

    #[zbus(property)]
    fn version(&self) -> u32 {
        4
    }
}

fn window_as_wide_as(
    connection: &RustConnection,
    screen: usize,
    width: u16,
) -> Result<Option<u32>, Box<dyn Error>> {
    let root = connection.setup().roots[screen].root;
    let windows = connection.query_tree(root)?.reply()?.children;
    Ok(windows.into_iter().find(|window| {
        let geometry = connection.get_geometry(*window).map(|asked| asked.reply());
        matches!(geometry, Ok(Ok(geometry)) if geometry.width == width)
    }))
}

/// Prints `ready`, and then each colour the middle of a window 431 pixels wide takes on, as RRGGBB, from
/// its first moment on the screen until it is gone. It looks without a pause, so it sees each frame.
fn window_colors() -> Result<(), Box<dyn Error>> {
    let (connection, screen) = x11rb::connect(None)?;
    println!("ready");
    let window = loop {
        if let Some(window) = window_as_wide_as(&connection, screen, 431)? {
            break window;
        }
    };
    let mut last = None;
    loop {
        let image = connection
            .get_image(ImageFormat::Z_PIXMAP, window, 215, 150, 1, 1, u32::MAX)?
            .reply();
        match image {
            Ok(image) => {
                let color = match image.data[..] {
                    [blue, green, red, ..] => (red, green, blue),
                    _ => return Err("expected 32 bits for each pixel".into()),
                };
                if last.replace(color) != Some(color) {
                    println!("{:02x}{:02x}{:02x}", color.0, color.1, color.2);
                }
            }
            // It isn't on the screen yet, or not any more.
            Err(_) if connection.get_geometry(window)?.reply().is_ok() => {}
            Err(_) => break,
        }
    }
    println!("gone");
    Ok(())
}

fn close_window(window: u32) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let wm_protocols = connection
        .intern_atom(false, b"WM_PROTOCOLS")?
        .reply()?
        .atom;
    let wm_delete_window = connection
        .intern_atom(false, b"WM_DELETE_WINDOW")?
        .reply()?
        .atom;
    let event = ClientMessageEvent::new(
        32,
        window,
        wm_protocols,
        [wm_delete_window, CURRENT_TIME, 0, 0, 0],
    );

    connection
        .send_event(false, window, EventMask::NO_EVENT, event)?
        .check()?;
    connection.flush()?;
    Ok(())
}

/// Prints the minimum size in the window's WM_NORMAL_HINTS, `WIDTH HEIGHT` in pixels, or
/// nothing when it gives none.
fn minimum_size(window: u32) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let hints = WmSizeHints::get_normal_hints(&connection, window)?.reply()?;
    if let Some((width, height)) = hints.and_then(|hints| hints.min_size) {
        println!("{width} {height}");
    }
    Ok(())
}

/// Presses and releases keys through XTest, to the focused window, all in one request
/// batch: the X server queues the events together, so the app reads them in one go.
/// `KEY` is a keysym name (see `keysym`).
/// Presses and releases each key, `delay` ms after the one before, with those that are held for it:
/// `ctrl+shift+n`. All of it go to the server in one
/// batch: a key that stays down while this program gets no processor time would be repeated.
/// (xdotool waits in between, and switching the repeat off doesn't always reach XTest's keyboard.)
fn tap_keys(delay: u64, keys: &[String]) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let keyboard = Keyboard::of(&connection)?;
    let chords = keys
        .iter()
        .map(|key| keyboard.chord(key))
        .collect::<Result<Vec<_>, _>>()?;
    for chord in chords {
        let press = chord.iter().map(|keycode| (KEY_PRESS_EVENT, *keycode));
        let release = chord
            .iter()
            .rev()
            .map(|keycode| (KEY_RELEASE_EVENT, *keycode));
        for (event, keycode) in press.chain(release) {
            connection.xtest_fake_input(event, keycode, CURRENT_TIME, x11rb::NONE, 0, 0, 0)?;
        }
        connection.flush()?;
        thread::sleep(Duration::from_millis(delay));
    }
    connection.get_input_focus()?.reply()?;
    Ok(())
}

/// Which key makes which symbol.
struct Keyboard {
    first: u8,
    per_keycode: usize,
    symbols: Vec<u32>,
}

impl Keyboard {
    fn of(connection: &RustConnection) -> Result<Self, Box<dyn Error>> {
        let setup = connection.setup();
        let first = setup.min_keycode;
        let mapping = connection
            .get_keyboard_mapping(first, setup.max_keycode - first + 1)?
            .reply()?;
        Ok(Self {
            first,
            per_keycode: usize::from(mapping.keysyms_per_keycode),
            symbols: mapping.keysyms,
        })
    }

    /// The keys to press for `name`, the one it ends in last.
    fn chord(&self, name: &str) -> Result<Vec<u8>, Box<dyn Error>> {
        let mut names = name.split('+').collect::<Vec<_>>();
        let key = names.pop().unwrap_or(name);
        let mut chord = names
            .into_iter()
            .map(|held| self.keycode(held))
            .collect::<Result<Vec<_>, _>>()?;
        let keycode = self.keycode(key)?;
        // A sign such as `!` is the second symbol of its key.
        let row = usize::from(keycode - self.first) * self.per_keycode;
        if self.symbols.get(row).copied() != keysym(key) {
            chord.push(self.keycode("shift")?);
        }
        chord.push(keycode);
        Ok(chord)
    }

    fn keycode(&self, name: &str) -> Result<u8, Box<dyn Error>> {
        let invalid = |message: String| io::Error::new(io::ErrorKind::InvalidInput, message);
        let symbol = keysym(name).ok_or_else(|| invalid(format!("unknown key {name}")))?;
        let index = self
            .symbols
            .chunks(self.per_keycode)
            .position(|symbols| symbols.contains(&symbol))
            .ok_or_else(|| invalid(format!("no keycode for {name}")))?;
        Ok(self.first + u8::try_from(index)?)
    }

    /// The name `keycode` takes, of the symbol the key makes by itself.
    fn name(&self, keycode: u8) -> String {
        let row = usize::from(keycode - self.first) * self.per_keycode;
        match self.symbols.get(row) {
            Some(0xff08) => "BackSpace".to_string(),
            Some(0x0020) => "space".to_string(),
            Some(&symbol) => char::from_u32(symbol).map_or(symbol.to_string(), String::from),
            None => keycode.to_string(),
        }
    }
}

/// Until its input ends, writes a line for every key: `pressed KEY` for one that was really pressed,
/// and `delivered KEY` or `repeated KEY` for each press the server gave the window. A key that is
/// held down repeats: the window gets more presses, and there is no raw event for them.
fn watch_keys(window: u32) -> Result<(), Box<dyn Error>> {
    use xinput::{ConnectionExt as _, Device, EventMask as XiMask, XIEventMask};

    let (connection, screen) = x11rb::connect(None)?;
    let setup = connection.setup();
    let root = setup.roots[screen].root;
    let keyboard = Keyboard::of(&connection)?;

    connection.xinput_xi_query_version(2, 2)?.reply()?;
    connection.xinput_xi_select_events(
        root,
        &[XiMask {
            deviceid: Device::ALL_MASTER.into(),
            mask: vec![XIEventMask::RAW_KEY_PRESS],
        }],
    )?;
    // Any number of programs may ask for these, and the window's own still gets them all. Not so in
    // XInput's form, which has a mark for repeats: who asks for that takes them from the window.
    connection
        .change_window_attributes(
            window,
            &ChangeWindowAttributesAux::new().event_mask(EventMask::KEY_PRESS),
        )?
        .check()?;

    thread::spawn(|| {
        let _ = io::copy(&mut io::stdin(), &mut io::sink());
        process::exit(0);
    });
    let mut out = io::stdout();
    writeln!(out, "watching")?;
    out.flush()?;

    // Really pressed, and not delivered yet.
    let mut pressed = Vec::new();
    loop {
        match connection.wait_for_event()? {
            Event::XinputRawKeyPress(key) => {
                let keycode = u8::try_from(key.detail)?;
                pressed.push(keycode);
                writeln!(out, "pressed {} {}", keyboard.name(keycode), key.time)?;
            }
            Event::KeyPress(key) => {
                let how = match pressed.iter().position(|keycode| *keycode == key.detail) {
                    Some(at) => {
                        pressed.remove(at);
                        "delivered"
                    }
                    None => "repeated",
                };
                writeln!(out, "{how} {} {}", keyboard.name(key.detail), key.time)?;
            }
            _ => continue,
        }
        out.flush()?;
    }
}

fn keys(keys: &[String]) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let keyboard = Keyboard::of(&connection)?;
    let invalid = |message: String| io::Error::new(io::ErrorKind::InvalidInput, message);

    if !keys.len().is_multiple_of(2) {
        return Err(invalid("keys: (down|up KEY)...".into()).into());
    }
    for pair in keys.chunks(2) {
        let event = match pair[0].as_str() {
            "down" => KEY_PRESS_EVENT,
            "up" => KEY_RELEASE_EVENT,
            action => return Err(invalid(format!("keys: {action} is not down or up")).into()),
        };
        let keycode = keyboard.keycode(&pair[1])?;
        connection.xtest_fake_input(event, keycode, CURRENT_TIME, x11rb::NONE, 0, 0, 0)?;
    }
    // A round trip: the server has handled the fake input before this returns.
    connection.get_input_focus()?.reply()?;
    Ok(())
}

/// The keysym of an X keysym name: one printable ASCII character, or a named key.
fn keysym(name: &str) -> Option<u32> {
    match name.as_bytes() {
        [byte] if byte.is_ascii_graphic() => Some(u32::from(byte.to_ascii_lowercase())),
        _ => match name {
            "shift" => Some(0xffe1),
            "ctrl" => Some(0xffe3),
            "alt" => Some(0xffe9),
            "space" => Some(0x0020),
            "BackSpace" => Some(0xff08),
            "Tab" => Some(0xff09),
            "Return" => Some(0xff0d),
            "Escape" => Some(0xff1b),
            "Home" => Some(0xff50),
            "End" => Some(0xff57),
            "Page_Up" => Some(0xff55),
            "Page_Down" => Some(0xff56),
            "Insert" => Some(0xff63),
            "Delete" => Some(0xffff),
            "Left" => Some(0xff51),
            "Up" => Some(0xff52),
            "Right" => Some(0xff53),
            "Down" => Some(0xff54),
            _ => {
                let number = name.strip_prefix('F')?.parse::<u32>().ok()?;
                (1..=12).contains(&number).then_some(0xffbd + number)
            }
        },
    }
}

/// A window manager without EWMH (as twm): owns the root window's substructure redirect,
/// maps the windows that ask to be mapped and configures them as they ask. Prints `ready`,
/// then `activate WINDOW` for each `_NET_ACTIVE_WINDOW` request, which it doesn't act on.
/// Stops when its standard input gets a line or closes.
fn window_manager() -> Result<(), Box<dyn Error>> {
    let (connection, screen) = x11rb::connect(None)?;
    let root = connection.setup().roots[screen].root;
    let active_window = atom(&connection, b"_NET_ACTIVE_WINDOW")?;
    let redirect = ChangeWindowAttributesAux::new()
        .event_mask(EventMask::SUBSTRUCTURE_REDIRECT | EventMask::SUBSTRUCTURE_NOTIFY);
    connection
        .change_window_attributes(root, &redirect)?
        .check()?;
    println!("ready");

    thread::spawn(|| {
        let _ = io::stdin().read_line(&mut String::new());
        process::exit(0);
    });

    loop {
        match connection.wait_for_event()? {
            Event::MapRequest(request) => {
                connection.map_window(request.window)?;
            }
            Event::ConfigureRequest(request) => {
                let configure = ConfigureWindowAux::from_configure_request(&request);
                connection.configure_window(request.window, &configure)?;
            }
            Event::ClientMessage(message) if message.type_ == active_window => {
                println!("activate {}", message.window);
            }
            _ => {}
        }
        connection.flush()?;
    }
}

/// Leaves on the root window the EWMH properties of a window manager that died: it
/// supports `_NET_ACTIVE_WINDOW`, and its supporting window goes away with this process.
fn stale_window_manager() -> Result<(), Box<dyn Error>> {
    let (connection, screen) = x11rb::connect(None)?;
    let root = connection.setup().roots[screen].root;
    let supported = atom(&connection, b"_NET_SUPPORTED")?;
    let active_window = atom(&connection, b"_NET_ACTIVE_WINDOW")?;
    let check = atom(&connection, b"_NET_SUPPORTING_WM_CHECK")?;

    let window = connection.generate_id()?;
    connection
        .create_window(
            0,
            window,
            root,
            0,
            0,
            1,
            1,
            0,
            WindowClass::INPUT_ONLY,
            0,
            &CreateWindowAux::new(),
        )?
        .check()?;
    for (on, property, kind, value) in [
        (window, check, AtomEnum::WINDOW, window),
        (root, check, AtomEnum::WINDOW, window),
        (root, supported, AtomEnum::ATOM, active_window),
    ] {
        connection
            .change_property32(PropMode::REPLACE, on, property, kind, &[value])?
            .check()?;
    }
    Ok(())
}

/// Removes what `stale_window_manager` left.
fn clear_window_manager() -> Result<(), Box<dyn Error>> {
    let (connection, screen) = x11rb::connect(None)?;
    let root = connection.setup().roots[screen].root;
    for name in [&b"_NET_SUPPORTED"[..], b"_NET_SUPPORTING_WM_CHECK"] {
        let property = atom(&connection, name)?;
        connection.delete_property(root, property)?.check()?;
    }
    Ok(())
}

fn atom(connection: &RustConnection, name: &[u8]) -> Result<u32, Box<dyn Error>> {
    Ok(connection.intern_atom(false, name)?.reply()?.atom)
}

fn capture_window(window: u32, path: &str) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let geometry = connection.get_geometry(window)?.reply()?;
    let image = connection
        .get_image(
            ImageFormat::Z_PIXMAP,
            window,
            0,
            0,
            geometry.width,
            geometry.height,
            u32::MAX,
        )?
        .reply()?;

    let width = usize::from(geometry.width);
    let height = usize::from(geometry.height);
    let row_size = (width * 3 + 3) & !3;
    let image_size = row_size * height;
    let file_size = 54 + image_size;
    let mut header = Vec::with_capacity(54);
    header.extend_from_slice(b"BM");
    header.extend_from_slice(&(file_size as u32).to_le_bytes());
    header.extend_from_slice(&[0; 4]);
    header.extend_from_slice(&54_u32.to_le_bytes());
    header.extend_from_slice(&40_u32.to_le_bytes());
    header.extend_from_slice(&(width as i32).to_le_bytes());
    header.extend_from_slice(&(height as i32).to_le_bytes());
    header.extend_from_slice(&1_u16.to_le_bytes());
    header.extend_from_slice(&24_u16.to_le_bytes());
    header.extend_from_slice(&0_u32.to_le_bytes());
    header.extend_from_slice(&(image_size as u32).to_le_bytes());
    header.extend_from_slice(&2835_i32.to_le_bytes());
    header.extend_from_slice(&2835_i32.to_le_bytes());
    header.extend_from_slice(&[0; 8]);

    let mut file = File::create(path)?;
    file.write_all(&header)?;
    let padding = vec![0; row_size - width * 3];
    for row in (0..height).rev() {
        let start = row * width * 4;
        for pixel in image.data[start..start + width * 4].as_chunks::<4>().0 {
            file.write_all(&pixel[..3])?;
        }
        file.write_all(&padding)?;
    }
    Ok(())
}
