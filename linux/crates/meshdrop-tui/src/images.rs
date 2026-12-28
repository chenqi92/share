use crate::ui::theme::{CharTier, ColorTier, Theme};
use anyhow::{ensure, Result};
use base64::{engine::general_purpose::STANDARD, Engine as _};
use image::{DynamicImage, ImageDecoder, ImageFormat, ImageReader, Limits};
use ratatui::style::{Color, Style};
use ratatui::text::{Line, Span};
use std::fs::{self, File};
use std::io::{self, Cursor, IsTerminal, Read, Write};
use std::path::Path;

const MAX_FILE: u64 = 16 * 1024 * 1024;
const MAX_DECODED: u64 = 96 * 1024 * 1024;

#[derive(Clone, Copy, Debug, Eq, PartialEq, clap::ValueEnum)]
pub enum Images {
    Auto,
    Kitty,
    Iterm2,
    Blocks,
    Off,
}

impl Images {
    pub fn resolve(self, tty: bool) -> Self {
        let var = |name| std::env::var(name).unwrap_or_default();
        let term = var("TERM");
        if !tty || term == "dumb" || self == Self::Off {
            return Self::Off;
        }
        if self != Self::Auto {
            return self;
        }
        if !var("NO_COLOR").is_empty() {
            return Self::Off;
        }
        let multiplexed = !var("TMUX").is_empty()
            || !var("STY").is_empty()
            || term.starts_with("tmux")
            || term.starts_with("screen");
        Self::detect(&term, &var("TERM_PROGRAM"), multiplexed)
    }

    fn detect(term: &str, program: &str, multiplexed: bool) -> Self {
        if !multiplexed {
            if matches!(program, "ghostty" | "kitty")
                || matches!(term, "xterm-kitty" | "xterm-ghostty")
            {
                return Self::Kitty;
            }
            if matches!(program, "iTerm.app" | "WezTerm") {
                return Self::Iterm2;
            }
        }
        if term.is_empty() || matches!(term, "linux" | "vt100" | "vt220") {
            Self::Off
        } else {
            Self::Blocks
        }
    }

    pub fn preview(self, path: &Path) -> Result<()> {
        let image = Thumbnail::load(path)?;
        let mode = self.resolve(io::stdout().is_terminal());
        let mut out = io::stdout().lock();
        if mode == Self::Off {
            writeln!(out, "{} × {}", image.width, image.height)?;
        } else {
            image.write(&mut out, mode)?;
        }
        Ok(())
    }

    // Preview errors must not change the outcome of a transfer or its stdout.
    pub fn transfer(self, path: &Path) {
        let mode = self.resolve(io::stderr().is_terminal() && io::stdout().is_terminal());
        if mode != Self::Off {
            if let Ok(image) = Thumbnail::load(path) {
                let _ = image.write(&mut io::stderr().lock(), mode);
            }
        }
    }
}

struct Thumbnail {
    pixels: DynamicImage,
    width: u32,
    height: u32,
}

impl Thumbnail {
    fn load(path: &Path) -> Result<Self> {
        let meta = fs::symlink_metadata(path)?;
        ensure!(
            meta.is_file() && meta.len() <= MAX_FILE,
            "仅预览 16 MiB 以内的普通文件"
        );
        let mut input = File::open(path)?.take(MAX_FILE + 1);
        let mut data = vec![0; 16];
        input.read_exact(&mut data)?;
        // Avoid reading every non-image file in the transfer history.
        let format = image::guess_format(&data)?;
        ensure!(
            matches!(
                format,
                ImageFormat::Png | ImageFormat::Jpeg | ImageFormat::Gif | ImageFormat::WebP
            ),
            "不支持的图片格式"
        );
        input.read_to_end(&mut data)?;
        ensure!(data.len() as u64 <= MAX_FILE, "图片过大");
        Self::decode(&data, format)
    }

