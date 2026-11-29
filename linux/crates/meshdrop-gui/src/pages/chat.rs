//! Chat 页（Glacier Liquid Glass 版）：
//! - 支持多设备选择切换、文件/图片/视频/音频/代码/Markdown 气泡内直渲预览与一键操作
//! - 支持拖拽文件直发 (`gtk::DropTarget` for `gdk::FileList`)
//! - 支持一键粘贴剪贴板即发（文件 / 截图图片 / 文字）及 `Ctrl+V` 快捷粘贴文件与截图

use crate::components::{avatar, chip, icon_btn, msg_bubble};
use crate::engine_bridge::AppHandle;
use crate::mock;
use crate::view::{initials_of, palette_color};
use adw::prelude::*;
use gtk::gdk;
use gtk::gio::prelude::FileExt;
use meshdrop_core::history::{HistoryItem, HistoryKind, TransferDirection, TransferStatus};
use meshdrop_core::Device;
use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

pub fn build(handle: Option<&Rc<AppHandle>>) -> gtk::Widget {
    let root = gtk::Box::new(gtk::Orientation::Vertical, 0);
    root.set_hexpand(true);
    root.set_vexpand(true);

    let head_holder = gtk::Box::new(gtk::Orientation::Vertical, 0);
    root.append(&head_holder);

    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .hexpand(true)
        .build();
    let flow = gtk::Box::new(gtk::Orientation::Vertical, 10);
    flow.set_margin_top(12);
    flow.set_margin_bottom(14);
    flow.set_margin_start(24);
    flow.set_margin_end(24);
    scroll.set_child(Some(&flow));
    root.append(&scroll);

    let composer = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    composer.add_css_class("meshdrop-composer");
    let attach_btn = icon_btn::icon_btn(
        "⊕",
        &t!("chat.attach_tip"),
        icon_btn::IconBtnTone::Default,
    );
    composer.append(&attach_btn);

    let entry = gtk::Entry::builder()
        .placeholder_text(t!("chat.composer_placeholder").as_ref())
        .hexpand(true)
        .build();

    let emoji_btn = build_emoji_picker_button(&entry);
    composer.append(&emoji_btn);

    composer.append(&entry);

    let paste_btn = icon_btn::icon_btn(
        &t!("chat.paste_btn"),
        &t!("chat.paste_tip"),
        icon_btn::IconBtnTone::Default,
    );
    composer.append(&paste_btn);

    let send_btn = icon_btn::icon_btn(
        &t!("common.send"),
        &t!("chat.send_tip"),
        icon_btn::IconBtnTone::Accent,
    );
    composer.append(&send_btn);
    root.append(&composer);

    let target_peer: Rc<RefCell<Option<Device>>> = Rc::new(RefCell::new(None));

    match handle {
        Some(h) => {
            render_real_header(&head_holder, &flow, h, &target_peer);
            render_real_messages(&flow, h, &target_peer);

            let head_c = head_holder.clone();
            let flow_for_dev = flow.clone();
            let h_c = h.clone();
            let target_c = target_peer.clone();
            h.observe(h.engine.devices_rx(), move |_| {
                render_real_header(&head_c, &flow_for_dev, &h_c, &target_c);
                render_real_messages(&flow_for_dev, &h_c, &target_c);
            });

            let flow_c = flow.clone();
            let h_c2 = h.clone();
            let target_c2 = target_peer.clone();
            h.observe(h.engine.history_rx(), move |_| {
                render_real_messages(&flow_c, &h_c2, &target_c2);
            });

            // Send text from composer
            let entry_c = entry.clone();
            let h_c3 = h.clone();
            let target_c3 = target_peer.clone();
            let send_cb = Rc::new(move || {
                let text = entry_c.text().trim().to_string();
                if text.is_empty() {
                    return;
                }
                if let Some(peer) = target_c3.borrow().clone() {
                    h_c3.send_text(peer, text);
                    entry_c.set_text("");
                }
            });
            let s1 = send_cb.clone();
            send_btn.connect_clicked(move |_| s1());
            let s2 = send_cb.clone();
            entry.connect_activate(move |_| s2());

            // Attach file / media picker (explicitly includes Video & Audio/Voice filters)
            let h_attach = h.clone();
            let target_attach = target_peer.clone();
            attach_btn.connect_clicked(move |btn| {
                let Some(peer) = target_attach.borrow().clone() else {
                    return;
                };
                let parent = btn.root().and_then(|r| r.downcast::<gtk::Window>().ok());
                let filters = gtk::gio::ListStore::new::<gtk::FileFilter>();

                let f_all = gtk::FileFilter::new();
                f_all.set_name(Some(t!("chat.filter_all").as_ref()));
                f_all.add_pattern("*");
                filters.append(&f_all);

                let f_media = gtk::FileFilter::new();
                f_media.set_name(Some(t!("chat.filter_media").as_ref()));
                for pat in [
                    "*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.mp4", "*.mov", "*.mkv",
                    "*.webm", "*.m4a", "*.mp3", "*.wav", "*.ogg", "*.flac",
                ] {
                    f_media.add_pattern(pat);
                }
                filters.append(&f_media);

                let f_video = gtk::FileFilter::new();
                f_video.set_name(Some(t!("chat.filter_video").as_ref()));
                for pat in ["*.mp4", "*.mov", "*.mkv", "*.webm", "*.m4v"] {
                    f_video.add_pattern(pat);
                }
                filters.append(&f_video);

                let f_audio = gtk::FileFilter::new();
                f_audio.set_name(Some(t!("chat.filter_audio").as_ref()));
                for pat in ["*.m4a", "*.mp3", "*.wav", "*.ogg", "*.flac", "*.opus"] {
                    f_audio.add_pattern(pat);
                }
                filters.append(&f_audio);

                let dialog = gtk::FileDialog::builder()
                    .title(t!("chat.pick_file_title").as_ref())
                    .filters(&filters)
                    .default_filter(&f_all)
                    .build();
                let h_pick = h_attach.clone();
                dialog.open(parent.as_ref(), gtk::gio::Cancellable::NONE, move |res| {
                    if let Ok(file) = res {
                        if let Some(path) = file.path() {
                            h_pick.send_file(peer.clone(), path);
                        }
                    }
                });
            });

            // 1-Click Paste & Send (files, screenshot image, or clipboard text)
            let h_paste = h.clone();
            let target_paste = target_peer.clone();
            paste_btn.connect_clicked(move |btn| {
                let Some(peer) = target_paste.borrow().clone() else {
                    return;
                };
                send_from_clipboard(&btn.display().clipboard(), &h_paste, peer, true);
            });

            // Ctrl+V shortcut on Chat view for instant file / screenshot paste send
            let key_ctrl = gtk::EventControllerKey::new();
            let h_key = h.clone();
            let target_key = target_peer.clone();
            key_ctrl.connect_key_pressed(move |ctrl, keyval, _, state| {
                let is_ctrl_v = state.contains(gdk::ModifierType::CONTROL_MASK)
                    && matches!(keyval, gdk::Key::v | gdk::Key::V);
                if !is_ctrl_v {
                    return glib::Propagation::Proceed;
                }
                let Some(peer) = target_key.borrow().clone() else {
                    return glib::Propagation::Proceed;
                };
                let Some(widget) = ctrl.widget() else {
                    return glib::Propagation::Proceed;
                };
                let cb = widget.display().clipboard();
                let formats = cb.formats();
                if formats.contains_type(gdk::FileList::static_type())
                    || formats.contains_type(gdk::Texture::static_type())
                {
                    send_from_clipboard(&cb, &h_key, peer, false);
                    return glib::Propagation::Stop;
                }
                glib::Propagation::Proceed
            });
            root.add_controller(key_ctrl);

            // Drag-and-drop files onto Chat view
            let drop_target =
                gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY);
            let scroll_enter = scroll.clone();
            drop_target.connect_enter(move |_, _, _| {
                scroll_enter.add_css_class("meshdrop-drop-active");
                gdk::DragAction::COPY
            });
            let scroll_leave = scroll.clone();
            drop_target.connect_leave(move |_| {
                scroll_leave.remove_css_class("meshdrop-drop-active");
            });
            let h_drop = h.clone();
            let target_drop = target_peer.clone();
            let scroll_drop = scroll.clone();
            drop_target.connect_drop(move |_, value, _, _| {
                scroll_drop.remove_css_class("meshdrop-drop-active");
                let Some(peer) = target_drop.borrow().clone() else {
                    return false;
                };
                let Ok(file_list) = value.get::<gdk::FileList>() else {
                    return false;
                };
                let paths: Vec<PathBuf> = file_list
                    .files()
                    .into_iter()
                    .filter_map(|f| f.path())
                    .collect();
                if paths.is_empty() {
                    return false;
                }
                h_drop.send_files(peer, paths);
                true
            });
            root.add_controller(drop_target);
        }
        None => render_mock(&head_holder, &flow),
    }

    root.upcast()
}

