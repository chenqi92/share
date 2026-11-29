//! Transfers 页（Glacier Liquid Glass 版）：吞吐速率图 + 任务列表。

use crate::components::{chip, speed_chart, transfer_row};
use crate::engine_bridge::AppHandle;
use crate::mock;
use crate::view::ViewTransferRow;
use adw::prelude::*;
use std::cell::RefCell;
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
    let title = gtk::Label::new(Some(&*t!("transfers.title")));
    title.add_css_class("meshdrop-hero");
    title.set_halign(gtk::Align::Start);
    title_row.append(&title);
    let spacer = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    spacer.set_hexpand(true);
    title_row.append(&spacer);
    let active_chip = chip::chip(&t!("transfers.active_divider", count = 0), chip::Tone::Flame, false);
    title_row.append(&active_chip);
    root.append(&title_row);

    let chart_card = gtk::Box::new(gtk::Orientation::Vertical, 8);
    chart_card.add_css_class("meshdrop-card");
    let head_row = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    let head = gtk::Label::new(Some(&*t!("transfers.session_head")));
    head.add_css_class("meshdrop-card-title");
    head.set_halign(gtk::Align::Start);
    head_row.append(&head);
    let sp = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    sp.set_hexpand(true);
    head_row.append(&sp);
    let legend_up = gtk::Label::new(Some("↑ —"));
    legend_up.add_css_class("meshdrop-meta");
    legend_up.add_css_class("meshdrop-legend-up");
    let legend_down = gtk::Label::new(Some("↓ —"));
    legend_down.add_css_class("meshdrop-meta");
    legend_down.add_css_class("meshdrop-legend-down");
    let legend_total = gtk::Label::new(Some(&*t!("transfers.legend_total_zero")));
    legend_total.add_css_class("meshdrop-meta");
    head_row.append(&legend_up);
    head_row.append(&legend_down);
    head_row.append(&legend_total);
    chart_card.append(&head_row);

    let chart_data: speed_chart::ChartData = Rc::new(RefCell::new(if handle.is_some() {
        (Vec::new(), Vec::new())
    } else {
        (mock::UPLOAD_BARS.to_vec(), mock::DOWNLOAD_BARS.to_vec())
    }));
    let chart = speed_chart::chart_shared(chart_data.clone(), 600, 120);
    chart_card.append(&chart);
    root.append(&chart_card);

    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .build();
    let list = gtk::Box::new(gtk::Orientation::Vertical, 10);
    let empty_card = empty_card();
    list.append(&empty_card);
    scroll.set_child(Some(&list));
    root.append(&scroll);

    let me_name = handle
        .map(|h| h.engine.display_name.clone())
        .unwrap_or_else(|| mock::me().name.to_string());

    let build = {
        let me_name = me_name.clone();
        move |handle: Option<&Rc<AppHandle>>| -> Vec<ViewTransferRow> {
            match handle {
                Some(h) => {
                    let history = h.history();
                    let metrics = h.engine.transfer_metrics_rx().borrow().clone();
                    history
                        .iter()
                        .filter_map(|item| {
                            ViewTransferRow::from_history_with_metrics(
                                item,
                                &me_name,
                                metrics.get(&item.id),
                            )
                        })
                        .collect()
                }
                None => mock::transfers()
                    .iter()
                    .map(|t| ViewTransferRow {
                        id: uuid::Uuid::nil(),
                        name: t.name.to_string(),
                        size: t.size.to_string(),
                        ext: t.ext.to_string(),
                        from: t.from.to_string(),
                        to: t.to.to_string(),
                        progress: t.progress,
                        state: t.state,
                        speed: t.speed.map(str::to_string),
                        eta: t.eta.map(str::to_string),
                        saved_path: None,
                        fail_reason: None,
                    })
                    .collect(),
            }
        }
    };

    let initial = build(handle);
    fill_transfers(&list, &empty_card, &initial, handle.cloned());
    active_chip.set_text(&t!(
        "transfers.active_divider",
        count = initial.iter().filter(|t| !is_terminal(t)).count()
    ));

    if let Some(h) = handle {
        {
            let list_c = list.clone();
            let empty_c = empty_card.clone();
            let chip_c = active_chip.clone();
            let build_c = build.clone();
            let handle_c = h.clone();
            h.observe(h.engine.history_rx(), move |_items| {
                let views = build_c(Some(&handle_c));
                let active = views.iter().filter(|t| !is_terminal(t)).count();
                chip_c.set_text(&t!("transfers.active_divider", count = active));
                fill_transfers(&list_c, &empty_c, &views, Some(handle_c.clone()));
            });
        }
        {
            let list_c = list.clone();
            let empty_c = empty_card.clone();
            let build_c = build.clone();
            let handle_c = h.clone();
            h.observe(h.engine.transfer_metrics_rx(), move |_m| {
                let views = build_c(Some(&handle_c));
                fill_transfers(&list_c, &empty_c, &views, Some(handle_c.clone()));
            });
        }
        {
            let area_c = chart.clone();
            let data_c = chart_data.clone();
            h.observe(h.engine.throughput_rx(), move |tp| {
                let up: Vec<u32> = tp.up.iter().map(|v| v.round().max(0.0) as u32).collect();
                let down: Vec<u32> = tp.down.iter().map(|v| v.round().max(0.0) as u32).collect();
                *data_c.borrow_mut() = (up, down);
                area_c.queue_draw();
            });
        }
        {
            let legend_up = legend_up.clone();
            let legend_down = legend_down.clone();
            let legend_total = legend_total.clone();
            let handle_c = h.clone();
            let refresh =
                move || refresh_session_legend(&handle_c, &legend_up, &legend_down, &legend_total);
            refresh();
            let refresh_clone = refresh.clone();
            h.observe(h.engine.history_rx(), move |_| refresh_clone());
            h.observe(h.engine.transfer_metrics_rx(), move |_| refresh());
        }
    }

    root.upcast()
}

