//! 主窗口 shell：左侧 Glacier sidebar（导航 + 在线设备列表）+ 中央 Stack + 精简状态栏。

use crate::components::{ascii_divider, avatar, chip, device_row, icon_btn, meshdrop_logo};
use crate::dialogs;
use crate::engine_bridge::{AppHandle, EngineStatus};
use crate::mock;
use crate::notify;
use crate::pages;
use crate::theme;
use crate::view::ViewDevice;
use adw::prelude::*;
use meshdrop_core::history::{HistoryKind, TransferDirection};
use std::cell::RefCell;
use std::collections::HashSet;
use std::rc::Rc;
use uuid::Uuid;

const PAGES: &[(&str, &str)] = &[
    ("discovery", "◎"),
    ("chat",      "✱"),
    ("transfers", "↕"),
    ("clipboard", "▤"),
    ("history",   "◫"),
    ("trust",     "◉"),
    ("settings",  "⚙"),
    ("empty",     "○"),
];

fn nav_label(id: &str) -> String {
    let key = match id {
        "discovery" => "nav.discovery",
        "chat"      => "nav.chat",
        "transfers" => "nav.transfers",
        "clipboard" => "nav.clipboard",
        "history"   => "nav.history",
        "trust"     => "nav.trust",
        "settings"  => "nav.settings",
        "empty"     => "nav.states",
        _ => "nav.discovery",
    };
    t!(key).to_string()
}

pub struct Shell {
    pub window: adw::ApplicationWindow,
    pub stack: gtk::Stack,
}

pub fn build(app: &adw::Application, handle: Option<Rc<AppHandle>>) {
    let shell = build_shell(app, handle);
    shell.window.present();
}

