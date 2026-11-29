//! File Offer 弹窗（Glacier Liquid Glass 版）：单点确认接收或拒绝。

use crate::components::{avatar, chip, file_chip};
use crate::engine_bridge::AppHandle;
use crate::mock;
use adw::prelude::*;
use meshdrop_core::history::format_bytes;
use std::rc::Rc;
use uuid::Uuid;

struct OfferView {
    peer_name: String,
    initials: String,
    file_name: String,
    file_size: String,
    file_ext: String,
    offer_id: Option<Uuid>,
}

pub fn present(parent: &impl IsA<gtk::Window>, handle: Option<&Rc<AppHandle>>) -> adw::Window {
    let view = build_view(handle);

    let win = adw::Window::builder()
        .transient_for(parent)
        .modal(true)
        .title(t!("offer.window_title").as_ref())
        .default_width(460)
        .default_height(380)
        .build();

    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&adw::HeaderBar::new());

    let root = gtk::Box::new(gtk::Orientation::Vertical, 14);
    root.set_margin_top(16);
    root.set_margin_bottom(22);
    root.set_margin_start(24);
    root.set_margin_end(24);

    let title = gtk::Label::new(Some(&*t!("offer.title")));
    title.add_css_class("meshdrop-hero");
    title.set_halign(gtk::Align::Start);
    root.append(&title);

    let card = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    card.add_css_class("meshdrop-card");
    card.append(&avatar::avatar(
        &view.initials,
        "#A5B4FC",
        40,
        avatar::Ring::None,
    ));
    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    col.set_valign(gtk::Align::Center);
    col.set_hexpand(true);
    let nm = gtk::Label::new(Some(&view.peer_name));
    nm.add_css_class("meshdrop-card-title");
    nm.set_halign(gtk::Align::Start);
    col.append(&nm);
    card.append(&col);
    card.append(&chip::chip(&t!("offer.chip"), chip::Tone::Outline, true));
    root.append(&card);

    let file_card = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    file_card.add_css_class("meshdrop-card");
    file_card.append(&file_chip::chip(
        &view.file_name,
        &view.file_size,
        &view.file_ext,
        None,
    ));
    root.append(&file_card);

    let path_lb = gtk::Label::new(Some(&*t!("offer.save_path", name = view.peer_name)));
    path_lb.add_css_class("meshdrop-meta");
    path_lb.set_halign(gtk::Align::Start);
    root.append(&path_lb);

    let spacer = gtk::Box::new(gtk::Orientation::Vertical, 0);
    spacer.set_vexpand(true);
    root.append(&spacer);

    let btn_row = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    btn_row.set_halign(gtk::Align::End);
    let reject = gtk::Button::with_label(&t!("offer.reject_btn"));
    reject.add_css_class("destructive-action");
    let accept = gtk::Button::with_label(&t!("offer.accept_btn"));
    accept.add_css_class("suggested-action");
    btn_row.append(&reject);
    btn_row.append(&accept);
    root.append(&btn_row);

    toolbar.set_content(Some(&root));
    win.set_content(Some(&toolbar));
    win.set_default_widget(Some(&accept));

    let oid = view.offer_id;
    let h_for_buttons = handle.cloned();

    let win_c = win.clone();
    let h_c = h_for_buttons.clone();
    reject.connect_clicked(move |_| {
        if let (Some(h), Some(id)) = (&h_c, oid) {
            h.respond_offer(id, false);
        }
        win_c.close();
    });
    let win_c = win.clone();
    let h_c = h_for_buttons.clone();
    accept.connect_clicked(move |_| {
        if let (Some(h), Some(id)) = (&h_c, oid) {
            h.respond_offer(id, true);
        }
        win_c.close();
    });

    win.present();
    win
}

fn build_view(handle: Option<&Rc<AppHandle>>) -> OfferView {
    match handle.and_then(|h| h.pending_offers().into_iter().next()) {
        Some(o) => {
            let ext = o
                .file_name
                .rsplit_once('.')
                .map(|(_, e)| e)
                .unwrap_or("file")
                .to_string();
            OfferView {
                peer_name: o.peer.name.clone(),
                initials: crate::view::initials_of(&o.peer.name),
                file_name: o.file_name.clone(),
                file_size: format_bytes(o.file_size),
                file_ext: ext,
                offer_id: Some(o.id),
            }
        }
        None => {
            let m = mock::pending_offer();
            OfferView {
                peer_name: m.peer.to_string(),
                initials: "JW".into(),
                file_name: m.file_name.to_string(),
                file_size: m.file_size.to_string(),
                file_ext: "pages".into(),
                offer_id: None,
            }
        }
    }
}
