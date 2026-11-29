//! TransferRow：文件 icon + name + size + 状态行 + 进度条 + speed/eta + 一键打开操作。

use crate::components::{chip, file_chip, file_preview};
use crate::mock::TransferState;
use crate::view::ViewTransferRow;
use adw::prelude::*;

fn state_label(s: TransferState) -> String {
    let key = match s {
        TransferState::Done => "state.done",
        TransferState::Sending => "state.sending",
        TransferState::Receiving => "state.receiving",
        TransferState::Queued => "state.queued",
        TransferState::Failed => "state.failed",
    };
    t!(key).to_string()
}

pub fn row(
    item: &ViewTransferRow,
    on_cancel: Option<Box<dyn Fn(uuid::Uuid) + 'static>>,
    on_retry: Option<Box<dyn Fn(uuid::Uuid) + 'static>>,
) -> gtk::Box {
    let card = gtk::Box::new(gtk::Orientation::Vertical, 8);
    card.add_css_class("meshdrop-card");

    let top = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    top.set_valign(gtk::Align::Center);
    top.append(&file_chip::chip(&item.name, &item.size, &item.ext, None));

    let state_box = gtk::Box::new(gtk::Orientation::Vertical, 4);
    state_box.set_halign(gtk::Align::End);
    state_box.set_valign(gtk::Align::Center);
    let state_tone = match item.state {
        TransferState::Done => chip::Tone::Lime,
        TransferState::Sending => chip::Tone::Flame,
        TransferState::Receiving => chip::Tone::Sky,
        TransferState::Queued => chip::Tone::Outline,
        TransferState::Failed => chip::Tone::Error,
    };
    let glyph_label = format!("{} {}", item.state.glyph(), state_label(item.state));
    let state_top = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    state_top.set_halign(gtk::Align::End);
    state_top.append(&chip::chip(&glyph_label, state_tone, true));

    let is_active = matches!(item.state, TransferState::Sending | TransferState::Receiving);
    if is_active {
        if let Some(cb) = on_cancel {
            let btn = gtk::Button::from_icon_name("window-close-symbolic");
            btn.set_tooltip_text(Some(t!("transfers.cancel_tip").as_ref()));
            btn.add_css_class("flat");
            btn.add_css_class("circular");
            let hid = item.id;
            btn.connect_clicked(move |_| cb(hid));
            state_top.append(&btn);
        }
    }
    if matches!(item.state, TransferState::Failed) {
        if let Some(cb) = on_retry {
            let btn = gtk::Button::with_label(t!("common.retry").as_ref());
            btn.set_tooltip_text(Some(t!("transfers.retry_tip").as_ref()));
            btn.add_css_class("meshdrop-bubble-action");
            let hid = item.id;
            btn.connect_clicked(move |_| cb(hid));
            state_top.append(&btn);
        }
    }
    if matches!(item.state, TransferState::Done) {
        if let Some(path) = item.saved_path.clone().filter(|p| p.exists()) {
            let open_btn = gtk::Button::with_label(&t!("common.open"));
            open_btn.add_css_class("meshdrop-bubble-action");
            let p_open = path.clone();
            open_btn.connect_clicked(move |_| file_preview::open_path(&p_open));
            state_top.append(&open_btn);

            let reveal_btn = gtk::Button::with_label(&t!("common.open_folder"));
            reveal_btn.add_css_class("meshdrop-bubble-action");
            reveal_btn.connect_clicked(move |_| file_preview::open_parent_folder(&path));
            state_top.append(&reveal_btn);
        }
    }
    state_box.append(&state_top);

    let arrow = gtk::Label::new(Some(&format!("{}  →  {}", item.from, item.to)));
    arrow.add_css_class("meshdrop-meta");
    arrow.set_halign(gtk::Align::End);
    state_box.append(&arrow);

    let spacer = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    spacer.set_hexpand(true);
    top.append(&spacer);
    top.append(&state_box);
    card.append(&top);

    let bottom = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let bar = gtk::ProgressBar::new();
    bar.set_fraction(item.progress as f64 / 100.0);
    bar.add_css_class(item.state.css_class());
    bar.set_hexpand(true);
    bar.set_valign(gtk::Align::Center);
    bottom.append(&bar);

    let is_failed = matches!(item.state, TransferState::Failed);
    let failed_fallback = t!("transfers.failed_fallback");
    let meta_str = if is_failed {
        format!(
            "× {}",
            item.fail_reason
                .as_deref()
                .unwrap_or(failed_fallback.as_ref())
        )
    } else {
        match (item.speed.as_deref(), item.eta.as_deref(), item.progress) {
            (Some(sp), Some(eta), _) => format!("{}  ·  ETA {}  ·  {}%", sp, eta, item.progress),
            (None, Some(eta), 100) => format!("✓ {}  ·  {}", state_label(item.state), eta),
            (None, None, 0) => t!("transfers.queued").to_string(),
            _ => format!("{}%", item.progress),
        }
    };
    let meta = gtk::Label::new(Some(&meta_str));
    meta.add_css_class("meshdrop-meta");
    if is_failed {
        meta.add_css_class("meshdrop-error");
    }
    meta.set_width_chars(28);
    meta.set_xalign(1.0);
    bottom.append(&meta);
    card.append(&bottom);

    card
}
