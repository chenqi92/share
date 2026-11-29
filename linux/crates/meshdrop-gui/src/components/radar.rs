//! Radar：核心冰川水滴雷达组件。GTK4 `DrawingArea` + `add_tick_callback` 60fps 重绘。
//! 自适应浅/深色冰川水滴配色（环纹、扫描扇形、呼吸光晕、中心圆盘）。

use super::text;
use crate::view::ViewDevice;
use adw::prelude::*;
use std::cell::{Cell, RefCell};
use std::rc::Rc;
use std::time::Instant;

#[allow(dead_code)]
pub struct Radar {
    pub root: gtk::Overlay,
    pub area: gtk::DrawingArea,
    pub fixed: gtk::Fixed,
    pub selected: Rc<Cell<Option<usize>>>,
    pub devices: Rc<RefCell<Vec<ViewDevice>>>,
}

impl Radar {
    pub fn set_devices(&self, devs: Vec<ViewDevice>) {
        *self.devices.borrow_mut() = devs.clone();
        while let Some(child) = self.fixed.first_child() {
            self.fixed.remove(&child);
        }
        for (i, d) in devs.iter().enumerate() {
            let lbl_box = device_label_box(d);
            if Some(i) == self.selected.get() { lbl_box.add_css_class("selected"); }
            self.fixed.put(&lbl_box, 0.0, 0.0);
        }
        let (w, h) = (self.area.width() as f64, self.area.height() as f64);
        if w > 0.0 && h > 0.0 {
            layout_labels(&self.fixed, w, h, &devs);
        }
        self.area.queue_draw();
    }
}

pub fn build(devices: &[ViewDevice], selected_initial: Option<usize>, self_ip: Option<String>) -> Radar {
    let area = gtk::DrawingArea::builder()
        .content_width(400)
        .content_height(400)
        .hexpand(true)
        .vexpand(true)
        .build();
    let start = Instant::now();
    let devices_rc: Rc<RefCell<Vec<ViewDevice>>> = Rc::new(RefCell::new(devices.to_vec()));
    let selected: Rc<Cell<Option<usize>>> = Rc::new(Cell::new(selected_initial));

    let dev_for_draw = devices_rc.clone();
    let sel_for_draw = selected.clone();
    area.set_draw_func(move |_, cr, w, h| {
        let devs = dev_for_draw.borrow();
        draw_radar(cr, w as f64, h as f64, start.elapsed().as_secs_f64(), &devs, sel_for_draw.get());
    });
    area.add_tick_callback(move |a, _| {
        a.queue_draw();
        glib::ControlFlow::Continue
    });

    let fixed = gtk::Fixed::new();
    fixed.set_can_target(true);
    fixed.set_halign(gtk::Align::Fill);
    fixed.set_valign(gtk::Align::Fill);

    let center = center_card(self_ip.unwrap_or_else(|| "LAN".to_string()));

    for (i, d) in devices_rc.borrow().iter().enumerate() {
        let lbl_box = device_label_box(d);
        if Some(i) == selected.get() { lbl_box.add_css_class("selected"); }
        fixed.put(&lbl_box, 0.0, 0.0);
    }

    let area_clone = area.clone();
    let fixed_clone = fixed.clone();
    let devs_for_resize = devices_rc.clone();
    area.connect_resize(move |_, w, h| {
        let devs = devs_for_resize.borrow();
        layout_labels(&fixed_clone, w as f64, h as f64, &devs);
        area_clone.queue_draw();
    });

    let overlay = gtk::Overlay::new();
    overlay.set_child(Some(&area));
    overlay.add_overlay(&fixed);
    overlay.add_overlay(&center);
    center.set_halign(gtk::Align::Center);
    center.set_valign(gtk::Align::Center);

    Radar { root: overlay, area, fixed, selected, devices: devices_rc }
}

