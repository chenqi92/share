//! Trust Manager 页（Glacier Liquid Glass 版）：精简信任设备卡片列表。

use crate::components::{avatar, chip, icon_btn};
use crate::engine_bridge::AppHandle;
use crate::mock;
use crate::view::ViewTrustEntry;
use adw::prelude::*;
use std::rc::Rc;

pub fn build(handle: Option<&Rc<AppHandle>>) -> gtk::Widget {
    let root = gtk::Box::new(gtk::Orientation::Vertical, 14);
    root.set_margin_top(18);
    root.set_margin_bottom(18);
    root.set_margin_start(24);
    root.set_margin_end(24);
    root.set_hexpand(true);
    root.set_vexpand(true);

    let title_row = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    let title = gtk::Label::new(Some(&*t!("trust.title")));
    title.add_css_class("meshdrop-hero");
    title.set_halign(gtk::Align::Start);
    title_row.append(&title);
    let sp = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    sp.set_hexpand(true);
    title_row.append(&sp);
    let count_chip = chip::chip(&t!("trust.count_chip", count = 0), chip::Tone::Lime, false);
    title_row.append(&count_chip);
    root.append(&title_row);

    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .build();
    let list = gtk::Box::new(gtk::Orientation::Vertical, 10);
    scroll.set_child(Some(&list));
    root.append(&scroll);

    let entries: Vec<ViewTrustEntry> = match handle {
        Some(h) => h
            .engine
            .trust_store
            .snapshot()
            .iter()
            .map(ViewTrustEntry::from_record)
            .collect(),
        None => mock::trust()
            .iter()
            .map(|t| ViewTrustEntry {
                who: t.who.to_string(),
                device_name: t.device_name.to_string(),
                fingerprint: t.fingerprint.to_string(),
                fingerprint_full: t.fingerprint.replace([' ', '·'], "").to_lowercase(),
                paired_at: t.paired_at.to_string(),
                last_seen: t.last_seen.to_string(),
            })
            .collect(),
    };
    count_chip.set_text(&t!("trust.count_chip", count = entries.len()));
    fill_trust(&list, &entries, handle, &count_chip);

    if let Some(h) = handle {
        let list_c = list.clone();
        let h_c = h.clone();
        let chip_c = count_chip.clone();
        h.observe(h.engine.devices_rx(), move |_| {
            let snap: Vec<ViewTrustEntry> = h_c
                .engine
                .trust_store
                .snapshot()
                .iter()
                .map(ViewTrustEntry::from_record)
                .collect();
            chip_c.set_text(&t!("trust.count_chip", count = snap.len()));
            fill_trust(&list_c, &snap, Some(&h_c), &chip_c);
        });
    }

    root.upcast()
}

fn fill_trust(
    list: &gtk::Box,
    entries: &[ViewTrustEntry],
    handle: Option<&Rc<AppHandle>>,
    count_chip: &gtk::Label,
) {
    while let Some(child) = list.first_child() {
        list.remove(&child);
    }
    if entries.is_empty() {
        let card = gtk::Box::new(gtk::Orientation::Vertical, 4);
        card.add_css_class("meshdrop-card");
        let t = gtk::Label::new(Some(&*t!("trust.empty_title")));
        t.add_css_class("meshdrop-card-title");
        t.set_halign(gtk::Align::Start);
        card.append(&t);
        let h = gtk::Label::new(Some(&*t!("trust.empty_hint")));
        h.add_css_class("meshdrop-muted");
        h.set_halign(gtk::Align::Start);
        h.set_wrap(true);
        card.append(&h);
        list.append(&card);
        return;
    }
    for entry in entries {
        list.append(&trust_row(entry, handle, list, count_chip));
    }
}

fn trust_row(
    entry: &ViewTrustEntry,
    handle: Option<&Rc<AppHandle>>,
    list: &gtk::Box,
    count_chip: &gtk::Label,
) -> gtk::Box {
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 14);
    row.add_css_class("meshdrop-trust-row");

    row.append(&avatar::avatar(
        &crate::view::initials_of(&entry.who),
        seed_color(&entry.who),
        36,
        avatar::Ring::None,
    ));

    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    col.set_valign(gtk::Align::Center);
    col.set_hexpand(true);
    let who = gtk::Label::new(Some(&entry.device_name));
    who.add_css_class("meshdrop-card-title");
    who.set_halign(gtk::Align::Start);
    col.append(&who);

    let fp = gtk::Label::new(Some(&entry.fingerprint));
    fp.add_css_class("meshdrop-mono");
    fp.add_css_class("meshdrop-muted");
    fp.set_halign(gtk::Align::Start);
    fp.set_selectable(true);
    col.append(&fp);
    row.append(&col);

    let meta_col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    meta_col.set_valign(gtk::Align::Center);
    meta_col.set_halign(gtk::Align::End);
    let last = gtk::Label::new(Some(&entry.last_seen));
    last.add_css_class("meshdrop-meta");
    last.set_halign(gtk::Align::End);
    meta_col.append(&last);
    let paired = gtk::Label::new(Some(&entry.paired_at));
    paired.add_css_class("meshdrop-meta");
    paired.set_halign(gtk::Align::End);
    meta_col.append(&paired);
    row.append(&meta_col);

    let btn = icon_btn::icon_btn(
        &t!("trust.revoke_btn"),
        &t!("trust.revoke_btn_tip"),
        icon_btn::IconBtnTone::Danger,
    );
    btn.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        let h_c = h.clone();
        let fp_full = entry.fingerprint_full.clone();
        let list_c = list.clone();
        let chip_c = count_chip.clone();
        btn.connect_clicked(move |_| {
            h_c.engine.trust_store.revoke(&fp_full);
            let snap: Vec<ViewTrustEntry> = h_c
                .engine
                .trust_store
                .snapshot()
                .iter()
                .map(ViewTrustEntry::from_record)
                .collect();
            chip_c.set_text(&t!("trust.count_chip", count = snap.len()));
            fill_trust(&list_c, &snap, Some(&h_c), &chip_c);
        });
    }
    row.append(&btn);

    row
}

fn seed_color(who: &str) -> &str {
    crate::view::palette_color(who.bytes().map(|b| b as usize).sum())
}
