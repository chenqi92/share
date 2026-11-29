//! 多媒体与文档内联直渲预览与一键快捷操作（GTK4）。
//! 支持：
//!   - 图片内联缩略图 (`gtk::Picture`)
//!   - 本地视频内联播放器 (`gtk::Video`) 与音频播放条 (`gtk::MediaControls`)
//!   - Markdown / 代码 / 文本首段内联预览（读取前 2 KB）
//!   - PDF / 通用文件冰川卡片
//!   - 一键打开 (`gio::AppInfo::launch_default_for_uri`)、打开所在目录、复制

use crate::components::file_chip;
use adw::prelude::*;
use std::io::Read;
use std::path::Path;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FileCategory {
    Image,
    Video,
    Audio,
    Pdf,
    TextOrCode,
    Other,
}

pub fn categorize(ext: &str) -> FileCategory {
    match ext.trim_start_matches('.').to_ascii_lowercase().as_str() {
        "png" | "jpg" | "jpeg" | "gif" | "webp" | "bmp" | "svg" | "avif" | "tif" | "tiff" => {
            FileCategory::Image
        }
        "mp4" | "mov" | "mkv" | "webm" | "m4v" | "avi" => FileCategory::Video,
        "mp3" | "wav" | "flac" | "m4a" | "ogg" | "aac" | "opus" => FileCategory::Audio,
        "pdf" => FileCategory::Pdf,
        "md" | "markdown" | "txt" | "json" | "toml" | "yaml" | "yml" | "rs" | "py" | "js"
        | "ts" | "tsx" | "jsx" | "c" | "cpp" | "h" | "hpp" | "cs" | "go" | "java" | "kt"
        | "swift" | "sh" | "zsh" | "css" | "html" | "xml" | "csv" | "log" | "ini" | "conf"
        | "sql" => FileCategory::TextOrCode,
        _ => FileCategory::Other,
    }
}

/// 用系统默认应用打开本地文件或目录（基于 `gio::AppInfo::launch_default_for_uri`）。
pub fn open_path(path: &Path) {
    let uri = gtk::gio::File::for_path(path).uri();
    if let Err(e) =
        gtk::gio::AppInfo::launch_default_for_uri(&uri, gtk::gio::AppLaunchContext::NONE)
    {
        log::warn!("launch_default_for_uri failed for {}: {}", uri, e);
    }
}

/// 打开文件所在目录。
pub fn open_parent_folder(path: &Path) {
    let dir = path.parent().unwrap_or(path);
    open_path(dir);
}

/// 复制文本/代码文件内容（若可读）或文件路径/URI 到系统剪贴板。
pub fn copy_file_to_clipboard(path: &Path, ext: &str) {
    let Some(display) = gtk::gdk::Display::default() else {
        return;
    };
    let cb = display.clipboard();
    if categorize(ext) == FileCategory::TextOrCode {
        if let Some(snippet) = read_text_head(path, 256 * 1024) {
            cb.set_text(&snippet);
            return;
        }
    }
    let gfile = gtk::gio::File::for_path(path);
    let list = gtk::gdk::FileList::from_array(&[gfile]);
    let provider = gtk::gdk::ContentProvider::for_value(&list.to_value());
    if cb.set_content(Some(&provider)).is_err() {
        cb.set_text(&path.display().to_string());
    }
}

/// 读取文本文件头部字节并安全转成 UTF-8（遇到二进制 NUL 字节返回 None）。
pub fn read_text_head(path: &Path, max_bytes: usize) -> Option<String> {
    let f = std::fs::File::open(path).ok()?;
    let mut buf = Vec::with_capacity(max_bytes.min(4096));
    f.take(max_bytes as u64).read_to_end(&mut buf).ok()?;
    if buf.is_empty() || buf.contains(&0) {
        return None;
    }
    Some(String::from_utf8_lossy(&buf).into_owned())
}