fn center_card(self_ip: String) -> gtk::Box {
    use crate::color;
    let b = gtk::Box::new(gtk::Orientation::Vertical, 1);
    b.set_size_request(68, 68);
    b.add_css_class("meshdrop-radar-center");
    let area = gtk::DrawingArea::builder().content_width(68).content_height(68).build();
    area.set_draw_func(move |_, cr, w, h| {
        let dark = color::is_dark();
        let (w, h) = (w as f64, h as f64);
        let rad = w.min(h) / 2.0 - 2.0;

        let grad = gtk::cairo::LinearGradient::new(0.0, 0.0, w, h);
        if dark {
            grad.add_color_stop_rgba(0.0, 0.012, 0.412, 0.631, 0.94); // #0369A1
            grad.add_color_stop_rgba(1.0, 0.008, 0.518, 0.780, 0.88); // #0284C7
        } else {
            grad.add_color_stop_rgba(0.0, 0.008, 0.518, 0.780, 0.96); // #0284C7
            grad.add_color_stop_rgba(1.0, 0.055, 0.647, 0.914, 0.92); // #0EA5E9
        }
        cr.set_source(&grad).ok();
        cr.arc(w / 2.0, h / 2.0, rad, 0.0, std::f64::consts::TAU);
        cr.fill_preserve().ok();

        cr.set_source_rgba(1.0, 1.0, 1.0, 0.42);
        cr.set_line_width(1.2);
        cr.stroke().ok();

        cr.set_source_rgba(1.0, 1.0, 1.0, 0.98);
        text::draw_centered(cr, w / 2.0, h / 2.0 - 7.0, "YOU", "Space Grotesk", 12.5, true);
        cr.set_source_rgba(1.0, 1.0, 1.0, 0.80);
        text::draw_centered(cr, w / 2.0, h / 2.0 + 9.0, &self_ip, "Geist Mono", 8.0, false);
    });
    b.append(&area);
    b
}

fn device_label_box(d: &ViewDevice) -> gtk::Box {
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 4);
    row.add_css_class("meshdrop-radar-label");
    let txt = if d.rtt_ms > 0 {
        format!("{} · {} ms", d.who, d.rtt_ms)
    } else {
        format!("{} · {}", d.who, d.os)
    };
    let lb = gtk::Label::new(Some(&txt));
    row.append(&lb);
    row
}

fn layout_labels(fixed: &gtk::Fixed, w: f64, h: f64, devs: &[ViewDevice]) {
    let cx = w / 2.0;
    let cy = h / 2.0;
    let max_r = (w.min(h) / 2.0) * 0.88;
    let mut child = fixed.first_child();
    let mut idx = 0;
    while let Some(c) = child.clone() {
        if let Some(d) = devs.get(idx) {
            let ang = d.angle.to_radians();
            let r = max_r * d.dist;
            let x = cx + ang.cos() * r;
            let y = cy + ang.sin() * r;
            fixed.move_(&c, x - 48.0, y + 12.0);
        }
        idx += 1;
        child = c.next_sibling();
    }
}

