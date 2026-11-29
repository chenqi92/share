//! Onboarding 弹窗（Glacier Liquid Glass 精简版）。

use crate::components::meshdrop_logo;
use adw::prelude::*;

const STEP_GLYPHS: &[&str] = &["◎", "↕", "◉", "◫"];
const STEP_KEYS: &[(&str, &str)] = &[
    ("onboarding.step1_title", "onboarding.step1_body"),
    ("onboarding.step2_title", "onboarding.step2_body"),
    ("onboarding.step3_title", "onboarding.step3_body"),
    ("onboarding.step4_title", "onboarding.step4_body"),
];

pub fn present(parent: &impl IsA<gtk::Window>) -> adw::Window {
    let win = adw::Window::builder()
        .transient_for(parent)
        .modal(true)
        .title(t!("onboarding.window_title").as_ref())
        .default_width(500)
        .default_height(480)
        .build();

    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&adw::HeaderBar::new());

    let root = gtk::Box::new(gtk::Orientation::Vertical, 16);
    root.set_margin_top(16);
    root.set_margin_bottom(24);
    root.set_margin_start(28);
    root.set_margin_end(28);

    let head = gtk::Box::new(gtk::Orientation::Vertical, 6);
    head.set_halign(gtk::Align::Center);
    head.append(&meshdrop_logo::lockup(40, meshdrop_logo::LogoTone::Dark));
    root.append(&head);

    let steps_box = gtk::Box::new(gtk::Orientation::Vertical, 10);
    for (i, (title_key, body_key)) in STEP_KEYS.iter().enumerate() {
        let glyph = STEP_GLYPHS.get(i).copied().unwrap_or("◎");
        steps_box.append(&step_row(glyph, &t!(*title_key), &t!(*body_key)));
    }
    root.append(&steps_box);

    let spacer = gtk::Box::new(gtk::Orientation::Vertical, 0);
    spacer.set_vexpand(true);
    root.append(&spacer);

    let btn_row = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    btn_row.set_halign(gtk::Align::Center);
    let start = gtk::Button::with_label(&t!("onboarding.start"));
    start.add_css_class("suggested-action");
    btn_row.append(&start);
    root.append(&btn_row);

    toolbar.set_content(Some(&root));
    win.set_content(Some(&toolbar));
    win.set_default_widget(Some(&start));
    let win_c = win.clone();
    start.connect_clicked(move |_| win_c.close());
    win.present();
    win
}

fn step_row(glyph: &str, title: &str, body: &str) -> gtk::Box {
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 14);
    row.add_css_class("meshdrop-card");
    let g = gtk::Label::new(Some(glyph));
    g.add_css_class("meshdrop-display");
    g.set_size_request(32, 32);
    row.append(&g);
    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    col.set_valign(gtk::Align::Center);
    col.set_hexpand(true);
    let t = gtk::Label::new(Some(title));
    t.add_css_class("meshdrop-card-title");
    t.set_halign(gtk::Align::Start);
    col.append(&t);
    let b = gtk::Label::new(Some(body));
    b.add_css_class("meshdrop-muted");
    b.set_halign(gtk::Align::Start);
    b.set_wrap(true);
    b.set_xalign(0.0);
    col.append(&b);
    row.append(&col);
    row
}