/// 生成前若干行的紧凑内联摘要。
pub fn read_inline_snippet(path: &Path) -> Option<String> {
    let raw = read_text_head(path, 2048)?;
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let mut lines: Vec<&str> = Vec::new();
    for line in trimmed.lines().take(9) {
        lines.push(line);
    }
    let mut joined = lines.join("\n");
    if joined.chars().count() > 520 {
        joined = joined.chars().take(520).collect::<String>() + "…";
    } else if trimmed.lines().count() > 9 {
        joined.push_str("\n…");
    }
    Some(joined)
}

/// 构建完整富媒体/文档预览 + 一键操作栏。
pub fn build_rich_file_card(
    name: &str,
    size: &str,
    ext: &str,
    progress: Option<u32>,
    local_path: Option<&Path>,
) -> gtk::Box {
    let root = gtk::Box::new(gtk::Orientation::Vertical, 8);
    root.set_hexpand(true);

    let usable_path = local_path.filter(|p| p.exists());
    let cat = categorize(ext);

    match (cat, usable_path) {
        (FileCategory::Image, Some(p)) => {
            let frame = gtk::Box::new(gtk::Orientation::Vertical, 0);
            frame.set_overflow(gtk::Overflow::Hidden);
            frame.add_css_class("meshdrop-preview-frame");
            frame.set_size_request(260, 176);

            let pic = gtk::Picture::for_file(&gtk::gio::File::for_path(p));
            pic.set_can_shrink(true);
            pic.set_content_fit(gtk::ContentFit::Cover);
            pic.set_hexpand(true);
            pic.set_vexpand(true);
            frame.append(&pic);

            let click = gtk::GestureClick::new();
            let p_open = p.to_path_buf();
            click.connect_released(move |_, _, _, _| {
                open_path(&p_open);
            });
            frame.add_controller(click);
            root.append(&frame);
            root.append(&compact_file_meta(name, size, progress));
        }
        (FileCategory::Video, Some(p)) => {
            let frame = gtk::Box::new(gtk::Orientation::Vertical, 0);
            frame.set_overflow(gtk::Overflow::Hidden);
            frame.add_css_class("meshdrop-preview-frame");
            frame.set_size_request(280, 180);

            let video = gtk::Video::for_file(Some(&gtk::gio::File::for_path(p)));
            video.set_autoplay(false);
            video.set_loop(false);
            video.set_hexpand(true);
            video.set_vexpand(true);
            frame.append(&video);

            root.append(&frame);
            root.append(&compact_file_meta(name, size, progress));
        }
        (FileCategory::Audio, Some(p)) => {
            root.append(&file_chip::chip(name, size, ext, progress));
            let audio_box = gtk::Box::new(gtk::Orientation::Vertical, 0);
            audio_box.add_css_class("meshdrop-preview-frame");
            audio_box.set_size_request(268, -1);
            audio_box.set_margin_top(2);
            let media = gtk::MediaFile::for_file(&gtk::gio::File::for_path(p));
            let controls = gtk::MediaControls::new(Some(&media));
            controls.set_hexpand(true);
            audio_box.append(&controls);
            root.append(&audio_box);
        }
        (FileCategory::TextOrCode, Some(p)) => {
            root.append(&file_chip::chip(name, size, ext, progress));
            if let Some(snippet) = read_inline_snippet(p) {
                let is_md = matches!(
                    ext.trim_start_matches('.').to_ascii_lowercase().as_str(),
                    "md" | "markdown"
                );
                let code_box = gtk::Box::new(gtk::Orientation::Vertical, 0);
                code_box.add_css_class("meshdrop-code-snippet");
                if is_md {
                    code_box.append(&crate::components::rich_markdown::render_blocks_widget(
                        &snippet, 44,
                    ));
                } else {
                    let lb = gtk::Label::new(Some(&snippet));
                    lb.set_halign(gtk::Align::Start);
                    lb.set_xalign(0.0);
                    lb.set_wrap(true);
                    lb.set_wrap_mode(gtk::pango::WrapMode::WordChar);
                    lb.set_max_width_chars(46);
                    lb.set_selectable(true);
                    code_box.append(&lb);
                }
                root.append(&code_box);
            }
        }
        (FileCategory::Pdf, maybe_p) => {
            let banner = gtk::Box::new(gtk::Orientation::Horizontal, 10);
            banner.add_css_class("meshdrop-preview-frame");
            banner.set_margin_bottom(2);
            let inner = gtk::Box::new(gtk::Orientation::Horizontal, 10);
            inner.set_margin_top(10);
            inner.set_margin_bottom(10);
            inner.set_margin_start(12);
            inner.set_margin_end(12);
            inner.append(&file_chip::paper_icon("PDF", 34, 42));
            let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
            col.set_valign(gtk::Align::Center);
            col.set_hexpand(true);
            let nm = gtk::Label::new(Some(name));
            nm.add_css_class("meshdrop-card-title");
            nm.set_halign(gtk::Align::Start);
            nm.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
            col.append(&nm);
            let sz = gtk::Label::new(Some(&format!("PDF · {}", size)));
            sz.add_css_class("meshdrop-meta");
            sz.set_halign(gtk::Align::Start);
            col.append(&sz);
            inner.append(&col);
            banner.append(&inner);
            if let Some(p) = maybe_p {
                let click = gtk::GestureClick::new();
                let p_open = p.to_path_buf();
                click.connect_released(move |_, _, _, _| {
                    open_path(&p_open);
                });
                banner.add_controller(click);
            }
            root.append(&banner);
            if let Some(pr) = progress {
                let bar = gtk::ProgressBar::new();
                bar.set_fraction(pr as f64 / 100.0);
                root.append(&bar);
            }
        }
        _ => {
            root.append(&file_chip::chip(name, size, ext, progress));
        }
    }

    if let Some(p) = usable_path {
        root.append(&build_file_actions(p, ext));
    }

    root
}

