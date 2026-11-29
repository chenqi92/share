//! Glacier Liquid Glass TUI 色板与字符自适配（truecolor / 256 / 16 三档）。

#![allow(dead_code)]

use ratatui::style::Color;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ColorTier {
    Truecolor,
    X256,
    Ansi16,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CharTier {
    /// Unicode + braille（⣿⠿）+ box-drawing 全套
    Full,
    /// 纯 ASCII（终端不支持 braille / 非 UTF-8 locale）
    Ascii,
}

#[derive(Clone, Copy, Debug)]
pub struct Theme {
    pub tier: ColorTier,
    pub chars: CharTier,
    pub dark: bool,
}

impl Theme {
    pub fn detect() -> Self {
        let tier = detect_color_tier();
        let chars = detect_char_tier();
        let light_forced = matches!(
            std::env::var("MESHDROP_LIGHT").ok().as_deref(),
            Some("1" | "true" | "yes")
        );
        Theme { tier, chars, dark: !light_forced }
    }

    // ── Glacier Liquid Glass Semantic Accents ──────────────────────

    /// Primary Glacier Cyan (#38BDF8 dark / #0284C7 light)
    pub fn lime(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0x38, 0xBD, 0xF8),
            (ColorTier::Truecolor, false) => Color::Rgb(0x02, 0x84, 0xC7),
            (ColorTier::X256, true) => Color::Indexed(75),
            (ColorTier::X256, false) => Color::Indexed(31),
            (ColorTier::Ansi16, _) => Color::LightCyan,
        }
    }

    /// Online / Trusted Emerald (#34D399 dark / #10B981 light)
    pub fn lime_deep(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0x34, 0xD3, 0x99),
            (ColorTier::Truecolor, false) => Color::Rgb(0x10, 0xB9, 0x81),
            (ColorTier::X256, true) => Color::Indexed(79),
            (ColorTier::X256, false) => Color::Indexed(36),
            (ColorTier::Ansi16, _) => Color::Green,
        }
    }

    /// Active Stream Aqua (#22D3EE dark / #06B6D4 light)
    pub fn flame(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0x22, 0xD3, 0xEE),
            (ColorTier::Truecolor, false) => Color::Rgb(0x06, 0xB6, 0xD4),
            (ColorTier::X256, true) => Color::Indexed(81),
            (ColorTier::X256, false) => Color::Indexed(38),
            (ColorTier::Ansi16, _) => Color::Cyan,
        }
    }

    pub fn flame_deep(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, _) => Color::Rgb(0x08, 0x91, 0xB2),
            (ColorTier::X256, _) => Color::Indexed(31),
            (ColorTier::Ansi16, _) => Color::Cyan,
        }
    }

    /// Incoming Indigo (#818CF8 dark / #4F46E5 light)
    pub fn sky(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0x81, 0x8C, 0xF8),
            (ColorTier::Truecolor, false) => Color::Rgb(0x4F, 0x46, 0xE5),
            (ColorTier::X256, true) => Color::Indexed(105),
            (ColorTier::X256, false) => Color::Indexed(62),
            (ColorTier::Ansi16, _) => Color::LightBlue,
        }
    }

    /// Error (#F87171 dark / #DC2626 light)
    pub fn error(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0xF8, 0x71, 0x71),
            (ColorTier::Truecolor, false) => Color::Rgb(0xDC, 0x26, 0x26),
            (ColorTier::X256, true) => Color::Indexed(203),
            (ColorTier::X256, false) => Color::Indexed(160),
            (ColorTier::Ansi16, _) => Color::LightRed,
        }
    }

    // ── Text & Glacier Surfaces ────────────────────────────────────

    pub fn ink(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0xF0, 0xF6, 0xFC),
            (ColorTier::Truecolor, false) => Color::Rgb(0x0B, 0x19, 0x2C),
            (ColorTier::X256, true) => Color::Indexed(255),
            (ColorTier::X256, false) => Color::Indexed(234),
            (ColorTier::Ansi16, true) => Color::White,
            (ColorTier::Ansi16, false) => Color::Black,
        }
    }

    pub fn paper(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0x07, 0x0D, 0x17),
            (ColorTier::Truecolor, false) => Color::Rgb(0xEE, 0xF4, 0xFA),
            (ColorTier::X256, true) => Color::Indexed(232),
            (ColorTier::X256, false) => Color::Indexed(255),
            (ColorTier::Ansi16, true) => Color::Black,
            (ColorTier::Ansi16, false) => Color::White,
        }
    }

    pub fn muted(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0x8B, 0x9F, 0xB8),
            (ColorTier::Truecolor, false) => Color::Rgb(0x52, 0x66, 0x7D),
            (ColorTier::X256, true) => Color::Indexed(103),
            (ColorTier::X256, false) => Color::Indexed(60),
            (ColorTier::Ansi16, _) => Color::DarkGray,
        }
    }

    pub fn line(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0x1E, 0x33, 0x50),
            (ColorTier::Truecolor, false) => Color::Rgb(0xC5, 0xD6, 0xE8),
            (ColorTier::X256, true) => Color::Indexed(237),
            (ColorTier::X256, false) => Color::Indexed(152),
            (ColorTier::Ansi16, _) => Color::DarkGray,
        }
    }

    pub fn card(&self) -> Color {
        match (self.tier, self.dark) {
            (ColorTier::Truecolor, true) => Color::Rgb(0x10, 0x1C, 0x30),
            (ColorTier::Truecolor, false) => Color::Rgb(0xFF, 0xFF, 0xFF),
            (ColorTier::X256, true) => Color::Indexed(234),
            (ColorTier::X256, false) => Color::Indexed(231),
            (ColorTier::Ansi16, true) => Color::Black,
            (ColorTier::Ansi16, false) => Color::White,
        }
    }

    // ── Character Fallbacks ────────────────────────────────────────

    pub fn dot(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "●",
            CharTier::Ascii => "o",
        }
    }
    pub fn small_dot(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "·",
            CharTier::Ascii => ".",
        }
    }
    pub fn arrow_up(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "↑",
            CharTier::Ascii => "^",
        }
    }
    pub fn arrow_down(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "↓",
            CharTier::Ascii => "v",
        }
    }
    pub fn arrow_in(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "↙",
            CharTier::Ascii => "<-",
        }
    }
    pub fn arrow_out(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "↗",
            CharTier::Ascii => "->",
        }
    }
    pub fn check(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "✓",
            CharTier::Ascii => "v",
        }
    }
    pub fn cross(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "×",
            CharTier::Ascii => "x",
        }
    }
    pub fn lime_pip(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "●",
            CharTier::Ascii => "*",
        }
    }
    pub fn block(&self, filled: bool) -> &'static str {
        match (self.chars, filled) {
            (CharTier::Full, true) => "▰",
            (CharTier::Full, false) => "▱",
            (CharTier::Ascii, true) => "#",
            (CharTier::Ascii, false) => "-",
        }
    }
    pub fn radar_dot(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "⣿",
            CharTier::Ascii => "*",
        }
    }
    pub fn radar_speck(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "·",
            CharTier::Ascii => ".",
        }
    }
    pub fn divider_dash(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "─",
            CharTier::Ascii => "-",
        }
    }

    pub fn label_color_tier(&self) -> &'static str {
        match self.tier {
            ColorTier::Truecolor => "TRUECOLOR",
            ColorTier::X256 => "256-COLOR",
            ColorTier::Ansi16 => "ANSI-16",
        }
    }
    pub fn label_char_tier(&self) -> &'static str {
        match self.chars {
            CharTier::Full => "UNICODE",
            CharTier::Ascii => "ASCII",
        }
    }
}