    fn decode(data: &[u8], format: ImageFormat) -> Result<Self> {
        let mut limits = Limits::default();
        limits.max_image_width = Some(12288);
        limits.max_image_height = Some(12288);
        limits.max_alloc = Some(MAX_DECODED);
        let mut reader = ImageReader::with_format(Cursor::new(data), format);
        reader.limits(limits);
        let mut decoder = reader.into_decoder()?;
        let (w, h) = decoder.dimensions();
        ensure!(
            w > 0
                && h > 0
                && u64::from(w) * u64::from(h) <= 24_000_000
                && decoder.total_bytes() <= MAX_DECODED,
            "图片尺寸过大"
        );
        let orientation = decoder.orientation()?;
        let mut pixels = DynamicImage::from_decoder(decoder)?;
        // Rotate only the thumbnail. Keep the original orientation-corrected dimensions.
        if w > 420 || h > 420 {
            pixels = pixels.thumbnail(420, 420);
        }
        pixels.apply_orientation(orientation);
        let (width, height) = if orientation.to_exif() >= 5 {
            (h, w)
        } else {
            (w, h)
        };
        Ok(Self {
            pixels,
            width,
            height,
        })
    }

    fn write(&self, out: &mut impl Write, mode: Images) -> Result<()> {
        let (cols, rows) = crossterm::terminal::size().unwrap_or((80, 24));
        let cols = cols.saturating_sub(1).clamp(1, 60);
        let rows = rows.saturating_sub(3).clamp(1, 18);
        if mode == Images::Blocks {
            let theme = Theme::detect();
            for line in self.blocks(cols, rows, theme) {
                for span in line.spans {
                    for (key, color) in [(38, span.style.fg), (48, span.style.bg)] {
                        match color {
                            Some(Color::Rgb(r, g, b)) => write!(out, "\x1b[{key};2;{r};{g};{b}m")?,
                            Some(Color::Indexed(i)) => write!(out, "\x1b[{key};5;{i}m")?,
                            _ => write!(out, "\x1b[{}m", key + 1)?,
                        }
                    }
                    write!(out, "{}", span.content)?;
                }
                writeln!(out, "\x1b[0m")?;
            }
        } else if matches!(mode, Images::Kitty | Images::Iterm2) {
            let mut png = Cursor::new(Vec::new());
            self.pixels
                .to_rgba8()
                .write_to(&mut png, ImageFormat::Png)?;
            let encoded = STANDARD.encode(png.get_ref());
            if mode == Images::Kitty {
                // A single dimension preserves aspect ratio in the terminal.
                let size = if u64::from(self.width) * u64::from(rows) * 2
                    >= u64::from(self.height) * u64::from(cols)
                {
                    format!("c={cols}")
                } else {
                    format!("r={rows}")
                };
                write!(out, "\x1b_Ga=T,f=100,q=2,{size},")?;
                let mut chunks = encoded.as_bytes().chunks(4096).peekable();
                while let Some(chunk) = chunks.next() {
                    write!(out, "m={};", u8::from(chunks.peek().is_some()))?;
                    out.write_all(chunk)?;
                    write!(out, "\x1b\\")?;
                    if chunks.peek().is_some() {
                        write!(out, "\x1b_Gq=2,")?;
                    }
                }
                writeln!(out)?;
            } else {
                writeln!(out, "\x1b]1337;File=inline=1;width={cols};height={rows};preserveAspectRatio=1:{encoded}\x07")?;
            }
        }
        out.flush()?;
        Ok(())
    }