fn send_from_clipboard(
    clipboard: &gdk::Clipboard,
    handle: &Rc<AppHandle>,
    peer: Device,
    allow_text: bool,
) {
    let formats = clipboard.formats();
    if formats.contains_type(gdk::FileList::static_type()) {
        let h_c = handle.clone();
        clipboard.read_value_async(
            gdk::FileList::static_type(),
            glib::Priority::DEFAULT,
            gtk::gio::Cancellable::NONE,
            move |res| {
                if let Ok(val) = res {
                    if let Ok(fl) = val.get::<gdk::FileList>() {
                        let paths: Vec<PathBuf> =
                            fl.files().into_iter().filter_map(|f| f.path()).collect();
                        if !paths.is_empty() {
                            h_c.send_files(peer, paths);
                        }
                    }
                }
            },
        );
        return;
    }

    if formats.contains_type(gdk::Texture::static_type()) {
        let h_c = handle.clone();
        clipboard.read_texture_async(gtk::gio::Cancellable::NONE, move |res| {
            if let Ok(Some(tex)) = res {
                let tmp = std::env::temp_dir()
                    .join(format!("meshdrop-paste-{}.png", uuid::Uuid::new_v4()));
                if tex.save_to_png(&tmp).is_ok() {
                    h_c.send_file(peer, tmp);
                }
            }
        });
        return;
    }

    if allow_text {
        let h_c = handle.clone();
        clipboard.read_text_async(gtk::gio::Cancellable::NONE, move |res| {
            if let Ok(Some(text)) = res {
                let trimmed = text.trim().to_string();
                if !trimmed.is_empty() {
                    h_c.send_text(peer, trimmed);
                }
            }
        });
    }
}

