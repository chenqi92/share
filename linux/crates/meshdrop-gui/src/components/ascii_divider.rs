//! Clean section label (retired noisy `+ - - - +` / `──` ASCII divider lines).

#![allow(dead_code)]

use adw::prelude::*;

pub struct Divider {
    pub root: gtk::Box,
    pub label: gtk::Label,
}

impl Divider {
    pub fn set_text(&self, t: &str) {
        let cleaned = clean_label(t);
        self.label.set_text(&cleaned);
        self.root.set_visible(!cleaned.is_empty());
    }
}

pub fn build(label: &str) -> Divider {
    let cleaned = clean_label(label);
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    row.set_valign(gtk::Align::Center);
    row.set_visible(!cleaned.is_empty());

    let lb = gtk::Label::new(Some(&cleaned));
    lb.add_css_class("meshdrop-section-label");
    lb.set_halign(gtk::Align::Start);

    row.append(&lb);
    Divider { root: row, label: lb }
}

pub fn divider(label: &str) -> gtk::Box {
    build(label).root
}

fn clean_label(raw: &str) -> String {
    raw.trim_matches(|c: char| c == '─' || c == '-' || c == '+' || c.is_whitespace())
        .to_string()
}
