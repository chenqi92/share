//! 聊天气泡（Glacier Liquid Glass 版）。
//! 支持文本、图片、视频、音频、Markdown/代码首段内联预览，以及一键打开/目录/复制操作。

use crate::components::{file_preview, rich_markdown};
use crate::mock::{ChatBody, ChatMsg, Dir};
use adw::prelude::*;
use std::path::Path;

pub enum BubbleBody<'a> {
    Text(&'a str),
    File {
        name: &'a str,
        size: &'a str,
        ext: &'a str,
        progress: Option<u32>,
        local_path: Option<&'a Path>,
    },
    Image {
        caption: &'a str,
    },
}

pub struct BubbleView<'a> {
    pub side: Dir,
    pub time: &'a str,
    pub body: BubbleBody<'a>,
    pub delivered: bool,
}

impl<'a> BubbleView<'a> {
    pub fn from_mock(msg: &'a ChatMsg) -> Self {
        let body = match &msg.body {
            ChatBody::Text(t) => BubbleBody::Text(t),
            ChatBody::File { name, size, ext } => BubbleBody::File {
                name,
                size,
                ext,
                progress: None,
                local_path: None,
            },
            ChatBody::Image { caption } => BubbleBody::Image { caption },
        };
        BubbleView {
            side: msg.side,
            time: msg.time,
            body,
            delivered: msg.delivered,
        }
    }
}

pub fn bubble(msg: &ChatMsg) -> gtk::Box {
    bubble_view(&BubbleView::from_mock(msg))
}

pub fn bubble_view(msg: &BubbleView) -> gtk::Box {
    let outer = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    let group = gtk::Box::new(gtk::Orientation::Vertical, 4);
    group.set_hexpand(false);

    match msg.side {
        Dir::Out => outer.set_halign(gtk::Align::End),
        Dir::In => outer.set_halign(gtk::Align::Start),
    }

    let body_box = gtk::Box::new(gtk::Orientation::Vertical, 8);
    match msg.side {
        Dir::Out => body_box.add_css_class("meshdrop-bubble-out"),
        Dir::In => body_box.add_css_class("meshdrop-bubble-in"),
    }
    if let Some(w) = min_bubble_width(&msg.body) {
        body_box.set_size_request(w, -1);
    }

    match &msg.body {
        BubbleBody::Text(t) => {
            body_box.append(&rich_markdown::build_message_content(t, 46));
        }
        BubbleBody::File {
            name,
            size,
            ext,
            progress,
            local_path,
        } => {
            body_box.append(&file_preview::build_rich_file_card(
                name,
                size,
                ext,
                *progress,
                *local_path,
            ));
        }
        BubbleBody::Image { caption } => {
            let frame = gtk::Box::new(gtk::Orientation::Vertical, 0);
            frame.set_overflow(gtk::Overflow::Hidden);
            frame.add_css_class("meshdrop-preview-frame");
            let img = crate::components::photo::photo(240, 144, 198.0);
            frame.append(&img);
            body_box.append(&frame);
            if !caption.is_empty() {
                let lb = gtk::Label::new(Some(*caption));
                lb.set_xalign(0.0);
                lb.set_wrap(true);
                body_box.append(&lb);
            }
        }
    }
    group.append(&body_box);

    let time_row = gtk::Box::new(gtk::Orientation::Horizontal, 4);
    match msg.side {
        Dir::Out => time_row.set_halign(gtk::Align::End),
        Dir::In => time_row.set_halign(gtk::Align::Start),
    }
    let t = gtk::Label::new(Some(msg.time));
    t.add_css_class("meshdrop-bubble-time");
    time_row.append(&t);
    if msg.delivered && matches!(msg.side, Dir::Out) {
        let ok = gtk::Label::new(Some(&*t!("bubble.delivered")));
        ok.add_css_class("meshdrop-bubble-time");
        ok.add_css_class("meshdrop-bubble-delivered");
        time_row.append(&ok);
    }
    group.append(&time_row);

    outer.append(&group);
    outer
}

fn min_bubble_width(body: &BubbleBody) -> Option<i32> {
    match body {
        BubbleBody::Text(s) => {
            let len = s.chars().count();
            if len < 12 {
                Some(130)
            } else if len < 26 {
                Some(220)
            } else {
                Some(320)
            }
        }
        BubbleBody::File { .. } => Some(290),
        BubbleBody::Image { .. } => Some(256),
    }
}