fn draw_radar(
    cr: &gtk::cairo::Context,
    w: f64,
    h: f64,
    t: f64,
    devs: &[ViewDevice],
    selected: Option<usize>,
) {
    let dark = crate::color::is_dark();
    let cx = w / 2.0;
    let cy = h / 2.0;
    let max_r = (w.min(h) / 2.0) * 0.88;

    let (ring_r, ring_g, ring_b) = if dark {
        crate::color::DARK_ACCENT_RGB
    } else {
        crate::color::ACCENT_RGB
    };
    let (ink_r, ink_g, ink_b) = if dark {
        crate::color::DARK_INK_RGB
    } else {
        crate::color::INK_RGB
    };

    // Subtle ambient glacier disc fill
    let bg_grad = gtk::cairo::RadialGradient::new(cx, cy, 0.0, cx, cy, max_r);
    bg_grad.add_color_stop_rgba(0.0, ring_r, ring_g, ring_b, if dark { 0.10 } else { 0.08 });
    bg_grad.add_color_stop_rgba(1.0, ring_r, ring_g, ring_b, 0.01);
    cr.set_source(&bg_grad).ok();
    cr.arc(cx, cy, max_r, 0.0, std::f64::consts::TAU);
    cr.fill().ok();

    // 3 concentric glacier rings
    for (k, alpha) in [(0.34, 0.18), (0.67, 0.15), (1.0, 0.22)] {
        cr.set_source_rgba(ring_r, ring_g, ring_b, alpha);
        cr.set_line_width(1.0);
        cr.arc(cx, cy, max_r * k, 0.0, std::f64::consts::TAU);
        cr.stroke().ok();
    }

    // Crosshair + N/E/S/W
    cr.set_source_rgba(ink_r, ink_g, ink_b, 0.07);
    cr.move_to(cx - max_r, cy); cr.line_to(cx + max_r, cy);
    cr.move_to(cx, cy - max_r); cr.line_to(cx, cy + max_r);
    cr.stroke().ok();

    cr.set_source_rgba(ink_r, ink_g, ink_b, 0.34);
    for (label, dx, dy) in [
        ("N", 0.0, -max_r - 9.0),
        ("E", max_r + 12.0, 0.0),
        ("S", 0.0, max_r + 9.0),
        ("W", -max_r - 12.0, 0.0),
    ] {
        text::draw_centered(cr, cx + dx, cy + dy, label, "Geist Mono", 9.5, true);
    }

    // Sweep arm (4.5s/rev, Glacier Cyan radial glow)
    let sweep_dur = 4.5;
    let angle = (t / sweep_dur) * std::f64::consts::TAU;
    let span = 0.58;
    let grad = gtk::cairo::RadialGradient::new(cx, cy, 0.0, cx, cy, max_r);
    grad.add_color_stop_rgba(0.0, ring_r, ring_g, ring_b, 0.30);
    grad.add_color_stop_rgba(1.0, ring_r, ring_g, ring_b, 0.0);
    cr.set_source(&grad).ok();
    cr.move_to(cx, cy);
    cr.arc(cx, cy, max_r, angle - span, angle);
    cr.close_path();
    cr.fill().ok();

    // Leading sweep line
    cr.set_source_rgba(ring_r, ring_g, ring_b, 0.55);
    cr.set_line_width(1.4);
    cr.move_to(cx, cy);
    cr.line_to(cx + angle.cos() * max_r, cy + angle.sin() * max_r);
    cr.stroke().ok();

    // Device droplets + breathing halo
    let (em_r, em_g, em_b) = if dark {
        crate::color::DARK_EMERALD_RGB
    } else {
        crate::color::EMERALD_RGB
    };
    let (aq_r, aq_g, aq_b) = if dark {
        crate::color::DARK_AQUA_RGB
    } else {
        crate::color::AQUA_RGB
    };

    for (i, d) in devs.iter().enumerate() {
        let ang = d.angle.to_radians();
        let r = max_r * d.dist;
        let x = cx + ang.cos() * r;
        let y = cy + ang.sin() * r;

        let phase = (t * std::f64::consts::TAU / 2.6 + i as f64 * 0.6).sin().abs();
        let halo_r = 13.0 + phase * 9.0;

        let is_selected = Some(i) == selected;
        let (dot_r, dot_g, dot_b) = if is_selected {
            (aq_r, aq_g, aq_b)
        } else {
            (em_r, em_g, em_b)
        };

        cr.set_source_rgba(dot_r, dot_g, dot_b, 0.24 * (1.0 - phase * 0.5));
        cr.arc(x, y, halo_r, 0.0, std::f64::consts::TAU);
        cr.fill().ok();

        cr.set_source_rgb(dot_r, dot_g, dot_b);
        cr.arc(x, y, 7.5, 0.0, std::f64::consts::TAU);
        cr.fill().ok();

        cr.set_source_rgba(1.0, 1.0, 1.0, 0.85);
        cr.set_line_width(1.6);
        cr.arc(x, y, 7.5, 0.0, std::f64::consts::TAU);
        cr.stroke().ok();

        if is_selected {
            cr.set_source_rgba(aq_r, aq_g, aq_b, 0.58);
            cr.set_line_width(1.3);
            cr.set_dash(&[4.0, 4.0], 0.0);
            cr.move_to(cx, cy);
            cr.line_to(x, y);
            cr.stroke().ok();
            cr.set_dash(&[], 0.0);
        }
    }
}