pub fn build_shell(app: &adw::Application, handle: Option<Rc<AppHandle>>) -> Shell {
    theme::install();

    let window = adw::ApplicationWindow::builder()
        .application(app)
        .default_width(1280)
        .default_height(820)
        .title("MeshDrop")
        .icon_name("com.welape.meshdrop.linux")
        .build();

    let toolbar = adw::ToolbarView::new();

    // ── HeaderBar (Native libadwaita window controls + VPN/IP quick popover) ──
    let header = adw::HeaderBar::new();
    header.set_show_start_title_buttons(true);
    header.set_show_end_title_buttons(true);

    let title_pack = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    title_pack.set_halign(gtk::Align::Center);
    title_pack.append(&meshdrop_logo::lockup(22, meshdrop_logo::LogoTone::Dark));

    let has_vpn = handle
        .as_ref()
        .is_some_and(|h| !h.vpn_addresses().is_empty());
    let status_txt = if has_vpn {
        format!("{} · VPN", t!("shell.status_live"))
    } else {
        t!("shell.status_live").to_string()
    };
    let status_chip = chip::chip_with_dot(
        &status_txt,
        chip::Tone::Mute,
        crate::color::EMERALD,
    );
    title_pack.append(&status_chip);
    header.set_title_widget(Some(&title_pack));

    let error_banner = adw::Banner::builder().build();
    error_banner.set_revealed(false);

    let pair_btn = icon_btn::icon_btn(
        &t!("shell.pair_btn"),
        &t!("shell.pair_btn_tip"),
        icon_btn::IconBtnTone::Default,
    );
    let offer_btn = icon_btn::icon_btn(
        &t!("shell.offer_btn"),
        &t!("shell.offer_btn_tip"),
        icon_btn::IconBtnTone::Default,
    );
    let intro_btn = icon_btn::icon_btn(
        &t!("shell.intro_btn"),
        &t!("shell.intro_btn_tip"),
        icon_btn::IconBtnTone::Default,
    );
    let send_btn = icon_btn::icon_btn(
        &t!("shell.send_btn"),
        &t!("shell.send_btn_tip"),
        icon_btn::IconBtnTone::Accent,
    );
    let vpn_btn = build_vpn_menu_button(handle.as_ref());
    header.pack_end(&send_btn);
    header.pack_end(&vpn_btn);
    header.pack_end(&intro_btn);
    header.pack_end(&offer_btn);
    header.pack_end(&pair_btn);

    let theme_btn = icon_btn::icon_btn(
        "☼",
        &t!("shell.theme_btn_tip"),
        icon_btn::IconBtnTone::Default,
    );
    header.pack_start(&theme_btn);

    toolbar.add_top_bar(&header);
    toolbar.add_top_bar(&error_banner);

    // ── Main Content ──
    let body = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    body.set_hexpand(true);
    body.set_vexpand(true);

    let sidebar = build_sidebar(handle.as_ref());
    body.append(&sidebar.root);

    let stack = gtk::Stack::builder()
        .transition_type(gtk::StackTransitionType::Crossfade)
        .transition_duration(150)
        .hexpand(true)
        .vexpand(true)
        .build();

    for (id, _) in PAGES {
        let widget = match *id {
            "discovery" => pages::discovery::build(handle.as_ref()),
            "chat"      => pages::chat::build(handle.as_ref()),
            "transfers" => pages::transfers::build(handle.as_ref()),
            "clipboard" => pages::clipboard::build(handle.as_ref()),
            "history"   => pages::history::build(handle.as_ref()),
            "trust"     => pages::trust::build(handle.as_ref()),
            "settings"  => pages::settings::build(handle.as_ref()),
            "empty"     => pages::empty::build(),
            _ => gtk::Box::new(gtk::Orientation::Vertical, 0).upcast(),
        };
        stack.add_named(&widget, Some(id));
    }
    stack.set_visible_child_name("discovery");

    let stack_rc = stack.clone();
    sidebar.connect_nav(move |id| {
        stack_rc.set_visible_child_name(id);
    });

    body.append(&stack);

    let statusbar = build_statusbar(handle.as_ref());
    let content_col = gtk::Box::new(gtk::Orientation::Vertical, 0);
    content_col.append(&body);
    content_col.append(&statusbar.root);

    toolbar.set_content(Some(&content_col));
    window.set_content(Some(&toolbar));

    // Top bar actions
    let win_for_pair = window.clone();
    let handle_for_pair = handle.clone();
    pair_btn.connect_clicked(move |_| {
        dialogs::pairing::present(&win_for_pair, handle_for_pair.as_ref());
    });
    let win_for_offer = window.clone();
    let handle_for_offer = handle.clone();
    offer_btn.connect_clicked(move |_| {
        dialogs::file_offer::present(&win_for_offer, handle_for_offer.as_ref());
    });
    let win_for_intro = window.clone();
    intro_btn.connect_clicked(move |_| {
        dialogs::onboarding::present(&win_for_intro);
    });

    let app_for_theme = app.clone();
    let cur = Rc::new(RefCell::new(theme::ColorMode::Auto));
    theme_btn.connect_clicked(move |btn| {
        let next = match *cur.borrow() {
            theme::ColorMode::Auto  => theme::ColorMode::Light,
            theme::ColorMode::Light => theme::ColorMode::Dark,
            theme::ColorMode::Dark  => theme::ColorMode::Auto,
        };
        *cur.borrow_mut() = next;
        theme::set_scheme(&app_for_theme, next);
        let glyph = match next {
            theme::ColorMode::Auto  => "☼",
            theme::ColorMode::Light => "☀",
            theme::ColorMode::Dark  => "☾",
        };
        btn.set_label(glyph);
    });

    let win_for_send = window.clone();
    let handle_for_send = handle.clone();
    let stack_for_send = stack.clone();
    send_btn.connect_clicked(move |_| {
        if let Some(h) = handle_for_send.as_ref() {
            if let Some(peer) = h.devices().into_iter().next() {
                let dialog = gtk::FileDialog::builder()
                    .title(t!("chat.pick_file_title").as_ref())
                    .modal(true)
                    .build();
                let h_pick = h.clone();
                let st = stack_for_send.clone();
                dialog.open(Some(&win_for_send), gtk::gio::Cancellable::NONE, move |res| {
                    if let Ok(file) = res {
                        if let Some(path) = file.path() {
                            h_pick.send_file(peer.clone(), path);
                            st.set_visible_child_name("chat");
                        }
                    }
                });
                return;
            }
        }
        dialogs::file_offer::present(&win_for_send, handle_for_send.as_ref());
    });

    if let Some(h) = handle.as_ref() {
        let win_auto = window.clone();
        let h_auto = h.clone();
        h.observe(h.engine.pending_pairings_rx(), move |list| {
            if list.is_empty() {
                return;
            }
            dialogs::pairing::present(&win_auto, Some(&h_auto));
        });

        let win_auto2 = window.clone();
        let h_auto2 = h.clone();
        h.observe(h.engine.pending_offers_rx(), move |list| {
            if list.is_empty() {
                return;
            }
            dialogs::file_offer::present(&win_auto2, Some(&h_auto2));
        });

        {
            let app_c = app.clone();
            let seen: Rc<RefCell<HashSet<Uuid>>> = Rc::new(RefCell::new(
                h.engine
                    .pending_offers_rx()
                    .borrow()
                    .iter()
                    .map(|o| o.id)
                    .collect(),
            ));
            h.observe(h.engine.pending_offers_rx(), move |list| {
                let mut s = seen.borrow_mut();
                for o in list {
                    if s.insert(o.id) {
                        notify::toast(
                            &app_c,
                            &t!("notify.wants_send_file", name = o.peer.name),
                            &o.file_name,
                        );
                    }
                }
            });
        }
        {
            let app_c = app.clone();
            let seen: Rc<RefCell<HashSet<Uuid>>> = Rc::new(RefCell::new(
                h.engine
                    .history_rx()
                    .borrow()
                    .iter()
                    .map(|i| i.id)
                    .collect(),
            ));
            h.observe(h.engine.history_rx(), move |items| {
                let mut s = seen.borrow_mut();
                for it in items {
                    if !s.insert(it.id) {
                        continue;
                    }
                    if !matches!(it.direction, TransferDirection::Incoming) {
                        continue;
                    }
                    match &it.kind {
                        HistoryKind::Text(txt) => notify::toast(&app_c, &it.peer.name, txt),
                        HistoryKind::File { name, .. } => {
                            notify::toast(&app_c, &t!("notify.sent_file", name = it.peer.name), name)
                        }
                    }
                }
            });
        }
        {
            let app_c = app.clone();
            let seen: Rc<RefCell<HashSet<Uuid>>> = Rc::new(RefCell::new(
                h.engine
                    .clipboard_rx()
                    .borrow()
                    .iter()
                    .map(|e| e.id)
                    .collect(),
            ));
            h.observe(h.engine.clipboard_rx(), move |items| {
                let mut s = seen.borrow_mut();
                for e in items {
                    if s.insert(e.id) {
                        notify::toast(
                            &app_c,
                            &t!("notify.pushed_clipboard", name = e.peer_name),
                            &e.content,
                        );
                    }
                }
            });
        }

        match h.status.get() {
            EngineStatus::Starting => {
                error_banner.set_title(&t!("shell.banner_starting"));
                error_banner.set_revealed(true);
            }
            EngineStatus::Running => {
                error_banner.set_revealed(false);
            }
            EngineStatus::Error => {
                error_banner.set_title(&t!("shell.banner_error"));
                error_banner.set_revealed(true);
            }
        }
    } else {
        error_banner.set_revealed(false);
    }

    Shell { window, stack }
}

