# Wipa Agent Guidelines

Keep changes modular, cross-platform aligned, and verified with tests before finishing.

## Canonical Docs (Read Before Architectural Changes)
- **Architecture, Wrapper Boundaries & 3-Phase Core/Wasm Roadmap:** `docs/ARCHITECTURE.md`
- **Modular Redesign & Cross-Platform Refactor Blueprint:** `docs/MODULAR_REDESIGN.md`
- **Shared Cross-Platform Contracts (Schemas, Prompts, Pricing):** `shared/README.md`
- **Platform Feature Matrix:** `docs/PLATFORM_MATRIX.md`
- **UI / Design System (Quiet Luminance & Liquid Glass):** `docs/BRAND_GUIDE.md`
- **Change Hygiene & Vibe-Coding Guardrails:** `.agents/rules/change-hygiene.md`
- **Release & Publish Workflow:** `.agents/rules/publish-workflow.md`

## Hard Rules (Enforced by Tests & Reviews)
1. **Never bypass AI/ASR/OCR wrappers:** Do NOT call `URLSession` from `Views/` or construct AI provider URLs (`generativelanguage.googleapis.com`, `api.openai.com`, `api.anthropic.com`, `/chat/completions`, `/v1/messages`) outside `AIService.swift`, `SlideOCRService.swift`, or `Services/Providers/`.
2. **Meter every AI/ASR/OCR call:** Every new provider, model, or CLI integration MUST record usage via `AIUsageTracker.shared.record(...)` and respect `@TaskLocal AIUsageContext.current`.
3. **Keep `shared/` as Single Source of Truth:** When updating models, prompts, or pricing, update `shared/` first and sync platform copies (e.g., `shared/pricing/pricing.json` → `macos/Sources/Wipa/Resources/pricing.json`).
4. **Preserve bilingual UI:** All user-facing strings on macOS MUST use `L10n.t("ไทย", "English")`.
5. **Keep secrets & weights out of git:** Never commit API keys, recordings, or model weights. Runtime data belongs in `~/Library/Application Support/Wipa/`.
6. **Confirm destructive UI actions:** Any destructive action (deleting notes, transcript segments, models, or clearing history) MUST require explicit user confirmation before executing.

## Verification Commands
```bash
# Run cross-platform architecture & shared-contract guardrails (required after any edit)
python3 scripts/check-architecture.py

# Test & build shared Rust core (Native FFI + WebAssembly)
./scripts/build-core.sh

# Run macOS unit & guardrail tests (required after macOS/shared edits)
cd macos && swift test

# Build macOS app bundle
./scripts/build-macos.sh
```
