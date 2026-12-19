use crate::pricing::AIBillingMode;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AIFeatureType {
    QuickDictate,
    VoiceEdit,
    Translate,
    MeetingSummary,
    MeetingTranscriptTranslate,
    AskWipa,
    SlideOcr,
    AsrTranscription,
    Assistant,
    ConnectionTest,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AIUsageStatus {
    Success,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AIUsageEvent {
    pub id: String,
    pub timestamp: String,
    pub platform: String,
    pub feature: AIFeatureType,
    pub provider: String,
    pub model: String,
    pub billing_mode: AIBillingMode,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub cached_input_tokens: u64,
    pub audio_seconds: f64,
    pub image_count: u64,
    #[serde(rename = "estimatedCostUSD")]
    pub estimated_cost_usd: f64,
    #[serde(rename = "estimatedSavingsUSD")]
    pub estimated_savings_usd: f64,
    pub latency_ms: u64,
    pub status: AIUsageStatus,
    #[serde(rename = "meetingID")]
    pub meeting_id: Option<String>,
    pub is_estimated: bool,
    pub error_message: Option<String>,
}

impl AIUsageEvent {
    pub fn total_tokens(&self) -> u64 {
        self.input_tokens + self.output_tokens
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExtractedTokenUsage {
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub cached_input_tokens: u64,
    pub is_estimated: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderUsageRow {
    pub provider: String,
    pub model: String,
    pub billing_mode: AIBillingMode,
    pub calls: u64,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub audio_seconds: f64,
    pub image_count: u64,
    #[serde(rename = "costUSD")]
    pub cost_usd: f64,
    #[serde(rename = "savingsUSD")]
    pub savings_usd: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FeatureUsageRow {
    pub feature: AIFeatureType,
    pub calls: u64,
    pub total_tokens: u64,
    pub audio_seconds: f64,
    #[serde(rename = "costUSD")]
    pub cost_usd: f64,
    #[serde(rename = "savingsUSD")]
    pub savings_usd: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AIUsageSummary {
    pub total_calls: u64,
    pub api_calls: u64,
    pub local_calls: u64,
    pub cli_calls: u64,
    pub failed_calls: u64,
    pub total_input_tokens: u64,
    pub total_output_tokens: u64,
    pub total_audio_seconds: f64,
    pub total_images: u64,
    #[serde(rename = "totalCostUSD")]
    pub total_cost_usd: f64,
    #[serde(rename = "totalSavingsUSD")]
    pub total_savings_usd: f64,
    pub by_provider: Vec<ProviderUsageRow>,
    pub by_feature: Vec<FeatureUsageRow>,
}

/// Platform-agnostic storage trait (SQLite on Native, IndexedDB / OPFS on Web).
pub trait UsageRepository {
    fn insert(&mut self, event: AIUsageEvent);
    fn fetch_all(&self) -> Vec<AIUsageEvent>;
    fn delete_all(&mut self);
}

pub fn extract_gemini_usage(json: &serde_json::Value) -> Option<ExtractedTokenUsage> {
    let meta = json.get("usageMetadata")?;
    let prompt = meta.get("promptTokenCount").and_then(|v| v.as_u64()).unwrap_or(0);
    let candidates = meta.get("candidatesTokenCount").and_then(|v| v.as_u64()).unwrap_or(0);
    let thoughts = meta.get("thoughtsTokenCount").and_then(|v| v.as_u64()).unwrap_or(0);
    let cached = meta.get("cachedContentTokenCount").and_then(|v| v.as_u64()).unwrap_or(0);
    if prompt == 0 && candidates == 0 && thoughts == 0 {
        return None;
    }
    Some(ExtractedTokenUsage {
        input_tokens: prompt,
        output_tokens: candidates + thoughts,
        cached_input_tokens: cached,
        is_estimated: false,
    })
}

pub fn extract_openai_usage(json: &serde_json::Value) -> Option<ExtractedTokenUsage> {
    let usage = json.get("usage")?;
    let prompt = usage.get("prompt_tokens").and_then(|v| v.as_u64()).unwrap_or(0);
    let completion = usage.get("completion_tokens").and_then(|v| v.as_u64()).unwrap_or(0);
    let cached = usage
        .get("prompt_tokens_details")
        .and_then(|d| d.get("cached_tokens"))
        .and_then(|v| v.as_u64())
        .unwrap_or(0);
    if prompt == 0 && completion == 0 {
        return None;
    }
    Some(ExtractedTokenUsage {
        input_tokens: prompt,
        output_tokens: completion,
        cached_input_tokens: cached,
        is_estimated: false,
    })
}

pub fn extract_anthropic_usage(json: &serde_json::Value) -> Option<ExtractedTokenUsage> {
    let usage = json.get("usage")?;
    let input = usage.get("input_tokens").and_then(|v| v.as_u64()).unwrap_or(0);
    let output = usage.get("output_tokens").and_then(|v| v.as_u64()).unwrap_or(0);
    let cache_read = usage.get("cache_read_input_tokens").and_then(|v| v.as_u64()).unwrap_or(0);
    let cache_create = usage.get("cache_creation_input_tokens").and_then(|v| v.as_u64()).unwrap_or(0);
    if input == 0 && output == 0 && cache_read == 0 {
        return None;
    }
    Some(ExtractedTokenUsage {
        input_tokens: input + cache_read + cache_create,
        output_tokens: output,
        cached_input_tokens: cache_read,
        is_estimated: false,
    })
}

/// Thai/English aware heuristic (~3 chars/token).
pub fn estimate_tokens(text: &str) -> u64 {
    let count = text.trim().chars().count();
    if count == 0 {
        return 0;
    }
    ((count as f64) / 3.0).ceil().max(1.0) as u64
}

pub fn aggregate(events: &[AIUsageEvent]) -> AIUsageSummary {
    let mut api_calls = 0;
    let mut local_calls = 0;
    let mut cli_calls = 0;
    let mut failed_calls = 0;
    let mut total_input = 0;
    let mut total_output = 0;
    let mut total_audio = 0.0;
    let mut total_images = 0;
    let mut total_cost = 0.0;
    let mut total_savings = 0.0;

    let mut provider_map: HashMap<(String, String, AIBillingMode), ProviderUsageRow> = HashMap::new();
    let mut feature_map: HashMap<AIFeatureType, FeatureUsageRow> = HashMap::new();

    for e in events {
        match e.billing_mode {
            AIBillingMode::ApiMetered => api_calls += 1,
            AIBillingMode::LocalFree => local_calls += 1,
            AIBillingMode::CliSubscription => cli_calls += 1,
        }
        if e.status == AIUsageStatus::Failed {
            failed_calls += 1;
        }
        total_input += e.input_tokens;
        total_output += e.output_tokens;
        total_audio += e.audio_seconds;
        total_images += e.image_count;
        total_cost += e.estimated_cost_usd;
        total_savings += e.estimated_savings_usd;

        let p_entry = provider_map
            .entry((e.provider.clone(), e.model.clone(), e.billing_mode))
            .or_insert_with(|| ProviderUsageRow {
                provider: e.provider.clone(),
                model: e.model.clone(),
                billing_mode: e.billing_mode,
                calls: 0,
                input_tokens: 0,
                output_tokens: 0,
                audio_seconds: 0.0,
                image_count: 0,
                cost_usd: 0.0,
                savings_usd: 0.0,
            });
        p_entry.calls += 1;
        p_entry.input_tokens += e.input_tokens;
        p_entry.output_tokens += e.output_tokens;
        p_entry.audio_seconds += e.audio_seconds;
        p_entry.image_count += e.image_count;
        p_entry.cost_usd += e.estimated_cost_usd;
        p_entry.savings_usd += e.estimated_savings_usd;

        let f_entry = feature_map.entry(e.feature).or_insert_with(|| FeatureUsageRow {
            feature: e.feature,
            calls: 0,
            total_tokens: 0,
            audio_seconds: 0.0,
            cost_usd: 0.0,
            savings_usd: 0.0,
        });
        f_entry.calls += 1;
        f_entry.total_tokens += e.total_tokens();
        f_entry.audio_seconds += e.audio_seconds;
        f_entry.cost_usd += e.estimated_cost_usd;
        f_entry.savings_usd += e.estimated_savings_usd;
    }

    let mut by_provider: Vec<ProviderUsageRow> = provider_map.into_values().collect();
    by_provider.sort_by(|a, b| {
        b.cost_usd
            .total_cmp(&a.cost_usd)
            .then_with(|| b.calls.cmp(&a.calls))
            .then_with(|| a.model.cmp(&b.model))
    });

    let mut by_feature: Vec<FeatureUsageRow> = feature_map.into_values().collect();
    by_feature.sort_by(|a, b| {
        b.cost_usd
            .total_cmp(&a.cost_usd)
            .then_with(|| b.calls.cmp(&a.calls))
    });

    AIUsageSummary {
        total_calls: events.len() as u64,
        api_calls,
        local_calls,
        cli_calls,
        failed_calls,
        total_input_tokens: total_input,
        total_output_tokens: total_output,
        total_audio_seconds: total_audio,
        total_images,
        total_cost_usd: total_cost,
        total_savings_usd: total_savings,
        by_provider,
        by_feature,
    }
}

pub fn build_csv(events: &[AIUsageEvent]) -> String {
    let mut lines = Vec::with_capacity(events.len() + 1);
    lines.push(
        "timestamp,platform,feature,provider,model,billing_mode,input_tokens,output_tokens,cached_input_tokens,audio_seconds,image_count,estimated_cost_usd,estimated_savings_usd,latency_ms,status,is_estimated,meeting_id"
            .to_string(),
    );
    for e in events {
        let feature = serde_json::to_value(e.feature)
            .ok()
            .and_then(|v| v.as_str().map(str::to_string))
            .unwrap_or_default();
        let billing = serde_json::to_value(e.billing_mode)
            .ok()
            .and_then(|v| v.as_str().map(str::to_string))
            .unwrap_or_default();
        let status = serde_json::to_value(e.status)
            .ok()
            .and_then(|v| v.as_str().map(str::to_string))
            .unwrap_or_default();
        let escaped_model = e.model.replace('"', "\"\"");
        lines.push(format!(
            "{},{},{},{},\"{}\",{},{},{},{},{:.1},{},{:.6},{:.6},{},{},{},{}",
            e.timestamp,
            e.platform,
            feature,
            e.provider,
            escaped_model,
            billing,
            e.input_tokens,
            e.output_tokens,
            e.cached_input_tokens,
            e.audio_seconds,
            e.image_count,
            e.estimated_cost_usd,
            e.estimated_savings_usd,
            e.latency_ms,
            status,
            if e.is_estimated { "true" } else { "false" },
            e.meeting_id.as_deref().unwrap_or("")
        ));
    }
    lines.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn extracts_provider_usage_json() {
        let g = extract_gemini_usage(&json!({
            "usageMetadata": {
                "promptTokenCount": 1200,
                "candidatesTokenCount": 300,
                "thoughtsTokenCount": 50,
                "cachedContentTokenCount": 400
            }
        }))
        .unwrap();
        assert_eq!(g.input_tokens, 1200);
        assert_eq!(g.output_tokens, 350);
        assert_eq!(g.cached_input_tokens, 400);

        let o = extract_openai_usage(&json!({
            "usage": {
                "prompt_tokens": 800,
                "completion_tokens": 200,
                "prompt_tokens_details": { "cached_tokens": 100 }
            }
        }))
        .unwrap();
        assert_eq!(o.input_tokens, 800);
        assert_eq!(o.output_tokens, 200);
        assert_eq!(o.cached_input_tokens, 100);

        let a = extract_anthropic_usage(&json!({
            "usage": {
                "input_tokens": 500,
                "output_tokens": 150,
                "cache_read_input_tokens": 300,
                "cache_creation_input_tokens": 100
            }
        }))
        .unwrap();
        assert_eq!(a.input_tokens, 900);
        assert_eq!(a.output_tokens, 150);
        assert_eq!(a.cached_input_tokens, 300);
    }
}