struct Sidebar {
    root: gtk::Box,
    nav_buttons: Vec<(String, gtk::Button)>,
}

impl Sidebar {
    fn connect_nav<F: Fn(&str) + 'static>(&self, cb: F) {
        let cb = Rc::new(cb);
        let buttons: Vec<(String, gtk::Button)> = self.nav_buttons.clone();
        for (id, btn) in &self.nav_buttons {
            let id = id.clone();
            let cb = cb.clone();
            let all = buttons.clone();
            btn.connect_clicked(move |_| {
                for (_, b) in &all {
                    b.remove_css_class("active");
                }
                if let Some((_, b)) = all.iter().find(|(i, _)| i == &id) {
                    b.add_css_class("active");
                }
                cb(&id);
            });
        }
    }
}

fn build_sidebar(handle: Option<&Rc<AppHandle>>) -> Sidebar {
    let root = gtk::Box::new(gtk::Orientation::Vertical, 10);
    root.add_css_class("meshdrop-sidebar");
    root.set_size_request(248, -1);
    root.set_margin_top(14);
    root.set_margin_bottom(12);

    // Primary Navigation
    let nav = gtk::Box::new(gtk::Orientation::Vertical, 3);
    nav.set_margin_start(10);
    nav.set_margin_end(10);

    let mut nav_buttons: Vec<(String, gtk::Button)> = Vec::new();
    for (id, glyph) in PAGES {
        let row = gtk::Button::new();
        row.add_css_class("meshdrop-nav-row");
        row.set_has_frame(false);
        if *id == "discovery" {
            row.add_css_class("active");
        }

        let inner = gtk::Box::new(gtk::Orientation::Horizontal, 10);
        let g = gtk::Label::new(Some(glyph));
        g.add_css_class("meshdrop-mono");
        g.set_size_request(22, -1);
        inner.append(&g);
        let label = nav_label(id);
        let l = gtk::Label::new(Some(&label));
        l.set_halign(gtk::Align::Start);
        l.set_hexpand(true);
        inner.append(&l);
        row.set_child(Some(&inner));
        nav.append(&row);
        nav_buttons.push(((*id).to_string(), row));
    }
    root.append(&nav);

    // Peers List (accepts direct file drag-and-drop)
    let peer_divider = ascii_divider::build(&t!("shell.peers_divider", count = 0));
    peer_divider.root.set_margin_start(16);
    peer_divider.root.set_margin_end(16);
    peer_divider.root.set_margin_top(8);
    root.append(&peer_divider.root);
    let peer_divider_label = peer_divider.label.clone();

    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .build();
    let dev_list = gtk::Box::new(gtk::Orientation::Vertical, 4);
    dev_list.set_margin_start(10);
    dev_list.set_margin_end(10);
    scroll.set_child(Some(&dev_list));
    root.append(&scroll);

    let dev_list_for_obs = dev_list.clone();
    let divider_for_obs = peer_divider_label.clone();
    if let Some(h) = handle {
        let h_for_drop = h.clone();
        h.observe(h.engine.devices_rx(), move |devs| {
            clear_box(&dev_list_for_obs);
            let views: Vec<ViewDevice> = devs
                .iter()
                .enumerate()
                .map(|(i, d)| ViewDevice::from_device(d, i))
                .collect();
            for v in &views {
                let r = device_row::build_compact_drop(v, false, Some(&h_for_drop));
                dev_list_for_obs.append(&r);
            }
            divider_for_obs.set_text(&t!("shell.peers_divider", count = views.len()));
        });
    } else {
        for (i, d) in mock::devices().iter().enumerate() {
            let v = ViewDevice::from_mock(d);
            let r = device_row::build(&v, i == mock::CHAT_PEER_INDEX);
            dev_list.append(&r);
        }
        peer_divider_label.set_text(&t!("shell.peers_divider", count = mock::devices().len()));
    }

    // Self summary droplet
    let me_row = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    me_row.add_css_class("meshdrop-card-flat");
    me_row.set_margin_start(10);
    me_row.set_margin_end(10);
    me_row.append(&avatar::avatar(
        &t!("common.me"),
        "#38BDF8",
        28,
        avatar::Ring::Lime,
    ));
    let me_col = gtk::Box::new(gtk::Orientation::Vertical, 1);
    let (me_name, me_fp) = if let Some(h) = handle {
        (h.engine.display_name.clone(), crate::view::short_fingerprint(&h.engine.identity.fingerprint))
    } else {
        let m = mock::me();
        (m.name.to_string(), m.fingerprint.to_string())
    };
    let nm = gtk::Label::new(Some(&*t!("shell.me_summary", name = me_name)));
    nm.add_css_class("meshdrop-card-title");
    nm.set_halign(gtk::Align::Start);
    nm.set_ellipsize(gtk::pango::EllipsizeMode::End);
    me_col.append(&nm);
    let fp = gtk::Label::new(Some(&me_fp));
    fp.add_css_class("meshdrop-meta");
    fp.set_halign(gtk::Align::Start);
    fp.set_ellipsize(gtk::pango::EllipsizeMode::End);
    me_col.append(&fp);
    me_col.set_hexpand(true);
    me_row.append(&me_col);
    root.append(&me_row);

    Sidebar { root, nav_buttons }
}

