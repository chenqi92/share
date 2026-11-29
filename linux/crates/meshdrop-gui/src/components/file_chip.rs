//! FileChip：冰川玻璃纸样 icon + 文件名 + 大小（可选进度）。

use super::text;
use adw::prelude::*;

pub fn chip(name: &str, size: &str, ext: &str, progress: Option<u32>) -> gtk::Box {
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    row.set_valign(gtk::Align::Center);

    let icon = paper_icon(ext, 38, 46);
    row.append(&icon);

    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    col.set_hexpand(true);
    col.set_valign(gtk::Align::Center);

    let nm = gtk::Label::new(Some(name));
    nm.set_halign(gtk::Align::Start);
    nm.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
    nm.add_css_class("meshdrop-card-title");
    col.append(&nm);

    let sub = gtk::Label::new(Some(size));
    sub.set_halign(gtk::Align::Start);
    sub.add_css_class("meshdrop-meta");
    col.append(&sub);

    if let Some(p) = progress {
        let bar = gtk::ProgressBar::new();
        bar.set_fraction(p as f64 / 100.0);
        bar.set_hexpand(true);
        col.append(&bar);
    }
    row.append(&col);
    row
}

pub fn paper_icon(ext: &str, w: i32, h: i32) -> gtk::DrawingArea {
    let area = gtk::DrawingArea::builder().content_width(w).content_height(h).build();
    let ext_up: String = ext.to_uppercase().chars().take(5).collect();
    let (r, g, b) = ext_color(ext);
    area.set_draw_func(move |_, cr, w, h| {
        let dark = crate::color::is_dark();
        let pad = 1.5;
        let fold = 9.0;
        let rw = w as f64 - pad * 2.0;
        let rh = h as f64 - pad * 2.0;
        let x = pad;
        let y = pad;

        cr.new_path();
        cr.move_to(x, y);
        cr.line_to(x + rw - fold, y);
        cr.line_to(x + rw, y + fold);
        cr.line_to(x + rw, y + rh);
        cr.line_to(x, y + rh);
        cr.close_path();
        if dark {
            cr.set_source_rgba(0.10, 0.18, 0.30, 0.92);
        } else {
            cr.set_source_rgba(0.97, 0.99, 1.0, 0.96);
        }
        cr.fill_preserve().ok();
        if dark {
            cr.set_source_rgba(1.0, 1.0, 1.0, 0.22);
        } else {
            cr.set_source_rgba(0.06, 0.25, 0.45, 0.22);
        }
        cr.set_line_width(1.0);
        cr.stroke().ok();

        // Fold triangle
        cr.new_path();
        cr.move_to(x + rw - fold, y);
        cr.line_to(x + rw, y + fold);
        cr.line_to(x + rw - fold, y + fold);
        cr.close_path();
        cr.set_source_rgba(r, g, b, 0.22);
        cr.fill().ok();

        // Extension badge
        let tag_h = 13.0;
        let ty = y + rh - tag_h - 4.0;
        let tx = x + 3.5;
        let tw = rw - 7.0;
        cr.new_path();
        cr.rectangle(tx, ty, tw, tag_h);
        cr.set_source_rgba(r, g, b, 0.92);
        cr.fill().ok();

        cr.set_source_rgb(1.0, 1.0, 1.0);
        text::draw_centered(cr, tx + tw / 2.0, ty + tag_h / 2.0, &ext_up, "Geist Mono", 8.5, true);
    });
    area
}

fn ext_color(ext: &str) -> (f64, f64, f64) {
    match ext.to_lowercase().as_str() {
        "fig" | "sketch" => (0.48, 0.36, 0.92),
        "zip" | "tar" | "gz" | "7z" => (0.04, 0.57, 0.70),
        "pdf" => (0.86, 0.15, 0.15),
        "mp4" | "mov" | "mkv" | "webm" => (0.31, 0.27, 0.90),
        "mp3" | "wav" | "flac" | "m4a" | "ogg" => (0.02, 0.52, 0.78),
        "heic" | "jpg" | "jpeg" | "png" | "gif" | "webp" | "svg" => (0.06, 0.73, 0.51),
        "md" | "txt" | "json" | "rs" | "py" | "ts" | "js" | "csv" | "log" => (0.01, 0.52, 0.78),
        "doc" | "docx" | "pages" => (0.15, 0.44, 0.85),
        _ => (0.28, 0.42, 0.58),
    }
}
