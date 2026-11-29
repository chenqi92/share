//! History 页（Glacier Liquid Glass 版）：
//! 支持图片、视频、音频、Markdown/代码文本首段内联直渲预览，以及一键打开/目录/复制操作。

use crate::components::{chip, file_preview, icon_btn};
use crate::engine_bridge::AppHandle;
use crate::mock;
use crate::view::{ViewHistoryKind, ViewHistoryRow};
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

    let title_row = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let title = gtk::Label::new(Some(&*t!("history.title")));
    title.add_css_class("meshdrop-hero");
    title.set_halign(gtk::Align::Start);
    title_row.append(&title);

    let sp = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    sp.set_hexpand(true);
    title_row.append(&sp);

    let count_chip = chip::chip(&t!("history.chip_all", count = 0), chip::Tone::Ink, false);
    title_row.append(&count_chip);

    let clear_btn = icon_btn::icon_btn(
        &t!("history.clear_btn"),
        &t!("history.clear_btn_tip"),
        icon_btn::IconBtnTone::Danger,
    );
    title_row.append(&clear_btn);
    root.append(&title_row);

    if let Some(h) = handle {
        let h_c = h.clone();
        clear_btn.connect_clicked(move |_| {
            h_c.clear_history();
        });
    } else {
        clear_btn.set_sensitive(false);
    }

    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .build();
    let list = gtk::Box::new(gtk::Orientation::Vertical, 10);

    let empty_card = build_empty_card();
    list.append(&empty_card);

    scroll.set_child(Some(&list));
    root.append(&scroll);

    let initial: Vec<ViewHistoryRow> = match handle {
        Some(h) => h.history().iter().map(ViewHistoryRow::from_item).collect(),
        None => mock::history().iter().map(view_from_mock).collect(),
    };
    fill_history(&list, &empty_card, &initial);
    count_chip.set_text(&t!("history.chip_all", count = initial.len()));

    if let Some(h) = handle {
        let list_c = list.clone();
        let empty_c = empty_card.clone();
        let count_c = count_chip.clone();
        h.observe(h.engine.history_rx(), move |items| {
            let views: Vec<ViewHistoryRow> = items.iter().map(ViewHistoryRow::from_item).collect();
            fill_history(&list_c, &empty_c, &views);
            count_c.set_text(&t!("history.chip_all", count = views.len()));
        });
    }

    root.upcast()
}

fn fill_history(list: &gtk::Box, empty: &gtk::Box, rows: &[ViewHistoryRow]) {
    while let Some(child) = list.first_child() {
        list.remove(&child);
    }
    if rows.is_empty() {
        list.append(empty);
        return;
    }
    for r in rows {
        list.append(&history_card(r));
    }
}

fn history_card(item: &ViewHistoryRow) -> gtk::Box {
    let card = gtk::Box::new(gtk::Orientation::Horizontal, 14);
    card.add_css_class("meshdrop-card");

    let arrow_chip = match item.dir {
        mock::Dir::In => chip::chip(&t!("history.in"), chip::Tone::Sky, true),
        mock::Dir::Out => chip::chip(&t!("history.out"), chip::Tone::Flame, true),
    };
    arrow_chip.set_valign(gtk::Align::Start);
    card.append(&arrow_chip);

    let body_col = gtk::Box::new(gtk::Orientation::Vertical, 8);
    body_col.set_hexpand(true);

    match &item.kind {
        ViewHistoryKind::Text(content) => {
            body_col.append(&crate::components::rich_markdown::build_message_content(
                content, 54,
            ));
        }
        ViewHistoryKind::File {
            name,
            size,
            ext,
            progress,
            local_path,
        } => {
            body_col.append(&file_preview::build_rich_file_card(
                name,
                size,
                ext,
                *progress,
                local_path.as_deref(),
            ));
        }
    }
    card.append(&body_col);

    let meta_col = gtk::Box::new(gtk::Orientation::Vertical, 4);
    meta_col.set_valign(gtk::Align::Start);
    meta_col.set_halign(gtk::Align::End);

    let peer = gtk::Label::new(Some(&item.peer));
    peer.add_css_class("meshdrop-card-title");
    peer.set_halign(gtk::Align::End);
    meta_col.append(&peer);

    let time = gtk::Label::new(Some(&item.time));
    time.add_css_class("meshdrop-meta");
    time.set_halign(gtk::Align::End);
    meta_col.append(&time);

    let (status_key, status_tone) = match item.status {
        mock::HistoryStatus::Done => ("history.status_done", chip::Tone::Lime),
        mock::HistoryStatus::Transferring => ("history.status_transferring", chip::Tone::Flame),
        mock::HistoryStatus::Queued => ("history.status_queued", chip::Tone::Outline),
        mock::HistoryStatus::Failed => ("history.status_failed", chip::Tone::Error),
    };
    let status_chip = chip::chip(&t!(status_key), status_tone, true);
    status_chip.set_halign(gtk::Align::End);
    meta_col.append(&status_chip);

    card.append(&meta_col);
    card
}

fn build_empty_card() -> gtk::Box {
    let card = gtk::Box::new(gtk::Orientation::Vertical, 4);
    card.add_css_class("meshdrop-card");
    let title = gtk::Label::new(Some(&*t!("history.empty_title")));
    title.add_css_class("meshdrop-card-title");
    title.set_halign(gtk::Align::Start);
    card.append(&title);
    let hint = gtk::Label::new(Some(&*t!("history.empty_hint")));
    hint.add_css_class("meshdrop-muted");
    hint.set_halign(gtk::Align::Start);
    hint.set_wrap(true);
    card.append(&hint);
    card
}

fn view_from_mock(m: &mock::HistoryRow) -> ViewHistoryRow {
    let kind = match &m.kind {
        mock::HistoryKind::Text { content } => ViewHistoryKind::Text((*content).to_string()),
        mock::HistoryKind::File {
            name,
            size,
            ext,
            progress,
        } => ViewHistoryKind::File {
            name: (*name).to_string(),
            size: (*size).to_string(),
            ext: (*ext).to_string(),
            progress: *progress,
            local_path: None,
        },
        mock::HistoryKind::Image { count } => {
            ViewHistoryKind::Text(t!("history.images_count", count = count).to_string())
        }
    };
    ViewHistoryRow {
        id: m.id.to_string(),
        dir: m.dir,
        peer: m.peer.to_string(),
        time: m.time.to_string(),
        kind,
        status: m.status,
    }
}
