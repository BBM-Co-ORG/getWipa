#ifndef WIPA_CORE_H
#define WIPA_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Frees any heap-allocated UTF-8 string returned by wipa_* functions. */
void wipa_free_string(char *ptr);

/* Returns semantic version string of wipa-core. Caller must free with wipa_free_string. */
char *wipa_core_version(void);

/* Calculates cost & local savings from JSON request using embedded shared/pricing/pricing.json. */
char *wipa_calculate_cost_json(const char *request_json);

/* Aggregates a JSON array of AIUsageEvent into AIUsageSummary JSON. */
char *wipa_aggregate_usage_json(const char *events_json);

/* Returns true if short, single-script dictation text can bypass cloud LLM polish. */
bool wipa_can_fast_local_polish(const char *raw_text, const char *style_str);

/* Deterministic local cleanup (fillers + backtrack cues + whitespace). */
char *wipa_clean_dictation_locally(const char *raw_text, const char *style_str);

/* Detects trailing voice auto-submit cue and returns AutoSubmitResult JSON. */
char *wipa_detect_auto_submit_json(const char *text);

/* Computes 64-bit dHash from a 9x8 (72-byte) row-major grayscale luma buffer. */
uint64_t wipa_compute_dhash_64(const uint8_t *luma_ptr, size_t len);

/* Returns true if transcript text is likely a Whisper silence/noise hallucination. */
bool wipa_is_likely_silence_hallucination(const char *text);

/* Formats MeetingExportInput JSON to canonical Markdown. */
char *wipa_format_meeting_markdown_json(const char *input_json);

/* Formats MeetingExportInput JSON to compact LINE/Slack chat summary. */
char *wipa_format_meeting_chat_json(const char *input_json);

#ifdef __cplusplus
}
#endif

#endif /* WIPA_CORE_H */
