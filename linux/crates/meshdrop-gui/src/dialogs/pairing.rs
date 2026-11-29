//! Pairing 弹窗（Glacier Liquid Glass 版）：
//! 突出「信任并连接」一键主操作，去除冗余三步教程与 ASCII 噪音。

use crate::components::{avatar, chip};
use crate::engine_bridge::AppHandle;
use crate::mock;
use adw::prelude::*;
use meshdrop_core::PairingDecision;
use std::rc::Rc;
use uuid::Uuid;

struct PairingView {
    title: String,
    device_name: String,
    initials: String,
    code: String,
    fingerprint_full: String,
    pairing_id: Option<Uuid>,
}

pub fn present(parent: &impl IsA<gtk::Window>, handle: Option<&Rc<AppHandle>>) -> adw::Window {
    let view = build_view(handle);

    let win = adw::Window::builder()
        .transient_for(parent)
        .modal(true)
        .title(t!("pairing.window_title").as_ref())
        .default_width(480)
        .default_height(460)
        .build();

    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&adw::HeaderBar::new());

    let root = gtk::Box::new(gtk::Orientation::Vertical, 16);
    root.set_margin_top(16);
    root.set_margin_bottom(22);
    root.set_margin_start(24);
    root.set_margin_end(24);

    let title = gtk::Label::new(Some(&view.title));
    title.add_css_class("meshdrop-hero");
    title.set_halign(gtk::Align::Start);
    root.append(&title);

    // Peer Droplet Card
    let card = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    card.add_css_class("meshdrop-card");
    card.append(&avatar::avatar(
        &view.initials,
        "#7DD3FC",
        44,
        avatar::Ring::Lime,
    ));
    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    col.set_valign(gtk::Align::Center);
    col.set_hexpand(true);
    let nm = gtk::Label::new(Some(&view.device_name));
    nm.add_css_class("meshdrop-card-title");
    nm.set_halign(gtk::Align::Start);
    col.append(&nm);
    card.append(&col);
    let chip_id = chip::chip(&t!("pairing.chip"), chip::Tone::Outline, true);
    chip_id.set_valign(gtk::Align::Center);
    card.append(&chip_id);
    root.append(&card);

    // Verification Code & Fingerprint Droplet Card
    let verify_card = gtk::Box::new(gtk::Orientation::Vertical, 12);
    verify_card.add_css_class("meshdrop-card");

    let code = gtk::Label::new(None);
    code.add_css_class("meshdrop-display");
    code.add_css_class("meshdrop-mono");
    code.set_halign(gtk::Align::Center);
    code.set_markup(&format!(
        "<span font_family=\"Geist Mono\" font_weight=\"700\" size=\"30000\" letter_spacing=\"700\">{}</span>",
        glib::markup_escape_text(&view.code)
    ));
    verify_card.append(&code);

    let fp = gtk::Label::new(Some(&view.fingerprint_full));
    fp.add_css_class("meshdrop-mono");
    fp.add_css_class("meshdrop-muted");
    fp.set_wrap(true);
    fp.set_justify(gtk::Justification::Center);
    fp.set_halign(gtk::Align::Center);
    fp.set_max_width_chars(44);
    fp.set_selectable(true);
    verify_card.append(&fp);

    root.append(&verify_card);

    let spacer = gtk::Box::new(gtk::Orientation::Vertical, 0);
    spacer.set_vexpand(true);
    root.append(&spacer);

    // Streamlined Actions: Reject / Allow Once / Primary "信任并连接"
    let btn_row = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    btn_row.set_margin_top(6);

    let reject = gtk::Button::with_label(&t!("pairing.reject_btn"));
    reject.add_css_class("destructive-action");

    let sp = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    sp.set_hexpand(true);

    let once = gtk::Button::with_label(&t!("pairing.once_btn"));
    once.add_css_class("meshdrop-pill-btn");

    let trust = gtk::Button::with_label(&t!("pairing.trust_btn"));
    trust.add_css_class("suggested-action");

    btn_row.append(&reject);
    btn_row.append(&sp);
    btn_row.append(&once);
    btn_row.append(&trust);
    root.append(&btn_row);

    toolbar.set_content(Some(&root));
    win.set_content(Some(&toolbar));
    win.set_default_widget(Some(&trust));

    let pid = view.pairing_id;
    let h_for_buttons = handle.cloned();

    let win_c = win.clone();
    let h_c = h_for_buttons.clone();
    reject.connect_clicked(move |_| {
        if let (Some(h), Some(id)) = (&h_c, pid) {
            h.respond_pairing(id, PairingDecision::Reject);
        }
        win_c.close();
    });
    let win_c = win.clone();
    let h_c = h_for_buttons.clone();
    once.connect_clicked(move |_| {
        if let (Some(h), Some(id)) = (&h_c, pid) {
            h.respond_pairing(id, PairingDecision::AllowOnce);
        }
        win_c.close();
    });
    let win_c = win.clone();
    let h_c = h_for_buttons.clone();
    trust.connect_clicked(move |_| {
        if let (Some(h), Some(id)) = (&h_c, pid) {
            h.respond_pairing(id, PairingDecision::Trust);
        }
        win_c.close();
    });

    win.present();
    win
}

fn build_view(handle: Option<&Rc<AppHandle>>) -> PairingView {
    match handle.and_then(|h| h.pending_pairings().into_iter().next()) {
        Some(p) => PairingView {
            title: t!("pairing.title").to_string(),
            device_name: p.peer.name.clone(),
            initials: crate::view::initials_of(&p.peer.name),
            code: short_code(&p.peer.fingerprint),
            fingerprint_full: p.peer.human_fingerprint(),
            pairing_id: Some(p.id),
        },
        None => {
            let m = mock::pending_pairing();
            PairingView {
                title: t!("pairing.title").to_string(),
                device_name: m.device_name.to_string(),
                initials: "LL".into(),
                code: "ZX-8K-L7".into(),
                fingerprint_full: m.fingerprint.to_string(),
                pairing_id: None,
            }
        }
    }
}

fn short_code(fp: &str) -> String {
    let cleaned: String = fp
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .take(6)
        .flat_map(char::to_uppercase)
        .collect();
    if cleaned.len() >= 6 {
        format!("{}-{}-{}", &cleaned[0..2], &cleaned[2..4], &cleaned[4..6])
    } else {
        cleaned
    }
}
