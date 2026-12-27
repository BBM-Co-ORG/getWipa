#!/usr/bin/env python3
"""
Wipa Cross-Platform Architecture Guardrail Checker
Enforces rules from AGENTS.md and docs/ARCHITECTURE.md across all platforms
(shared/, macos/, android/, and upcoming ios/, windows/, web/).

Usage:
    python3 scripts/check-architecture.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

AI_ENDPOINT_FRAGMENTS = (
    "generativelanguage.googleapis.com",
    "api.openai.com",
    "api.anthropic.com",
    "/chat/completions",
    "/v1/messages",
)

REQUIRED_CLOUD_PRICING_PROVIDERS = (
    "gemini",
    "claude_api",
    "openai",
    "openai_compatible",
    "anthropic_compatible",
)


def check_shared_contracts(violations: list[str], checked: list[str]) -> None:
    shared_json_files = [
        REPO_ROOT / "shared/pricing/pricing.json",
        REPO_ROOT / "shared/schemas/usage-event.schema.json",
        REPO_ROOT / "shared/schemas/plugin-manifest.schema.json",
        REPO_ROOT / "shared/schemas/wipa-models.schema.json",
        REPO_ROOT / "shared/prompts/prompts.json",
    ]
    for path in shared_json_files:
        if not path.exists():
            violations.append(f"Missing canonical shared contract: {path.relative_to(REPO_ROOT)}")
            continue
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            violations.append(f"Invalid JSON in {path.relative_to(REPO_ROOT)}: {exc}")

    shared_pricing_path = REPO_ROOT / "shared/pricing/pricing.json"
    if not shared_pricing_path.exists():
        return

    shared_pricing = json.loads(shared_pricing_path.read_text(encoding="utf-8"))
    models = shared_pricing.get("models", [])
    wildcard_providers = {
        m.get("provider", "").lower()
        for m in models
        if m.get("modelPattern") == "*"
    }
    for provider in REQUIRED_CLOUD_PRICING_PROVIDERS:
        if provider not in wildcard_providers:
            violations.append(
                f"shared/pricing/pricing.json: missing wildcard ('*') fallback entry for provider '{provider}'."
            )

    # Every platform copy of pricing.json that exists must match shared/pricing/pricing.json
    platform_pricing_copies = [
        REPO_ROOT / "macos/Sources/Wipa/Resources/pricing.json",
        REPO_ROOT / "android/app/src/main/assets/pricing.json",
        REPO_ROOT / "ios/Sources/Wipa/Resources/pricing.json",
        REPO_ROOT / "windows/Resources/pricing.json",
        REPO_ROOT / "web/src/shared/pricing.json",
    ]
    for copy_path in platform_pricing_copies:
        if not copy_path.exists():
            continue
        try:
            copy_data = json.loads(copy_path.read_text(encoding="utf-8"))
            if copy_data != shared_pricing:
                violations.append(
                    f"{copy_path.relative_to(REPO_ROOT)} is out of sync with shared/pricing/pricing.json."
                )
        except Exception as exc:
            violations.append(f"Invalid JSON in {copy_path.relative_to(REPO_ROOT)}: {exc}")

    checked.append("shared/")


def check_shared_core(violations: list[str], checked: list[str]) -> None:
    core_toml = REPO_ROOT / "shared/core/crates/wipa-core/Cargo.toml"
    if not core_toml.exists():
        return

    content = core_toml.read_text(encoding="utf-8", errors="replace")
    banned_deps = ("reqwest", "tokio", "rusqlite", "objc", "windows-sys", "jni")
    for dep in banned_deps:
        if f"{dep} " in content or f"{dep}=" in content or f"{dep}." in content:
            violations.append(
                f"shared/core/crates/wipa-core/Cargo.toml: wipa-core must stay OS/runtime-free (found '{dep}'). Put platform adapters in FFI/Wasm/platform crates."
            )

    checked.append("shared/core/")


def check_swift_platform(
    platform_name: str,
    sources_root: Path,
    allowed_wrapper_files: set[str],
    violations: list[str],
    checked: list[str],
) -> None:
    if not sources_root.exists():
        return

    for file_path in sorted(sources_root.rglob("*.swift")):
        rel = file_path.relative_to(sources_root).as_posix()
        repo_rel = file_path.relative_to(REPO_ROOT).as_posix()
        lines = file_path.read_text(encoding="utf-8", errors="replace").splitlines()

        if rel.startswith("Views/"):
            for idx, line in enumerate(lines, start=1):
                if "URLSession." in line:
                    violations.append(
                        f"{repo_rel}:{idx}: Views must not call URLSession directly (route through Services/Wrappers)."
                    )

        # Platform-agnostic layers must not import macOS hardware/UI frameworks directly
        is_platform_agnostic_layer = (
            rel.startswith(("Core/", "Features/", "Models/", "Storage/"))
            and rel != "Core/Ports/MacOSHardwareAdapters.swift"
        )
        if is_platform_agnostic_layer:
            forbidden_imports = (
                "import AppKit",
                "import ScreenCaptureKit",
                "import Carbon",
                "import AVFoundation",
                "import Vision",
                "import Speech",
                "import EventKit",
                "import IOKit",
            )
            for idx, line in enumerate(lines, start=1):
                stripped = line.strip()
                if stripped in forbidden_imports:
                    violations.append(
                        f"{repo_rel}:{idx}: Platform-agnostic layer must not '{stripped}' directly (use HardwarePorts/Adapters)."
                    )

        if rel.startswith("Features/"):
            forbidden_singletons = (
                "AudioRecorderService.shared",
                "WipaSoundService.shared",
                "FloatingMeetingBarController.shared",
            )
            for idx, line in enumerate(lines, start=1):
                for singleton in forbidden_singletons:
                    if singleton in line:
                        violations.append(
                            f"{repo_rel}:{idx}: Features must access '{singleton}' through PlatformHardwarePorts instead of directly."
                        )

        is_allowed = (
            file_path.name in allowed_wrapper_files
            or rel.startswith("Services/Providers/")
            or "/Providers/" in rel
        )
        if not is_allowed:
            for idx, line in enumerate(lines, start=1):
                if "URL(string:" not in line and "URLComponents(string:" not in line:
                    continue
                for fragment in AI_ENDPOINT_FRAGMENTS:
                    if fragment in line:
                        violations.append(
                            f"{repo_rel}:{idx}: Direct AI endpoint '{fragment}' outside allowed wrappers. See docs/ARCHITECTURE.md."
                        )

    checked.append(platform_name)


def check_android(violations: list[str], checked: list[str]) -> None:
    sources_root = REPO_ROOT / "android/app/src/main/java"
    if not sources_root.exists():
        return

    allowed_wrapper_files = {"AiPolishService.kt", "OpenThaiAsrClient.kt"}
    http_tokens = ("OkHttpClient", "HttpURLConnection", "openConnection(")

    for file_path in sorted(sources_root.rglob("*.kt")):
        rel = file_path.relative_to(sources_root).as_posix()
        repo_rel = file_path.relative_to(REPO_ROOT).as_posix()
        lines = file_path.read_text(encoding="utf-8", errors="replace").splitlines()

        if "/ui/" in f"/{rel}":
            for idx, line in enumerate(lines, start=1):
                for tok in http_tokens:
                    if tok in line:
                        violations.append(
                            f"{repo_rel}:{idx}: Android UI layer must not invoke HTTP clients ('{tok}') directly."
                        )

        is_allowed = (
            file_path.name in allowed_wrapper_files
            or "/providers/" in f"/{rel}".lower()
            or "/core/" in f"/{rel}".lower()
        )
        if not is_allowed:
            for idx, line in enumerate(lines, start=1):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*"):
                    continue
                for fragment in AI_ENDPOINT_FRAGMENTS:
                    if fragment in line:
                        violations.append(
                            f"{repo_rel}:{idx}: Direct AI endpoint '{fragment}' outside allowed Android wrappers. See docs/ARCHITECTURE.md."
                        )

    checked.append("android/")


def check_web(violations: list[str], checked: list[str]) -> None:
    sources_root = REPO_ROOT / "web/src"
    if not sources_root.exists():
        return

    for file_path in sorted(sources_root.rglob("*")):
        if file_path.suffix not in {".ts", ".tsx", ".js", ".jsx"}:
            continue
        rel = file_path.relative_to(sources_root).as_posix()
        repo_rel = file_path.relative_to(REPO_ROOT).as_posix()
        lines = file_path.read_text(encoding="utf-8", errors="replace").splitlines()

        if rel.startswith("components/") or rel.startswith("pages/"):
            for idx, line in enumerate(lines, start=1):
                if "fetch(" in line or "axios." in line:
                    for fragment in AI_ENDPOINT_FRAGMENTS:
                        if fragment in line:
                            violations.append(
                                f"{repo_rel}:{idx}: Web UI must not call AI endpoints directly (route through core/providers)."
                            )

        is_allowed = rel.startswith("core/") or rel.startswith("providers/") or "/providers/" in rel
        if not is_allowed:
            for idx, line in enumerate(lines, start=1):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*"):
                    continue
                for fragment in AI_ENDPOINT_FRAGMENTS:
                    if fragment in line:
                        violations.append(
                            f"{repo_rel}:{idx}: Direct AI endpoint '{fragment}' outside web core/providers. See docs/ARCHITECTURE.md."
                        )

    checked.append("web/")


def check_windows(violations: list[str], checked: list[str]) -> None:
    sources_root = REPO_ROOT / "windows"
    if not sources_root.exists():
        return

    for file_path in sorted(sources_root.rglob("*.cs")):
        rel = file_path.relative_to(sources_root).as_posix()
        repo_rel = file_path.relative_to(REPO_ROOT).as_posix()
        lines = file_path.read_text(encoding="utf-8", errors="replace").splitlines()

        if "/Views/" in f"/{rel}":
            for idx, line in enumerate(lines, start=1):
                if "HttpClient" in line:
                    violations.append(
                        f"{repo_rel}:{idx}: Windows Views must not use HttpClient directly."
                    )

        is_allowed = "/Providers/" in f"/{rel}" or "/Core/" in f"/{rel}"
        if not is_allowed:
            for idx, line in enumerate(lines, start=1):
                stripped = line.strip()
                if stripped.startswith("//"):
                    continue
                for fragment in AI_ENDPOINT_FRAGMENTS:
                    if fragment in line:
                        violations.append(
                            f"{repo_rel}:{idx}: Direct AI endpoint '{fragment}' outside Windows Providers/Core. See docs/ARCHITECTURE.md."
                        )

    checked.append("windows/")


def main() -> int:
    violations: list[str] = []
    checked: list[str] = []

    check_shared_contracts(violations, checked)
    check_shared_core(violations, checked)
    check_swift_platform(
        "macos/",
        REPO_ROOT / "macos/Sources/Wipa",
        {"AIService.swift", "SlideOCRService.swift"},
        violations,
        checked,
    )
    check_swift_platform(
        "ios/",
        REPO_ROOT / "ios/Sources/Wipa",
        {"AIService.swift", "SlideOCRService.swift"},
        violations,
        checked,
    )
    check_android(violations, checked)
    check_web(violations, checked)
    check_windows(violations, checked)

    if violations:
        print("FAIL: Wipa architecture guardrail violations detected:\n", file=sys.stderr)
        for v in violations:
            print(f"  - {v}", file=sys.stderr)
        print("\nSee AGENTS.md and docs/ARCHITECTURE.md for allowed wrapper boundaries.", file=sys.stderr)
        return 1

    print(f"PASS: Wipa architecture guardrails clean (checked: {', '.join(checked)}).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
