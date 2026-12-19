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
        let safe_cached = cached_input_tokens.min(input_tokens);
        let uncached_input = input_tokens.saturating_sub(safe_cached);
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
                let input_cost = (uncached_input as f64 / 1_000_000.0) * entry.input_per_1m_usd;
                let cached_cost =
                    (safe_cached as f64 / 1_000_000.0) * entry.cached_input_per_1m_usd;
                let output_cost = (output_tokens as f64 / 1_000_000.0) * entry.output_per_1m_usd;
                let audio_cost = if input_tokens == 0 && output_tokens == 0 {
                    safe_audio_min * entry.audio_per_minute_usd
                } else {
                    0.0
                };
                let image_cost = image_count as f64 * entry.image_per_unit_usd;
                CostCalculation {
                    cost_usd: (input_cost + cached_cost + output_cost + audio_cost + image_cost)
                        .max(0.0),
                    savings_usd: 0.0,
                }
            }
        }
    }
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
    }
}