fn render_real_header(
    holder: &gtk::Box,
    flow: &gtk::Box,
    h: &Rc<AppHandle>,
    target: &Rc<RefCell<Option<Device>>>,
) {
    while let Some(child) = holder.first_child() {
        holder.remove(&child);
    }
    let devs = h.devices();
    let current_id = target.borrow().as_ref().map(|d| d.id.clone());
    let selected_idx = current_id
        .as_deref()
        .and_then(|cid| devs.iter().position(|d| d.id == cid))
        .unwrap_or(0);
    let peer = devs.get(selected_idx).cloned();
    *target.borrow_mut() = peer.clone();

    let head = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    head.set_margin_top(16);
    head.set_margin_bottom(8);
    head.set_margin_start(24);
    head.set_margin_end(24);

    match peer {
        Some(d) => {
            let color = palette_color(selected_idx).to_string();
            let initials = initials_of(&d.name);
            head.append(&avatar::avatar(&initials, &color, 40, avatar::Ring::Lime));
            let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
            col.set_hexpand(true);
            col.set_valign(gtk::Align::Center);
            let nm = gtk::Label::new(Some(&d.name));
            nm.add_css_class("meshdrop-section");
            nm.set_halign(gtk::Align::Start);
            col.append(&nm);
            let ip = d.host.clone().unwrap_or_default();
            let meta = gtk::Label::new(Some(&*t!(
                "chat.header_meta",
                ip = ip,
                fp = crate::view::short_fingerprint(&d.fingerprint)
            )));
            meta.add_css_class("meshdrop-meta");
            meta.set_halign(gtk::Align::Start);
            col.append(&meta);
            head.append(&col);

            if devs.len() > 1 {
                let names: Vec<&str> = devs.iter().map(|dv| dv.name.as_str()).collect();
                let drop = gtk::DropDown::from_strings(&names);
                drop.set_selected(selected_idx as u32);
                drop.set_valign(gtk::Align::Center);
                let devs_clone = devs.clone();
                let target_clone = target.clone();
                let flow_clone = flow.clone();
                let h_clone = h.clone();
                drop.connect_selected_notify(move |dd| {
                    let idx = dd.selected() as usize;
                    if let Some(chosen) = devs_clone.get(idx).cloned() {
                        *target_clone.borrow_mut() = Some(chosen);
                        render_real_messages(&flow_clone, &h_clone, &target_clone);
                    }
                });
                head.append(&drop);
            }

            head.append(&chip::chip_with_dot(
                &t!("chat.peer_chip"),
                chip::Tone::Mute,
                crate::color::EMERALD,
            ));
        }
        None => {
            let lb = gtk::Label::new(Some(&*t!("chat.no_peer")));
            lb.add_css_class("meshdrop-section");
            lb.set_halign(gtk::Align::Start);
            head.append(&lb);
        }
    }
    holder.append(&head);
}

fn render_real_messages(
    flow: &gtk::Box,
    h: &Rc<AppHandle>,
    target: &Rc<RefCell<Option<Device>>>,
) {
    while let Some(child) = flow.first_child() {
        flow.remove(&child);
    }
    let Some(peer) = target.borrow().clone() else {
        return;
    };
    let history = h.history();
    let mut items: Vec<&HistoryItem> = history
        .iter()
        .filter(|it| it.peer.id == peer.id || it.peer.fingerprint == peer.fingerprint)
        .collect();
    items.reverse();
    for it in items {
        flow.append(&item_bubble(it));
    }
}