pub fn clear_box(b: &gtk::Box) {
    while let Some(child) = b.first_child() {
        b.remove(&child);
    }
}

struct Statusbar {
    root: gtk::Box,
}

fn build_statusbar(handle: Option<&Rc<AppHandle>>) -> Statusbar {
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    row.add_css_class("meshdrop-statusbar");

    let mk = |s: &str| {
        let l = gtk::Label::new(Some(s));
        l.add_css_class("meshdrop-meta");
        l
    };

    let online_chip = chip::chip_with_dot(
        &t!("shell.statusbar_online"),
        chip::Tone::Mute,
        crate::color::EMERALD,
    );
    row.append(&online_chip);

    let mdns_label = mk("0 peers");
    row.append(&mdns_label);
    row.append(&sep());
    row.append(&mk(&t!("shell.statusbar_transport")));

    if let Some(port) = handle.and_then(|h| h.gateway_port()) {
        row.append(&sep());
        row.append(&mk(&t!("shell.gateway_on", port = port)));
    }

    let sp = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    sp.set_hexpand(true);
    row.append(&sp);

    if let Some(ip) = handle.and_then(|h| h.self_ip.borrow().clone()) {
        row.append(&mk(&ip));
    }

    if let Some(h) = handle {
        let label_clone = mdns_label.clone();
        h.observe(h.engine.devices_rx(), move |devs| {
            label_clone.set_text(&format!("{} peers", devs.len()));
        });
    }

    Statusbar { root: row }
}

