//! Discovery / Nearby 页：冰川水滴本机卡 + 冰川雷达 + 在线设备列表（支持拖放文件即发）。

use crate::components::{ascii_divider, avatar, chip, radar};
use crate::engine_bridge::AppHandle;
use crate::mock;
use crate::view::ViewDevice;
use adw::prelude::*;
use std::rc::Rc;

pub fn build(handle: Option<&Rc<AppHandle>>) -> gtk::Widget {
    let root = gtk::Box::new(gtk::Orientation::Horizontal, 16);
    root.set_hexpand(true);
    root.set_vexpand(true);
    root.set_margin_top(18);
    root.set_margin_bottom(18);
    root.set_margin_start(24);
    root.set_margin_end(24);

    // Left: Header + Self Card + Glacier Radar Card
    let left = gtk::Box::new(gtk::Orientation::Vertical, 14);
    left.set_hexpand(true);
    left.set_vexpand(true);

    let hero_row = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    let title = gtk::Label::new(Some(&*t!("discovery.title")));
    title.add_css_class("meshdrop-hero");
    title.set_halign(gtk::Align::Start);
    hero_row.append(&title);

    let spacer = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    spacer.set_hexpand(true);
    hero_row.append(&spacer);
    hero_row.append(&chip::chip(&t!("discovery.visible_chip"), chip::Tone::Lime, false));
    left.append(&hero_row);

    // Self Droplet Card
    let me_card = gtk::Box::new(gtk::Orientation::Horizontal, 14);
    me_card.add_css_class("meshdrop-card");
    me_card.append(&avatar::avatar(
        &t!("common.me"),
        "#38BDF8",
        40,
        avatar::Ring::Lime,
    ));
    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    col.set_valign(gtk::Align::Center);
    col.set_hexpand(true);
    let (me_name, me_meta) = match handle {
        Some(h) => {
            let ip = h.self_ip.borrow().clone().unwrap_or_else(|| "—".into());
            (
                h.engine.display_name.clone(),
                t!(
                    "discovery.me_meta",
                    ip = ip,
                    port = h.engine.listen_port,
                    fp = crate::view::short_fingerprint(&h.engine.identity.fingerprint)
                )
                .to_string(),
            )
        }
        None => {
            let m = mock::me();
            (
                m.name.to_string(),
                t!(
                    "discovery.me_meta_mock",
                    os = m.os,
                    ip = m.ip,
                    fp = m.fingerprint
                )
                .to_string(),
            )
        }
    };
    let nm = gtk::Label::new(Some(&me_name));
    nm.add_css_class("meshdrop-card-title");
    nm.set_halign(gtk::Align::Start);
    col.append(&nm);
    let meta = gtk::Label::new(Some(&me_meta));
    meta.add_css_class("meshdrop-meta");
    meta.set_halign(gtk::Align::Start);
    col.append(&meta);
    me_card.append(&col);
    left.append(&me_card);

    let initial_views: Vec<ViewDevice> = match handle {
        Some(h) => h
            .devices()
            .iter()
            .enumerate()
            .map(|(i, d)| ViewDevice::from_device(d, i))
            .collect(),
        None => mock::devices().iter().map(ViewDevice::from_mock).collect(),
    };

    let radar_card = gtk::Box::new(gtk::Orientation::Vertical, 0);
    radar_card.add_css_class("meshdrop-card");
    radar_card.set_hexpand(true);
    radar_card.set_vexpand(true);

    let self_ip = handle.and_then(|h| h.self_ip.borrow().clone());
    let r = radar::build(&initial_views, None, self_ip);
    r.root.set_size_request(360, 360);
    radar_card.append(&r.root);
    left.append(&radar_card);

    root.append(&left);

    // Right: Nearby Devices Rail (supports drag-and-drop file send + 1-click pair/send)
    let right = gtk::Box::new(gtk::Orientation::Vertical, 12);
    right.set_size_request(330, -1);
    right.set_vexpand(true);

    let devices_div = ascii_divider::build(&t!("discovery.devices_divider", count = initial_views.len()));
    right.append(&devices_div.root);

    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .build();

    let rail_col = gtk::Box::new(gtk::Orientation::Vertical, 8);
    let list_card = gtk::Box::new(gtk::Orientation::Vertical, 6);
    list_card.add_css_class("meshdrop-card");
    list_card.set_visible(!initial_views.is_empty());
    rail_col.append(&list_card);

    let empty_card = build_empty_card();
    empty_card.set_visible(initial_views.is_empty());
    rail_col.append(&empty_card);

    fill_devices(&list_card, &initial_views, handle);
    scroll.set_child(Some(&rail_col));
    right.append(&scroll);

    root.append(&right);

    if let Some(h) = handle {
        let list_clone = list_card.clone();
        let empty_clone = empty_card.clone();
        let radar_handle = r;
        let dev_div_lbl = devices_div.label.clone();
        let h_for_rows = h.clone();
        h.observe(h.engine.devices_rx(), move |devs| {
            let views: Vec<ViewDevice> = devs
                .iter()
                .enumerate()
                .map(|(i, d)| ViewDevice::from_device(d, i))
                .collect();
            fill_devices(&list_clone, &views, Some(&h_for_rows));
            list_clone.set_visible(!views.is_empty());
            empty_clone.set_visible(views.is_empty());
            dev_div_lbl.set_text(&t!("discovery.devices_divider", count = views.len()));
            radar_handle.set_devices(views);
        });
    }

    root.upcast()
}

fn fill_devices(container: &gtk::Box, devs: &[ViewDevice], handle: Option<&Rc<AppHandle>>) {
    while let Some(child) = container.first_child() {
        container.remove(&child);
    }
    for d in devs {
        let row = crate::components::device_row::build_with_handle(d, false, handle);
        container.append(&row);
    }
}

fn build_empty_card() -> gtk::Box {
    let card = gtk::Box::new(gtk::Orientation::Vertical, 6);
    card.add_css_class("meshdrop-card");
    let title = gtk::Label::new(Some(&*t!("discovery.empty_title")));
    title.add_css_class("meshdrop-card-title");
    title.set_halign(gtk::Align::Start);
    card.append(&title);
    let hint = gtk::Label::new(Some(&*t!("discovery.empty_hint")));
    hint.add_css_class("meshdrop-muted");
    hint.set_halign(gtk::Align::Start);
    hint.set_wrap(true);
    hint.set_xalign(0.0);
    card.append(&hint);
    card
}
