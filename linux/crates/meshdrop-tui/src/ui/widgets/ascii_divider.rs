//! Clean TUI section header (retired noisy `+ - - - +` / `──` ASCII divider lines).

use crate::ui::theme::Theme;
use ratatui::layout::Rect;
use ratatui::style::{Modifier, Style};
use ratatui::text::{Line, Span};
use ratatui::widgets::Paragraph;
use ratatui::Frame;

pub fn render(f: &mut Frame, area: Rect, theme: &Theme, label: &str) {
    if area.width < 4 || area.height < 1 {
        return;
    }
    let cleaned = label
        .trim_matches(|c: char| c == '─' || c == '-' || c == '+' || c.is_whitespace());
    let line = Line::from(vec![
        Span::raw("  "),
        Span::styled(
            cleaned.to_string(),
            Style::default().fg(theme.lime()).add_modifier(Modifier::BOLD),
        ),
    ]);
    f.render_widget(Paragraph::new(line), area);
}