fn sep() -> gtk::Label {
    let s = gtk::Label::new(Some("·"));
    s.add_css_class("meshdrop-meta");
    s
}

fn build_vpn_menu_button(handle: Option<&Rc<AppHandle>>) -> gtk::MenuButton {
    let btn = gtk::MenuButton::builder()
        .label("+ VPN / IP")
        .tooltip_text(t!("settings.vpn_add_tip").as_ref())
        .build();
    btn.add_css_class("meshdrop-iconbtn");

    let pop = gtk::Popover::new();
    let col = gtk::Box::new(gtk::Orientation::Vertical, 10);
    col.set_margin_top(12);
    col.set_margin_bottom(12);
    col.set_margin_start(14);
    col.set_margin_end(14);
    col.set_size_request(300, -1);

    let title = gtk::Label::new(Some(&*t!("settings.vpn_divider")));
    title.add_css_class("meshdrop-card-title");
    title.set_halign(gtk::Align::Start);
    col.append(&title);

    let local_vpn_txt = match handle {
        Some(h) => {
            let ips = h.vpn_addresses();
            if ips.is_empty() {
                t!("settings.vpn_none").to_string()
            } else {
                format!("VPN IP: {}", ips.join(", "))
            }
        }
        None => t!("settings.vpn_none").to_string(),
    };
    let local_lbl = gtk::Label::new(Some(&local_vpn_txt));
    local_lbl.add_css_class("meshdrop-meta");
    local_lbl.set_halign(gtk::Align::Start);
    local_lbl.set_selectable(true);
    col.append(&local_lbl);

    let input_row = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    let entry = gtk::Entry::builder()
        .placeholder_text(t!("settings.vpn_placeholder").as_ref())
        .hexpand(true)
        .build();
    input_row.append(&entry);

    let add_btn = gtk::Button::with_label(&t!("settings.vpn_add_btn"));
    add_btn.add_css_class("suggested-action");
    input_row.append(&add_btn);
    col.append(&input_row);

    let saved_box = gtk::Box::new(gtk::Orientation::Vertical, 4);
    col.append(&saved_box);

    if let Some(h) = handle {
        let h_add = h.clone();
        let entry_c = entry.clone();
        let do_add = Rc::new(move || {
            let txt = entry_c.text().trim().to_string();
            if !txt.is_empty() {
                h_add.add_vpn_peer(&txt);
                entry_c.set_text("");
            }
        });
        let d1 = do_add.clone();
        add_btn.connect_clicked(move |_| d1());
        let d2 = do_add;
        entry.connect_activate(move |_| d2());

        let saved_c = saved_box.clone();
        let h_obs = h.clone();
        h.observe(h.vpn_peers_rx(), move |peers| {
            clear_box(&saved_c);
            for p in peers {
                let row = gtk::Box::new(gtk::Orientation::Horizontal, 6);
                let lb = gtk::Label::new(Some(p));
                lb.add_css_class("meshdrop-mono");
                lb.set_halign(gtk::Align::Start);
                lb.set_hexpand(true);
                row.append(&lb);

                let rm = gtk::Button::with_label("×");
                rm.add_css_class("meshdrop-bubble-action");
                let h_rm = h_obs.clone();
                let p_owned = p.clone();
                rm.connect_clicked(move |_| {
                    h_rm.remove_vpn_peer(&p_owned);
                });
                row.append(&rm);
                saved_c.append(&row);
            }
        });
    } else {
        add_btn.set_sensitive(false);
        entry.set_sensitive(false);
    }

    pop.set_child(Some(&col));
    btn.set_popover(Some(&pop));
    btn
}