fn compact_file_meta(name: &str, size: &str, progress: Option<u32>) -> gtk::Box {
    let col = gtk::Box::new(gtk::Orientation::Vertical, 3);
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let nm = gtk::Label::new(Some(name));
    nm.add_css_class("meshdrop-card-title");
    nm.set_halign(gtk::Align::Start);
    nm.set_hexpand(true);
    nm.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
    row.append(&nm);

    let sz = gtk::Label::new(Some(size));
    sz.add_css_class("meshdrop-meta");
    row.append(&sz);
    col.append(&row);

    if let Some(p) = progress {
        let bar = gtk::ProgressBar::new();
        bar.set_fraction(p as f64 / 100.0);
        col.append(&bar);
    }
    col
}

pub fn build_file_actions(path: &Path, ext: &str) -> gtk::Box {
    let row = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    row.set_halign(gtk::Align::Start);

    let open_btn = gtk::Button::with_label(&t!("common.open"));
    open_btn.add_css_class("meshdrop-bubble-action");
    let p1 = path.to_path_buf();
    open_btn.connect_clicked(move |_| open_path(&p1));
    row.append(&open_btn);

    let folder_btn = gtk::Button::with_label(&t!("common.open_folder"));
    folder_btn.add_css_class("meshdrop-bubble-action");
    let p2 = path.to_path_buf();
    folder_btn.connect_clicked(move |_| open_parent_folder(&p2));
    row.append(&folder_btn);

    let copy_btn = gtk::Button::with_label(&t!("common.copy"));
    copy_btn.add_css_class("meshdrop-bubble-action");
    let p3 = path.to_path_buf();
    let ext_owned = ext.to_string();
    copy_btn.connect_clicked(move |_| copy_file_to_clipboard(&p3, &ext_owned));
    row.append(&copy_btn);

    row
}

pub fn build_text_copy_action(text: &str) -> gtk::Button {
    let copy_btn = gtk::Button::with_label(&t!("common.copy"));
    copy_btn.add_css_class("meshdrop-bubble-action");
    copy_btn.set_halign(gtk::Align::End);
    let content = text.to_string();
    copy_btn.connect_clicked(move |_| {
        if let Some(display) = gtk::gdk::Display::default() {
            display.clipboard().set_text(&content);
        }
    });
    copy_btn
}
