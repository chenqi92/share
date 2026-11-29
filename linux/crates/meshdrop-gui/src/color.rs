//! Glacier Liquid Glass (清透冰川水滴风) 色板单一来源。
//! GUI 各处（CSS tokens、Cairo 自绘、状态色点）统一从此处取值。

#![allow(dead_code)]

// Light Primitives
pub const INK: &str = "#0B192C";
pub const PAPER: &str = "#EEF4FA";
pub const ACCENT: &str = "#0284C7";       // Primary Glacier Cyan
pub const EMERALD: &str = "#10B981";      // Online / Trusted
pub const AQUA: &str = "#06B6D4";         // Active Stream (Sending)
pub const INDIGO: &str = "#4F46E5";       // Incoming Stream (Receiving)
pub const FAILED: &str = "#DC2626";       // Error
pub const MUTED: &str = "#64748B";        // Offline / Muted Slate

// Dark Primitives
pub const DARK_INK: &str = "#F0F6FC";
pub const DARK_PAPER: &str = "#070D17";
pub const DARK_ACCENT: &str = "#38BDF8";
pub const DARK_EMERALD: &str = "#34D399";
pub const DARK_AQUA: &str = "#22D3EE";
pub const DARK_INDIGO: &str = "#818CF8";
pub const DARK_FAILED: &str = "#F87171";

// Legacy semantic aliases mapped to Glacier tokens
pub const LIME: &str = ACCENT;
pub const LIME_DEEP: &str = EMERALD;
pub const FLAME: &str = AQUA;
pub const SKY: &str = INDIGO;

/// 当前 libadwaita 是否处于深色模式。
pub fn is_dark() -> bool {
    adw::StyleManager::default().is_dark()
}

/// 把 `#RRGGBB` 解析成 cairo 用的 0..1 浮点 RGB。非法输入回退黑色。
pub const fn rgb_of(hex: &str) -> (f64, f64, f64) {
    let b = hex.as_bytes();
    if b.len() != 7 || b[0] != b'#' {
        return (0.0, 0.0, 0.0);
    }
    let r = hex_pair(b[1], b[2]);
    let g = hex_pair(b[3], b[4]);
    let bl = hex_pair(b[5], b[6]);
    (r as f64 / 255.0, g as f64 / 255.0, bl as f64 / 255.0)
}

const fn hex_pair(hi: u8, lo: u8) -> u8 {
    hex_digit(hi) * 16 + hex_digit(lo)
}

const fn hex_digit(c: u8) -> u8 {
    match c {
        b'0'..=b'9' => c - b'0',
        b'a'..=b'f' => c - b'a' + 10,
        b'A'..=b'F' => c - b'A' + 10,
        _ => 0,
    }
}

pub const INK_RGB: (f64, f64, f64) = rgb_of(INK);
pub const DARK_INK_RGB: (f64, f64, f64) = rgb_of(DARK_INK);
pub const PAPER_RGB: (f64, f64, f64) = rgb_of(PAPER);
pub const DARK_PAPER_RGB: (f64, f64, f64) = rgb_of(DARK_PAPER);

pub const ACCENT_RGB: (f64, f64, f64) = rgb_of(ACCENT);
pub const DARK_ACCENT_RGB: (f64, f64, f64) = rgb_of(DARK_ACCENT);
pub const EMERALD_RGB: (f64, f64, f64) = rgb_of(EMERALD);
pub const DARK_EMERALD_RGB: (f64, f64, f64) = rgb_of(DARK_EMERALD);
pub const AQUA_RGB: (f64, f64, f64) = rgb_of(AQUA);
pub const DARK_AQUA_RGB: (f64, f64, f64) = rgb_of(DARK_AQUA);
pub const INDIGO_RGB: (f64, f64, f64) = rgb_of(INDIGO);
pub const DARK_INDIGO_RGB: (f64, f64, f64) = rgb_of(DARK_INDIGO);

pub const LIME_RGB: (f64, f64, f64) = ACCENT_RGB;
pub const FLAME_RGB: (f64, f64, f64) = AQUA_RGB;
pub const SKY_RGB: (f64, f64, f64) = INDIGO_RGB;