fn detect_color_tier() -> ColorTier {
    if let Ok(force) = std::env::var("MESHDROP_COLOR") {
        match force.to_ascii_lowercase().as_str() {
            "truecolor" | "24bit" | "rgb" => return ColorTier::Truecolor,
            "256" | "x256" => return ColorTier::X256,
            "16" | "ansi" | "ansi16" => return ColorTier::Ansi16,
            _ => {}
        }
    }
    if let Ok(v) = std::env::var("COLORTERM") {
        let v = v.to_ascii_lowercase();
        if v.contains("truecolor") || v.contains("24bit") {
            return ColorTier::Truecolor;
        }
    }
    if let Ok(term) = std::env::var("TERM") {
        let t = term.to_ascii_lowercase();
        if t.contains("256") {
            return ColorTier::X256;
        }
        if t == "linux" || t == "dumb" {
            return ColorTier::Ansi16;
        }
        if t.contains("kitty") || t.contains("alacritty") || t.contains("wezterm") || t.contains("xterm-ghostty") {
            return ColorTier::Truecolor;
        }
    }
    ColorTier::X256
}

fn detect_char_tier() -> CharTier {
    if let Ok(force) = std::env::var("MESHDROP_CHARS") {
        match force.to_ascii_lowercase().as_str() {
            "ascii" => return CharTier::Ascii,
            "full" | "unicode" => return CharTier::Full,
            _ => {}
        }
    }
    let utf8 = std::env::var("LANG").ok().map(|s| s.to_ascii_lowercase().contains("utf"))
        .or_else(|| std::env::var("LC_ALL").ok().map(|s| s.to_ascii_lowercase().contains("utf")))
        .or_else(|| std::env::var("LC_CTYPE").ok().map(|s| s.to_ascii_lowercase().contains("utf")))
        .unwrap_or(true);
    if !utf8 {
        return CharTier::Ascii;
    }
    if let Ok(term) = std::env::var("TERM") {
        if term == "linux" || term == "dumb" {
            return CharTier::Ascii;
        }
    }
    CharTier::Full
}
