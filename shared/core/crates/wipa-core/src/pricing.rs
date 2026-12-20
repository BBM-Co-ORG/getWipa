use serde::{Deserialize, Serialize};

/// Canonical `shared/pricing/pricing.json` embedded at compile time (Single Source of Truth).
pub const EMBEDDED_PRICING_JSON: &str = include_str!("../../../../pricing/pricing.json");

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AIBillingMode {
    ApiMetered,
    LocalFree,
    CliSubscription,
}

impl AIBillingMode {
    pub fn infer(provider: &str) -> Self {
        let p = provider.to_lowercase();
        if p.ends_with("_cli") {
            return Self::CliSubscription;
        }
        match p.as_str() {
            "openthai"
            | "openthai_asr"
            | "openthai_ocr"
            | "local_whisper"
            | "apple_speech"
            | "apple_vision"
            | "on_device" => Self::LocalFree,
            _ => Self::ApiMetered,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalBaselinePricing {
    #[serde(rename = "llmInputPer1MUSD")]
    pub llm_input_per_1m_usd: f64,
    #[serde(rename = "llmOutputPer1MUSD")]
    pub llm_output_per_1m_usd: f64,
    #[serde(rename = "asrPerMinuteUSD")]
    pub asr_per_minute_usd: f64,
    #[serde(rename = "ocrPerImageUSD")]
    pub ocr_per_image_usd: f64,
}

fn default_cache_creation_multiplier() -> f64 {
    1.0
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ModelPriceEntry {
    pub provider: String,
    pub model_pattern: String,
    #[serde(rename = "inputPer1MUSD", default)]
    pub input_per_1m_usd: f64,
    #[serde(rename = "outputPer1MUSD", default)]
    pub output_per_1m_usd: f64,
    #[serde(rename = "cachedInputPer1MUSD", default)]
    pub cached_input_per_1m_usd: f64,
    #[serde(rename = "audioInputPer1MUSD", default)]
    pub audio_input_per_1m_usd: f64,
    #[serde(
        rename = "cacheCreationMultiplier",
        default = "default_cache_creation_multiplier"
    )]
    pub cache_creation_multiplier: f64,
    #[serde(rename = "audioPerMinuteUSD", default)]
    pub audio_per_minute_usd: f64,
    #[serde(rename = "imagePerUnitUSD", default)]
    pub image_per_unit_usd: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PricingCatalog {
    pub version: u32,
    pub updated_at: String,
    pub usd_to_thb: f64,
    pub local_baseline: LocalBaselinePricing,
    pub models: Vec<ModelPriceEntry>,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CostCalculation {
    pub cost_usd: f64,
    pub savings_usd: f64,
}

impl PricingCatalog {
    /// Loads the embedded canonical `shared/pricing/pricing.json`.
    pub fn embedded() -> Result<Self, serde_json::Error> {
        serde_json::from_str(EMBEDDED_PRICING_JSON)
    }

    /// Finds the most specific pricing entry for `(provider, model)`:
    /// exact match -> longest prefix match -> longest substring match -> wildcard `*`.
    pub fn price_entry(&self, provider: &str, model: &str) -> Option<&ModelPriceEntry> {
        let p = provider.to_lowercase();
        let m = model.trim().to_lowercase();

        let candidates: Vec<&ModelPriceEntry> = self
            .models
            .iter()
            .filter(|e| e.provider.to_lowercase() == p)
            .collect();
        if candidates.is_empty() {
            return None;
        }

        if let Some(exact) = candidates
            .iter()
            .find(|e| e.model_pattern.to_lowercase() == m)
        {
            return Some(exact);
        }

        let mut non_wildcard: Vec<&ModelPriceEntry> = candidates
            .iter()
            .copied()
            .filter(|e| e.model_pattern != "*")
            .collect();
        non_wildcard.sort_by(|a, b| b.model_pattern.len().cmp(&a.model_pattern.len()));

        if let Some(prefix) = non_wildcard
            .iter()
            .find(|e| m.starts_with(&e.model_pattern.to_lowercase()))
        {
            return Some(prefix);
        }

        if let Some(contains) = non_wildcard
            .iter()
            .find(|e| m.contains(&e.model_pattern.to_lowercase()))
        {
            return Some(contains);
        }

        candidates.into_iter().find(|e| e.model_pattern == "*")
    }

    #[allow(clippy::too_many_arguments)]
    pub fn calculate_cost_and_savings(
        &self,
        provider: &str,
        model: &str,
        billing_mode: AIBillingMode,
        input_tokens: u64,
        output_tokens: u64,
        cached_input_tokens: u64,
        audio_seconds: f64,
        image_count: u64,
    ) -> CostCalculation {
        self.calculate_cost_and_savings_detailed(
            provider,
            model,
            billing_mode,
            input_tokens,
            output_tokens,
            cached_input_tokens,
            audio_seconds,
            image_count,
            0,
            0,
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub fn calculate_cost_and_savings_detailed(
        &self,
        provider: &str,
        model: &str,
        billing_mode: AIBillingMode,
        input_tokens: u64,
        output_tokens: u64,
        cached_input_tokens: u64,
        audio_seconds: f64,
        image_count: u64,
        audio_input_tokens: u64,
        cache_creation_input_tokens: u64,
    ) -> CostCalculation {
        let safe_cached = cached_input_tokens.min(input_tokens);
        let safe_cache_create =
            cache_creation_input_tokens.min(input_tokens.saturating_sub(safe_cached));
        let uncached_input = input_tokens
            .saturating_sub(safe_cached)
            .saturating_sub(safe_cache_create);
        let safe_audio_min = audio_seconds.max(0.0) / 60.0;

        match billing_mode {
            AIBillingMode::CliSubscription => CostCalculation {
                cost_usd: 0.0,
                savings_usd: 0.0,
            },
            AIBillingMode::LocalFree => {
                let token_savings = (input_tokens as f64 / 1_000_000.0)
                    * self.local_baseline.llm_input_per_1m_usd
                    + (output_tokens as f64 / 1_000_000.0)
                        * self.local_baseline.llm_output_per_1m_usd;
                let audio_savings = safe_audio_min * self.local_baseline.asr_per_minute_usd;
                let ocr_savings = if input_tokens == 0 && output_tokens == 0 {
                    image_count as f64 * self.local_baseline.ocr_per_image_usd
                } else {
                    0.0
                };
                CostCalculation {
                    cost_usd: 0.0,
                    savings_usd: (token_savings + audio_savings + ocr_savings).max(0.0),
                }
            }
            AIBillingMode::ApiMetered => {
                let Some(entry) = self.price_entry(provider, model) else {
                    return CostCalculation {
                        cost_usd: 0.0,
                        savings_usd: 0.0,
                    };
                };
                let inferred_audio_tokens = if audio_input_tokens > 0 {
                    audio_input_tokens
                } else if entry.audio_input_per_1m_usd > 0.0
                    && audio_seconds > 0.0
                    && uncached_input > 0
                {
                    (audio_seconds.max(0.0) * 32.0).ceil() as u64
                } else {
                    0
                };
                let safe_audio_input = inferred_audio_tokens.min(uncached_input);
                let text_input = uncached_input.saturating_sub(safe_audio_input);
                let audio_input_rate = if entry.audio_input_per_1m_usd > 0.0 {
                    entry.audio_input_per_1m_usd
                } else {
                    entry.input_per_1m_usd
                };
                let cache_create_mult = if entry.cache_creation_multiplier > 0.0 {
                    entry.cache_creation_multiplier
                } else {
                    1.0
                };

                let text_input_cost = (text_input as f64 / 1_000_000.0) * entry.input_per_1m_usd;
                let audio_input_cost = (safe_audio_input as f64 / 1_000_000.0) * audio_input_rate;
                let cached_cost =
                    (safe_cached as f64 / 1_000_000.0) * entry.cached_input_per_1m_usd;
                let cache_create_cost = (safe_cache_create as f64 / 1_000_000.0)
                    * entry.input_per_1m_usd
                    * cache_create_mult;
                let output_cost = (output_tokens as f64 / 1_000_000.0) * entry.output_per_1m_usd;
                let audio_cost = if input_tokens == 0 && output_tokens == 0 {
                    safe_audio_min * entry.audio_per_minute_usd
                } else {
                    0.0
                };
                let image_cost = image_count as f64 * entry.image_per_unit_usd;
                CostCalculation {
                    cost_usd: (text_input_cost
                        + audio_input_cost
                        + cached_cost
                        + cache_create_cost
                        + output_cost
                        + audio_cost
                        + image_cost)
                        .max(0.0),
                    savings_usd: 0.0,
                }
            }
        }
    }
}

/// Returns true if hard monthly budget enforcement should block paid cloud API calls.
pub fn is_monthly_budget_exceeded(spent_usd: f64, budget_usd: f64, enforce: bool) -> bool {
    enforce && budget_usd > 0.0 && spent_usd >= budget_usd
}

/// Returns `Some(80)` or `Some(100)` when monthly spend crosses a new alert threshold.
pub fn evaluate_budget_threshold_crossed(
    spent_usd: f64,
    budget_usd: f64,
    last_alerted_threshold: u8,
) -> Option<u8> {
    if budget_usd <= 0.0 {
        return None;
    }
    let ratio = spent_usd / budget_usd;
    if ratio >= 1.0 && last_alerted_threshold < 100 {
        return Some(100);
    }
    if ratio >= 0.8 && last_alerted_threshold < 80 {
        return Some(80);
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn embedded_pricing_loads_and_matches_swift_parity() {
        let catalog = PricingCatalog::embedded().expect("embedded pricing.json must parse");
        assert!(catalog.version >= 1);
        assert!(catalog.usd_to_thb > 1.0);

        let gemini = catalog.calculate_cost_and_savings(
            "gemini",
            "gemini-2.5-flash-preview-09",
            AIBillingMode::ApiMetered,
            1_000_000,
            100_000,
            200_000,
            0.0,
            0,
        );
        assert!((gemini.cost_usd - 0.505).abs() < 1e-6);
        assert_eq!(gemini.savings_usd, 0.0);

        let whisper = catalog.calculate_cost_and_savings(
            "openai",
            "whisper-1",
            AIBillingMode::ApiMetered,
            0,
            0,
            0,
            120.0,
            0,
        );
        assert!((whisper.cost_usd - 0.012).abs() < 1e-6);

        let local_asr = catalog.calculate_cost_and_savings(
            "local_whisper",
            "sherpa-onnx-whisper-turbo",
            AIBillingMode::LocalFree,
            0,
            0,
            0,
            600.0,
            0,
        );
        assert_eq!(local_asr.cost_usd, 0.0);
        assert!((local_asr.savings_usd - 0.06).abs() < 1e-6);

        // Gemini 2.5 Flash audio input ($1.00/1M) + text input ($0.30/1M) + output ($2.50/1M) = $3.80
        let gemini_audio = catalog.calculate_cost_and_savings_detailed(
            "gemini",
            "gemini-2.5-flash",
            AIBillingMode::ApiMetered,
            2_000_000,
            1_000_000,
            0,
            60.0,
            0,
            1_000_000,
            0,
        );
        assert!((gemini_audio.cost_usd - 3.80).abs() < 1e-6);

        // Anthropic Sonnet 4 cache creation 1.25x ($3.75) + regular input ($3.00) + cache read ($0.30) = $7.05
        let anthropic_cache = catalog.calculate_cost_and_savings_detailed(
            "claude_api",
            "claude-sonnet-4-5",
            AIBillingMode::ApiMetered,
            3_000_000,
            0,
            1_000_000,
            0.0,
            0,
            0,
            1_000_000,
        );
        assert!((anthropic_cache.cost_usd - 7.05).abs() < 1e-6);

        // Remote OpenThai LLM & OCR entries
        let openthai_remote = catalog.calculate_cost_and_savings(
            "openthai",
            "typhoon-v2.5",
            AIBillingMode::ApiMetered,
            1_000_000,
            500_000,
            0,
            0.0,
            0,
        );
        assert!((openthai_remote.cost_usd - 1.50).abs() < 1e-6);

        // Budget guard helpers
        assert!(!is_monthly_budget_exceeded(4.99, 5.0, true));
        assert!(is_monthly_budget_exceeded(5.0, 5.0, true));
        assert!(!is_monthly_budget_exceeded(10.0, 5.0, false));
        assert_eq!(evaluate_budget_threshold_crossed(8.0, 10.0, 0), Some(80));
        assert_eq!(evaluate_budget_threshold_crossed(9.0, 10.0, 80), None);
        assert_eq!(evaluate_budget_threshold_crossed(10.0, 10.0, 80), Some(100));
    }
}
