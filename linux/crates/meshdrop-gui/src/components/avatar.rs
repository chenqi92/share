//! 圆形水滴 Avatar：柔和色底 + initials 字符，可选冰川光环 ring。

use super::text;
use adw::prelude::*;

#[derive(Copy, Clone)]
#[allow(dead_code)]
pub enum Ring { None, Lime, Flame }

pub fn avatar(initials: &str, color_hex: &str, size: i32, ring: Ring) -> gtk::DrawingArea {
    let area = gtk::DrawingArea::builder().content_width(size).content_height(size).build();
    let (r, g, b) = parse_hex(color_hex);
    let initials = initials.to_string();
    area.set_draw_func(move |_, cr, w, h| {
        let dark = crate::color::is_dark();
        let cx = w as f64 / 2.0;
        let cy = h as f64 / 2.0;
        let pad = match ring { Ring::None => 0.0, _ => 3.0 };
        let outer = (w.min(h) as f64) / 2.0 - 1.0;
        let radius = outer - pad;

        match ring {
            Ring::None => {}
            Ring::Lime => {
                let (rr, rg, rb) = if dark { crate::color::DARK_ACCENT_RGB } else { crate::color::ACCENT_RGB };
                cr.set_source_rgba(rr, rg, rb, 0.85);
                cr.set_line_width(2.0);
                cr.arc(cx, cy, outer, 0.0, std::f64::consts::TAU);
                cr.stroke().ok();
            }
            Ring::Flame => {
                let (rr, rg, rb) = if dark { crate::color::DARK_AQUA_RGB } else { crate::color::AQUA_RGB };
                cr.set_source_rgba(rr, rg, rb, 0.85);
                cr.set_line_width(2.0);
                cr.arc(cx, cy, outer, 0.0, std::f64::consts::TAU);
                cr.stroke().ok();
            }
        }

        cr.set_source_rgb(r, g, b);
        cr.arc(cx, cy, radius, 0.0, std::f64::consts::TAU);
        cr.fill().ok();

        // Top specular rim inside avatar droplet
        cr.set_source_rgba(1.0, 1.0, 1.0, 0.45);
        cr.set_line_width(1.0);
        cr.arc(cx, cy, radius - 0.5, 0.0, std::f64::consts::TAU);
        cr.stroke().ok();

        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        if lum < 0.48 {
            cr.set_source_rgba(0.98, 0.99, 1.0, 0.96);
        } else {
            cr.set_source_rgba(0.043, 0.098, 0.173, 0.90);
        }
        text::draw_centered(cr, cx, cy, &initials, "Space Grotesk", radius * 0.86, true);
    });
    area
}

pub fn parse_hex(s: &str) -> (f64, f64, f64) {
    let s = s.trim_start_matches('#');
    if s.len() != 6 { return (0.45, 0.68, 0.88); }
    let parse = |a: usize| u8::from_str_radix(&s[a..a + 2], 16).unwrap_or(128) as f64 / 255.0;
    (parse(0), parse(2), parse(4))
}