fn item_bubble(it: &HistoryItem) -> gtk::Box {
    use msg_bubble::{BubbleBody, BubbleView};
    let side = match it.direction {
        TransferDirection::Outgoing => mock::Dir::Out,
        TransferDirection::Incoming => mock::Dir::In,
    };
    let time = it.created_at.hh_mm_ss();
    let delivered = matches!(it.status, TransferStatus::Completed);
    match &it.kind {
        HistoryKind::Text(t) => {
            let view = BubbleView {
                side,
                time: &time,
                body: BubbleBody::Text(t),
                delivered,
            };
            msg_bubble::bubble_view(&view)
        }
        HistoryKind::File { name, size, path } => {
            let size_str = meshdrop_core::history::format_bytes(*size);
            let ext = name.rsplit_once('.').map(|(_, e)| e).unwrap_or("file");
            let progress = match &it.status {
                TransferStatus::Transferring { done, total } if *total > 0 => {
                    Some(((*done as f64 / *total as f64) * 100.0) as u32)
                }
                _ => None,
            };
            let local_path = match it.direction {
                TransferDirection::Outgoing => path.as_deref(),
                TransferDirection::Incoming => {
                    if delivered {
                        path.as_deref()
                    } else {
                        None
                    }
                }
            };
            let view = BubbleView {
                side,
                time: &time,
                body: BubbleBody::File {
                    name,
                    size: &size_str,
                    ext,
                    progress,
                    local_path,
                },
                delivered,
            };
            msg_bubble::bubble_view(&view)
        }
    }
}

fn render_mock(head: &gtk::Box, flow: &gtk::Box) {
    let peer = mock::devices()[mock::CHAT_PEER_INDEX].clone();
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    row.set_margin_top(16);
    row.set_margin_bottom(8);
    row.set_margin_start(24);
    row.set_margin_end(24);
    row.append(&avatar::avatar(
        peer.initials,
        "#7DD3FC",
        40,
        avatar::Ring::Lime,
    ));
    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    col.set_hexpand(true);
    let nm = gtk::Label::new(Some(peer.name));
    nm.add_css_class("meshdrop-section");
    nm.set_halign(gtk::Align::Start);
    col.append(&nm);
    let meta = gtk::Label::new(Some(&*t!(
        "chat.header_meta_mock",
        os = peer.os,
        ip = peer.ip,
        fp = peer.fp_short
    )));
    meta.add_css_class("meshdrop-meta");
    meta.set_halign(gtk::Align::Start);
    col.append(&meta);
    row.append(&col);
    row.append(&chip::chip_with_dot(
        &t!("chat.peer_chip_trusted"),
        chip::Tone::Mute,
        crate::color::EMERALD,
    ));
    head.append(&row);

    for msg in mock::chat_with_mengxi() {
        flow.append(&msg_bubble::bubble(&msg));
    }
}

fn build_emoji_picker_button(entry: &gtk::Entry) -> gtk::MenuButton {
    const EMOJIS: &[&str] = &[
        "😀", "😄", "🥳", "😎", "🤔", "🙌", "👍", "👏",
        "❤️", "🔥", "✨", "🎉", "✅", "🚀", "💡", "📎",
        "😂", "🥹", "🤝", "🙏", "👀", "💯", "⚡", "❄️",
    ];
    let btn = gtk::MenuButton::builder()
        .label("😊")
        .tooltip_text(t!("chat.emoji_tip").as_ref())
        .build();
    btn.add_css_class("meshdrop-iconbtn");

    let pop = gtk::Popover::new();
    let grid = gtk::Grid::builder()
        .column_spacing(4)
        .row_spacing(4)
        .margin_top(8)
        .margin_bottom(8)
        .margin_start(8)
        .margin_end(8)
        .build();

    for (idx, &em) in EMOJIS.iter().enumerate() {
        let eb = gtk::Button::with_label(em);
        eb.set_has_frame(false);
        let entry_c = entry.clone();
        let pop_c = pop.clone();
        let em_str = em.to_string();
        eb.connect_clicked(move |_| {
            let mut pos = entry_c.position();
            entry_c.insert_text(&em_str, &mut pos);
            entry_c.set_position(pos);
            pop_c.popdown();
            entry_c.grab_focus();
        });
        grid.attach(&eb, (idx % 8) as i32, (idx / 8) as i32, 1, 1);
    }

    pop.set_child(Some(&grid));
    btn.set_popover(Some(&pop));
    btn
}
