use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MeetingExportActionItem {
    pub task: String,
    pub owner: Option<String>,
    pub due_date: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MeetingExportInput {
    pub title: String,
    pub date_label: String,
    pub overview: String,
    pub key_points: Vec<String>,
    pub decisions: Vec<String>,
    pub action_items: Vec<MeetingExportActionItem>,
}

/// Formats a canonical Markdown meeting note (identical across macOS, Windows, Android, iOS, Web).
pub fn format_meeting_markdown(input: &MeetingExportInput) -> String {
    let mut out = String::new();
    out.push_str(&format!("# {}\n", input.title.trim()));
    if !input.date_label.trim().is_empty() {
        out.push_str(&format!("*{}*\n\n", input.date_label.trim()));
    } else {
        out.push('\n');
    }

    if !input.overview.trim().is_empty() {
        out.push_str("## Overview\n");
        out.push_str(input.overview.trim());
        out.push_str("\n\n");
    }

    if !input.key_points.is_empty() {
        out.push_str("## Key Points\n");
        for point in &input.key_points {
            out.push_str(&format!("- {}\n", point.trim()));
        }
        out.push('\n');
    }

    if !input.decisions.is_empty() {
        out.push_str("## Decisions\n");
        for d in &input.decisions {
            out.push_str(&format!("- {}\n", d.trim()));
        }
        out.push('\n');
    }

    if !input.action_items.is_empty() {
        out.push_str("## Action Items\n");
        for item in &input.action_items {
            let mut meta = Vec::new();
            if let Some(owner) = &item.owner {
                if !owner.trim().is_empty() {
                    meta.push(format!("@{}", owner.trim()));
                }
            }
            if let Some(due) = &item.due_date {
                if !due.trim().is_empty() {
                    meta.push(due.trim().to_string());
                }
            }
            if meta.is_empty() {
                out.push_str(&format!("- [ ] {}\n", item.task.trim()));
            } else {
                out.push_str(&format!("- [ ] {} ({})\n", item.task.trim(), meta.join(" · ")));
            }
        }
    }

    out.trim_end().to_string()
}

/// Formats a compact chat summary for LINE / Slack.
pub fn format_meeting_chat(input: &MeetingExportInput) -> String {
    let mut lines = Vec::new();
    lines.push(format!("📝 {}", input.title.trim()));
    if !input.date_label.trim().is_empty() {
        lines.push(format!("📅 {}", input.date_label.trim()));
    }
    if !input.overview.trim().is_empty() {
        lines.push(String::new());
        lines.push(input.overview.trim().to_string());
    }
    if !input.decisions.is_empty() {
        lines.push(String::new());
        lines.push("✅ Decisions:".to_string());
        for d in &input.decisions {
            lines.push(format!("• {}", d.trim()));
        }
    }
    if !input.action_items.is_empty() {
        lines.push(String::new());
        lines.push("📌 Action Items:".to_string());
        for item in &input.action_items {
            let owner = item
                .owner
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .map(|s| format!(" [{}]", s.trim()))
                .unwrap_or_default();
            lines.push(format!("• {}{}", item.task.trim(), owner));
        }
    }
    lines.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_markdown_and_chat_consistently() {
        let input = MeetingExportInput {
            title: "Sprint Planning".into(),
            date_label: "2026-12-19".into(),
            overview: "Aligned on Phase 2 Rust Core.".into(),
            key_points: vec!["Share pricing and dictation logic".into()],
            decisions: vec!["Use Rust + FFI + Wasm".into()],
            action_items: vec![MeetingExportActionItem {
                task: "Scaffold shared/core".into(),
                owner: Some("Kaiwan".into()),
                due_date: Some("2026-12-20".into()),
            }],
        };

        let md = format_meeting_markdown(&input);
        assert!(md.contains("# Sprint Planning"));
        assert!(md.contains("- [ ] Scaffold shared/core (@Kaiwan · 2026-12-20)"));

        let chat = format_meeting_chat(&input);
        assert!(chat.contains("📝 Sprint Planning"));
        assert!(chat.contains("• Scaffold shared/core [Kaiwan]"));
    }
}
