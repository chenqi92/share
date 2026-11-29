//! SpeedChart：双向柱状吞吐速度图，上行 Active Stream Aqua ↑，下行 Incoming Indigo ↓。

use adw::prelude::*;
use std::cell::RefCell;
use std::rc::Rc;

pub type ChartData = Rc<RefCell<(Vec<u32>, Vec<u32>)>>;

pub fn chart_shared(data: ChartData, width: i32, height: i32) -> gtk::DrawingArea {
    let area = gtk::DrawingArea::builder().content_width(width).content_height(height).build();
    area.set_draw_func(move |_, cr, w, h| {
        let dark = crate::color::is_dark();
        let borrowed = data.borrow();
        let (up, down) = (&borrowed.0, &borrowed.1);
        let (w, h) = (w as f64, h as f64);
        let n = up.len().max(down.len()).max(1);
        let bw = w / n as f64 * 0.68;
        let gap = w / n as f64 * 0.32;
        let max_v = up.iter().chain(down.iter()).copied().max().unwrap_or(1).max(1) as f64;
        let mid = h / 2.0;
        let avail = h / 2.0 - 4.0;

        let (ink_r, ink_g, ink_b) = if dark {
            crate::color::DARK_INK_RGB
        } else {
            crate::color::INK_RGB
        };
        cr.set_source_rgba(ink_r, ink_g, ink_b, 0.12);
        cr.set_line_width(1.0);
        cr.move_to(0.0, mid);
        cr.line_to(w, mid);
        cr.stroke().ok();

        let (ur, ug, ub) = if dark {
            crate::color::DARK_AQUA_RGB
        } else {
            crate::color::AQUA_RGB
        };
        let (dr, dg, db) = if dark {
            crate::color::DARK_INDIGO_RGB
        } else {
            crate::color::INDIGO_RGB
        };

        for i in 0..n {
            let x = i as f64 * (bw + gap) + gap / 2.0;
            if let Some(v) = up.get(i) {
                let bh = (*v as f64 / max_v) * avail;
                if bh > 0.5 {
                    cr.set_source_rgba(ur, ug, ub, 0.90);
                    rounded_rect(cr, x, mid - bh, bw, bh, 3.0);
                    cr.fill().ok();
                }
            }
            if let Some(v) = down.get(i) {
                let bh = (*v as f64 / max_v) * avail;
                if bh > 0.5 {
                    cr.set_source_rgba(dr, dg, db, 0.88);
                    rounded_rect(cr, x, mid, bw, bh, 3.0);
                    cr.fill().ok();
                }
            }
        }
    });
    area
}

fn rounded_rect(cr: &gtk::cairo::Context, x: f64, y: f64, w: f64, h: f64, r: f64) {
    let r = r.min(w / 2.0).min(h.abs() / 2.0);
    cr.new_sub_path();
    cr.arc(x + w - r, y + r, r, -std::f64::consts::FRAC_PI_2, 0.0);
    cr.arc(x + w - r, y + h - r, r, 0.0, std::f64::consts::FRAC_PI_2);
    cr.arc(x + r, y + h - r, r, std::f64::consts::FRAC_PI_2, std::f64::consts::PI);
    cr.arc(x + r, y + r, r, std::f64::consts::PI, 3.0 * std::f64::consts::FRAC_PI_2);
    cr.close_path();
}
