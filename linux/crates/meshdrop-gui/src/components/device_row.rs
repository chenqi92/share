//! 设备卡片行（sidebar / discovery 共用）。
//! 支持直接拖拽文件到设备行发送（`gtk::DropTarget` for `gdk::FileList`）与点击选文件发送。

use crate::components::{
    avatar::{avatar, Ring},
    chip::dot,
    icon_btn,
    kind_glyph::glyph,
};
use crate::engine_bridge::AppHandle;
use crate::view::ViewDevice;
use adw::prelude::*;
use gtk::gdk;
use gtk::gio::prelude::FileExt;
use std::path::PathBuf;
use std::rc::Rc;

pub fn build(d: &ViewDevice, selected: bool) -> gtk::Box {
    build_row(d, selected, None, false)
}

pub fn build_compact_drop(d: &ViewDevice, selected: bool, handle: Option<&Rc<AppHandle>>) -> gtk::Box {
    build_row(d, selected, handle, false)
}

pub fn build_with_handle(
    d: &ViewDevice,
    selected: bool,
    handle: Option<&Rc<AppHandle>>,
) -> gtk::Box {
    build_row(d, selected, handle, true)
}

fn build_row(
    d: &ViewDevice,
    selected: bool,
    handle: Option<&Rc<AppHandle>>,
    show_actions: bool,
) -> gtk::Box {
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    row.add_css_class("meshdrop-device-row");
    if selected {
        row.add_css_class("selected");
    }

    let av = avatar(&d.initials, &d.color, 34, Ring::None);
    row.append(&av);

    let col = gtk::Box::new(gtk::Orientation::Vertical, 1);
    col.set_hexpand(true);
    col.set_valign(gtk::Align::Center);

    let name_row = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    let name = gtk::Label::new(Some(&d.name));
    name.set_halign(gtk::Align::Start);
    name.set_ellipsize(gtk::pango::EllipsizeMode::End);
    name.add_css_class("meshdrop-card-title");
    name_row.append(&name);
    if d.via_vpn {
        let vpn_chip = crate::components::chip::chip("VPN", crate::components::chip::Tone::Sky, true);
        name_row.append(&vpn_chip);
    }
    col.append(&name_row);

    let sub_row = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    sub_row.set_halign(gtk::Align::Start);
    sub_row.append(&glyph(d.kind, 11));
    let meta_txt = if d.rtt_ms > 0 {
        format!("{} · {} ms", d.os, d.rtt_ms)
    } else if !d.ip.is_empty() {
        format!("{} · {}", d.os, d.ip)
    } else {
        d.os.clone()
    };
    let sub = gtk::Label::new(Some(&meta_txt));
    sub.add_css_class("meshdrop-meta");
    sub_row.append(&sub);
    col.append(&sub_row);

    row.append(&col);

    let dot_color = if d.online {
        crate::color::EMERALD
    } else {
        crate::color::MUTED
    };
    let online_dot = dot(dot_color, 8);
    online_dot.set_valign(gtk::Align::Center);
    online_dot.set_halign(gtk::Align::Center);
    row.append(&online_dot);

    if let Some(h) = handle {
        // Drag-and-drop files onto any device card to send immediately
        attach_file_drop(&row, h, &d.id);

        if show_actions {
            if let Some(peer) = h
                .devices()
                .into_iter()
                .find(|peer| peer.id == d.id && !h.engine.is_trusted(&peer.fingerprint))
            {
                let pair = gtk::Button::with_label(&t!("shell.pair_btn"));
                pair.add_css_class("meshdrop-pill-btn");
                pair.set_valign(gtk::Align::Center);
                let engine = h.engine.clone();
                pair.connect_clicked(move |button| {
                    button.set_sensitive(false);
                    button.set_label(&t!("common.pending"));
                    let reply = engine.request_pairing(peer.clone());
                    let button = button.clone();
                    gtk::glib::MainContext::default().spawn_local(async move {
                        if reply.await.unwrap_or(false) {
                            button.set_label(&t!("device_row.paired"));
                        } else {
                            button.set_label(&t!("common.retry"));
                            button.set_sensitive(true);
                        }
                    });
                });
                row.append(&pair);
            }

            let send = icon_btn::icon_btn(
                &t!("common.send"),
                &t!("device_row.send_tip"),
                icon_btn::IconBtnTone::Accent,
            );
            send.set_valign(gtk::Align::Center);
            let h_c = h.clone();
            let dev_id = d.id.clone();
            let dev_name = d.name.clone();
            send.connect_clicked(move |_| {
                let Some(peer) = h_c.devices().into_iter().find(|dv| dv.id == dev_id) else {
                    log::warn!("（discovery）{} 已离线，无法发送", dev_name);
                    return;
                };
                pick_file_and_send(&h_c, peer);
            });
            row.append(&send);
        }
    }

    row
}

fn attach_file_drop(row: &gtk::Box, handle: &Rc<AppHandle>, dev_id: &str) {
    let drop_target = gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY);
    let row_enter = row.clone();
    drop_target.connect_enter(move |_, _, _| {
        row_enter.add_css_class("meshdrop-drop-active");
        gdk::DragAction::COPY
    });
    let row_leave = row.clone();
    drop_target.connect_leave(move |_| {
        row_leave.remove_css_class("meshdrop-drop-active");
    });
    let h_drop = handle.clone();
    let id_owned = dev_id.to_string();
    let row_drop = row.clone();
    drop_target.connect_drop(move |_, value, _, _| {
        row_drop.remove_css_class("meshdrop-drop-active");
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
        let Some(peer) = h_drop.devices().into_iter().find(|dv| dv.id == id_owned) else {
            return false;
        };
        h_drop.send_files(peer, paths);
        true
    });
    row.add_controller(drop_target);
}

fn pick_file_and_send(handle: &Rc<AppHandle>, peer: meshdrop_core::Device) {
    let dialog = gtk::FileDialog::builder()
        .title(t!("device_row.pick_file_title").as_ref())
        .modal(true)
        .build();
    let h_c = handle.clone();
    let peer_name = peer.name.clone();
    dialog.open(
        gtk::Window::NONE,
        gtk::gio::Cancellable::NONE,
        move |res| match res {
            Ok(file) => {
                if let Some(path) = file.path() {
                    log::info!("（discovery）发送 {:?} → {}", path, peer_name);
                    h_c.send_file(peer.clone(), path);
                }
            }
            Err(e) => log::debug!("文件选择取消：{}", e),
        },
    );
}
