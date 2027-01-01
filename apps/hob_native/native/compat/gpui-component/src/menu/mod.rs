use gpui::App;

mod app_menu_bar;
mod context_menu;
mod dropdown_menu;
mod menu_item;
mod popup_menu;
mod window_menu;

// HOB PATCH: `BarMenu`.
pub use app_menu_bar::{AppMenuBar, BarMenu};
pub use context_menu::{ContextMenu, ContextMenuExt, ContextMenuState, ShowContextMenu};
pub(crate) use context_menu::{KeyboardTrigger, open_at_position, open_from_keyboard};
pub use dropdown_menu::DropdownMenu;
pub(crate) use menu_item::MenuItemElement;
pub(crate) use popup_menu::TYPE_SELECT_TIMEOUT;
// HOB PATCH: `MenuPart` and `observe_menus`.
pub use popup_menu::{MenuPart, PopupMenu, PopupMenuItem, observe_menus};
pub use window_menu::set_window_menu;

pub(crate) fn init(cx: &mut App) {
    app_menu_bar::init(cx);
    context_menu::init(cx);
    popup_menu::init(cx);
}