    fn blocks(&self, cols: u16, rows: u16, theme: Theme) -> Vec<Line<'static>> {
        let ascii = theme.chars == CharTier::Ascii;
        let pixel = |[r, g, b, a]: [u8; 4]| {
            if a < 64 {
                return Color::Reset;
            }
            match theme.tier {
                ColorTier::Truecolor => Color::Rgb(r, g, b),
                ColorTier::X256 => {
                    let cube = |v: u8| ((u16::from(v) * 5 + 127) / 255) as u8;
                    Color::Indexed(16 + 36 * cube(r) + 6 * cube(g) + cube(b))
                }
                ColorTier::Ansi16 => Color::Indexed((r >> 7) + (g >> 7) * 2 + (b >> 7) * 4),
            }
        };
        let small = self
            .pixels
            .thumbnail(cols.into(), u32::from(rows) * 2)
            .to_rgba8();
        let (w, h) = small.dimensions();
        (0..h)
            .step_by(2)
            .map(|y| {
                Line::from(
                    (0..w)
                        .map(|x| {
                            let top = pixel(small.get_pixel(x, y).0);
                            let bottom = pixel(small.get_pixel(x, (y + 1).min(h - 1)).0);
                            if ascii || (top == Color::Reset && bottom == Color::Reset) {
                                Span::styled(" ", Style::default().bg(top))
                            } else if top == Color::Reset {
                                Span::styled("▄", Style::default().fg(bottom).bg(Color::Reset))
                            } else {
                                Span::styled("▀", Style::default().fg(top).bg(bottom))
                            }
                        })
                        .collect::<Vec<_>>(),
                )
            })
            .collect()
    }
}

