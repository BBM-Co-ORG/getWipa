use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AutoSlideSensitivity {
    Low,
    Balanced,
    High,
}

impl AutoSlideSensitivity {
    /// Maximum Hamming distance (out of 64 bits) still considered a duplicate slide.
    pub fn duplicate_threshold(self) -> u32 {
        match self {
            Self::Low => 12,
            Self::Balanced => 8,
            Self::High => 4,
        }
    }
}

/// Computes a 64-bit difference hash (`dHash`) from a 9x8 grayscale luma grid (72 bytes, row-major).
/// Identical across macOS, Windows, Android, iOS, and WebAssembly.
pub fn compute_dhash_64(luma_9x8: &[u8]) -> Option<u64> {
    if luma_9x8.len() < 72 {
        return None;
    }
    let mut hash: u64 = 0;
    let mut bit: u32 = 0;
    for row in 0..8 {
        let base = row * 9;
        for col in 0..8 {
            if luma_9x8[base + col] < luma_9x8[base + col + 1] {
                hash |= 1u64 << bit;
            }
            bit += 1;
        }
    }
    Some(hash)
}

pub fn hamming_distance(a: u64, b: u64) -> u32 {
    (a ^ b).count_ones()
}

pub fn is_duplicate_slide(a: u64, b: u64, sensitivity: AutoSlideSensitivity) -> bool {
    hamming_distance(a, b) <= sensitivity.duplicate_threshold()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dhash_and_deduplication_thresholds() {
        let mut grad = [0u8; 72];
        for row in 0..8 {
            for col in 0..9 {
                grad[row * 9 + col] = (col * 25) as u8;
            }
        }
        let h1 = compute_dhash_64(&grad).unwrap();
        assert_eq!(h1, u64::MAX);

        let h2 = h1 ^ 0b1111; // 4 bits differ
        assert_eq!(hamming_distance(h1, h2), 4);
        assert!(is_duplicate_slide(h1, h2, AutoSlideSensitivity::Balanced));
        assert!(is_duplicate_slide(h1, h2, AutoSlideSensitivity::High));

        let h3 = h1 ^ 0xFFF; // 12 bits differ
        assert!(!is_duplicate_slide(h1, h3, AutoSlideSensitivity::Balanced));
        assert!(is_duplicate_slide(h1, h3, AutoSlideSensitivity::Low));
    }
}
