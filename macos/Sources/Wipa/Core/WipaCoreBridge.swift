import Foundation
import CWipaCore

/// Safe Swift bridge over the Rust `wipa-core-ffi` static library (`shared/core`).
///
/// Centralizes C-string memory management (`wipa_free_string`) so macOS shares
/// identical pure domain logic with Windows, Android, iOS, and WebAssembly.
enum WipaCoreBridge {
    static var coreVersion: String {
        takeOwnedCString(wipa_core_version()) ?? "unknown"
    }

    static func computeDHash64(luma9x8: [UInt8]) -> UInt64 {
        guard luma9x8.count >= 72 else { return 0 }
        return luma9x8.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return 0 }
            return wipa_compute_dhash_64(base, buf.count)
        }
    }

    static func isLikelySilenceHallucination(_ text: String) -> Bool {
        text.withCString { cStr in
            wipa_is_likely_silence_hallucination(cStr)
        }
    }

    static func canFastLocalPolish(rawText: String, style: DictationStyle) -> Bool {
        rawText.withCString { textPtr in
            style.rawValue.withCString { stylePtr in
                wipa_can_fast_local_polish(textPtr, stylePtr)
            }
        }
    }

    static func cleanDictationLocally(rawText: String, style: DictationStyle) -> String {
        let cleaned = rawText.withCString { textPtr in
            style.rawValue.withCString { stylePtr in
                takeOwnedCString(wipa_clean_dictation_locally(textPtr, stylePtr))
            }
        }
        return cleaned ?? rawText
    }

    struct CostResult: Decodable, Equatable {
        let costUSD: Double
        let savingsUSD: Double

        private enum CodingKeys: String, CodingKey {
            case costUSD = "costUsd"
            case savingsUSD = "savingsUsd"
        }
    }

    static func calculateCost(
        provider: String,
        model: String,
        billingMode: String? = nil,
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cachedInputTokens: Int = 0,
        audioSeconds: Double = 0,
        imageCount: Int = 0
    ) -> CostResult? {
        var payload: [String: Any] = [
            "provider": provider,
            "model": model,
            "inputTokens": max(0, inputTokens),
            "outputTokens": max(0, outputTokens),
            "cachedInputTokens": max(0, cachedInputTokens),
            "audioSeconds": max(0, audioSeconds),
            "imageCount": max(0, imageCount)
        ]
        if let billingMode {
            payload["billingMode"] = billingMode
        }
        guard let reqData = try? JSONSerialization.data(withJSONObject: payload),
              let reqString = String(data: reqData, encoding: .utf8) else {
            return nil
        }
        guard let resString = reqString.withCString({ takeOwnedCString(wipa_calculate_cost_json($0)) }),
              let resData = resString.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(CostResult.self, from: resData)
    }

    private static func takeOwnedCString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr else { return nil }
        defer { wipa_free_string(ptr) }
        return String(cString: ptr)
    }
}