// One in-flight decode and one cached selection, including failed loads. The
// history view redraws on each tick and can change selection during a decode.
#[derive(Default)]
pub struct HistoryPreview {
    pub enabled: bool,
    pending: Option<tokio::sync::oneshot::Receiver<(uuid::Uuid, Option<Thumbnail>)>>,
    loaded: Option<(uuid::Uuid, Option<Thumbnail>)>,
    rendered: Option<(u16, u16, Vec<Line<'static>>)>,
}

impl HistoryPreview {
    pub fn lines(
        &mut self,
        item: &meshdrop_core::HistoryItem,
        cols: u16,
        rows: u16,
        theme: Theme,
    ) -> Option<&[Line<'static>]> {
        use meshdrop_core::{HistoryKind, TransferStatus};
        if !self.enabled
            || !matches!(item.status, TransferStatus::Completed)
            || cols == 0
            || rows == 0
        {
            return None;
        }
        let HistoryKind::File {
            path: Some(path), ..
        } = &item.kind
        else {
            return None;
        };
        if let Some(rx) = &mut self.pending {
            match rx.try_recv() {
                Err(tokio::sync::oneshot::error::TryRecvError::Empty) => return None,
                result => {
                    self.pending = None;
                    self.loaded = result.ok();
                    self.rendered = None;
                }
            }
        }
        let id = item.id;
        if self.loaded.as_ref().map(|v| v.0) != Some(id) {
            let (tx, rx) = tokio::sync::oneshot::channel();
            let path = path.clone();
            self.pending = Some(rx);
            tokio::task::spawn_blocking(move || {
                let _ = tx.send((id, Thumbnail::load(&path).ok()));
            });
            return None;
        }
        let image = self.loaded.as_ref()?.1.as_ref()?;
        if self.rendered.as_ref().map(|v| (v.0, v.1)) != Some((cols, rows)) {
            self.rendered = Some((cols, rows, image.blocks(cols, rows, theme)));
        }
        Some(&self.rendered.as_ref()?.2)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const PNG: &[u8] =
        include_bytes!("../../../data/icons/hicolor/128x128/apps/com.welape.meshdrop.linux.png");

    #[test]
    fn detects_graphics_only_on_direct_terminal_connections() {
        assert_eq!(Images::detect("xterm-ghostty", "", false), Images::Kitty);
        assert_eq!(Images::detect("xterm-kitty", "", false), Images::Kitty);
        assert_eq!(
            Images::detect("xterm-256color", "iTerm.app", false),
            Images::Iterm2
        );
        assert_eq!(
            Images::detect("screen-256color", "WezTerm", true),
            Images::Blocks
        );
        assert_eq!(Images::detect("xterm-256color", "", false), Images::Blocks);
        assert_eq!(Images::Kitty.resolve(false), Images::Off);
    }

    #[test]
    fn kitty_chunks_are_quiet_bounded_and_round_trip() {
        let thumb = Thumbnail::decode(PNG, ImageFormat::Png).unwrap();
        let mut out = vec![];
        thumb.write(&mut out, Images::Kitty).unwrap();
        let text = std::str::from_utf8(&out).unwrap().trim_end();
        let chunks: Vec<_> = text.split_terminator("\x1b\\").collect();
        assert!(chunks.len() > 1);
        let mut payload = String::new();
        for (i, chunk) in chunks.iter().enumerate() {
            let (header, data) = chunk.split_once(';').unwrap();
            assert!(header.starts_with("\x1b_G") && header.contains("q=2"));
            assert_eq!(header.contains("a=T,f=100"), i == 0);
            assert_eq!(header.ends_with("m=0"), i == chunks.len() - 1);
            assert!(data.len() <= 4096);
            payload.push_str(data);
        }
        let decoded = image::load_from_memory(&STANDARD.decode(payload).unwrap()).unwrap();
        assert_eq!(decoded.to_rgba8(), thumb.pixels.to_rgba8());
    }

    #[test]
    fn iterm_previews_raster_formats_as_bounded_png() {
        for format in [
            ImageFormat::Png,
            ImageFormat::Jpeg,
            ImageFormat::Gif,
            ImageFormat::WebP,
        ] {
            let mut buf = Cursor::new(Vec::new());
            image::RgbImage::new(800, 400)
                .write_to(&mut buf, format)
                .unwrap();
            let thumb = Thumbnail::decode(buf.get_ref(), format).unwrap();
            assert_eq!((thumb.width, thumb.height), (800, 400));
            let mut output = vec![];
            thumb.write(&mut output, Images::Iterm2).unwrap();
            let text = std::str::from_utf8(&output).unwrap();
            assert!(text.starts_with("\x1b]1337;File=inline=1;"));
            let encoded = text
                .split_once(':')
                .unwrap()
                .1
                .strip_suffix("\x07\n")
                .unwrap();
            let data = STANDARD.decode(encoded).unwrap();
            assert_eq!(image::guess_format(&data).unwrap(), ImageFormat::Png);
            let image = image::load_from_memory(&data).unwrap();
            assert_eq!((image.width(), image.height()), (420, 210));
        }
    }

    #[test]
    fn blocks_pack_two_rows_and_respect_transparency() {
        let mut pixels = image::RgbaImage::new(1, 2);
        pixels.put_pixel(0, 0, image::Rgba([255, 128, 0, 255]));
        let image = Thumbnail {
            pixels: DynamicImage::ImageRgba8(pixels),
            width: 1,
            height: 2,
        };
        let theme = Theme {
            tier: ColorTier::Truecolor,
            chars: CharTier::Full,
            dark: true,
        };
        let lines = image.blocks(1, 1, theme);
        let cell = &lines[0].spans[0];
        assert_eq!(cell.content, "▀");
        assert_eq!(cell.style.fg, Some(Color::Rgb(255, 128, 0)));
        assert_eq!(cell.style.bg, Some(Color::Reset));
        let flipped = Thumbnail {
            pixels: image.pixels.flipv(),
            width: 1,
            height: 2,
        };
        let lines = flipped.blocks(1, 1, theme);
        assert_eq!(lines[0].spans[0].content, "▄");
        assert_eq!(lines[0].spans[0].style.fg, cell.style.fg);
        let indexed = image.blocks(
            1,
            1,
            Theme {
                tier: ColorTier::X256,
                ..theme
            },
        );
        assert!(matches!(
            indexed[0].spans[0].style.fg,
            Some(Color::Indexed(_))
        ));
    }

    #[test]
    fn skips_damaged_and_oversized_inputs() {
        assert!(Thumbnail::decode(&PNG[..40], ImageFormat::Png).is_err());
        let mut buf = Cursor::new(Vec::new());
        image::RgbImage::new(13_000, 1)
            .write_to(&mut buf, ImageFormat::Png)
            .unwrap();
        assert!(Thumbnail::decode(buf.get_ref(), ImageFormat::Png).is_err());
    }
}