fn refresh_session_legend(
    handle: &Rc<AppHandle>,
    legend_up: &gtk::Label,
    legend_down: &gtk::Label,
    legend_total: &gtk::Label,
) {
    use meshdrop_core::history::{HistoryKind, TransferDirection, TransferStatus};
    let history = handle.history();
    let metrics = handle.engine.transfer_metrics_rx().borrow().clone();

    let mut total: u64 = 0;
    let mut up_bps: f64 = 0.0;
    let mut down_bps: f64 = 0.0;
    for h in &history {
        if let HistoryKind::File { size, .. } = &h.kind {
            total += *size;
        }
        if matches!(h.status, TransferStatus::Transferring { .. }) {
            if let Some(m) = metrics.get(&h.id) {
                match h.direction {
                    TransferDirection::Outgoing => up_bps += m.bytes_per_sec,
                    TransferDirection::Incoming => down_bps += m.bytes_per_sec,
                }
            }
        }
    }
    legend_up.set_text(&format!("↑ {}", format_bps(up_bps)));
    legend_down.set_text(&format!("↓ {}", format_bps(down_bps)));
    legend_total.set_text(&t!(
        "transfers.legend_total",
        size = meshdrop_core::history::format_bytes(total)
    ));
}

fn format_bps(bps: f64) -> String {
    if bps <= 1.0 {
        return "—".into();
    }
    if bps < 1024.0 {
        return format!("{:.0} B/s", bps);
    }
    if bps < 1024.0 * 1024.0 {
        return format!("{:.1} KB/s", bps / 1024.0);
    }
    format!("{:.1} MB/s", bps / 1024.0 / 1024.0)
}

fn fill_transfers(
    list: &gtk::Box,
    empty: &gtk::Box,
    rows: &[ViewTransferRow],
    handle: Option<Rc<AppHandle>>,
) {
    while let Some(child) = list.first_child() {
        list.remove(&child);
    }
    if rows.is_empty() {
        list.append(empty);
        return;
    }
    for r in rows {
        let cancel_cb: Option<Box<dyn Fn(uuid::Uuid) + 'static>> = handle.as_ref().map(|h| {
            let h = h.clone();
            Box::new(move |hid: uuid::Uuid| h.engine.cancel_transfer(hid))
                as Box<dyn Fn(uuid::Uuid) + 'static>
        });
        let retry_cb: Option<Box<dyn Fn(uuid::Uuid) + 'static>> = handle.as_ref().map(|h| {
            let h = h.clone();
            Box::new(move |hid: uuid::Uuid| h.engine.retry_transfer(hid))
                as Box<dyn Fn(uuid::Uuid) + 'static>
        });
        list.append(&transfer_row::row(r, cancel_cb, retry_cb));
    }
}

fn is_terminal(t: &ViewTransferRow) -> bool {
    matches!(
        t.state,
        crate::mock::TransferState::Done
            | crate::mock::TransferState::Failed
            | crate::mock::TransferState::Queued
    )
}

fn empty_card() -> gtk::Box {
    let card = gtk::Box::new(gtk::Orientation::Vertical, 4);
    card.add_css_class("meshdrop-card");
    let t = gtk::Label::new(Some(&*t!("transfers.empty_title")));
    t.add_css_class("meshdrop-card-title");
    t.set_halign(gtk::Align::Start);
    card.append(&t);
    let h = gtk::Label::new(Some(&*t!("transfers.empty_hint")));
    h.add_css_class("meshdrop-muted");
    h.set_halign(gtk::Align::Start);
    h.set_wrap(true);
    card.append(&h);
    card
}
