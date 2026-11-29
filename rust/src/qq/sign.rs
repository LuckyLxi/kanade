//! musics.fcg 请求签名。
//! 协议来源：jixunmoe/qmweb-sign（MIT），参见 rust/THIRD_PARTY_NOTICES.md。

use base64::Engine;
use sha1::{Digest, Sha1};

const PART_1_INDEXES: [usize; 8] = [23, 14, 6, 36, 16, 40, 7, 19];
const PART_2_INDEXES: [usize; 8] = [16, 1, 32, 12, 19, 27, 8, 5];
const SCRAMBLE_VALUES: [u8; 20] = [
    89, 39, 179, 150, 218, 82, 58, 252, 177, 52, 186, 123, 120, 64, 242, 133, 143, 161, 121, 179,
];

pub fn sign(body: &str) -> String {
    let hash: Vec<u8> = Sha1::digest(body.as_bytes())
        .iter()
        .flat_map(|b| format!("{b:02X}").into_bytes())
        .collect();

    // 下标 40 越界，网页端的实现会跳过它
    let part1: String = PART_1_INDEXES
        .iter()
        .filter(|&&i| i < hash.len())
        .map(|&i| hash[i] as char)
        .collect();
    let part2: String = PART_2_INDEXES.iter().map(|&i| hash[i] as char).collect();

    let part3: Vec<u8> = SCRAMBLE_VALUES
        .iter()
        .enumerate()
        .map(|(i, v)| {
            let hex = std::str::from_utf8(&hash[i * 2..i * 2 + 2]).unwrap();
            v ^ u8::from_str_radix(hex, 16).unwrap()
        })
        .collect();
    let b64: String = base64::engine::general_purpose::STANDARD
        .encode(part3)
        .chars()
        .filter(|c| !matches!(c, '/' | '\\' | '+' | '='))
        .collect();

    format!("zzc{part1}{b64}{part2}").to_lowercase()
}

/// ptlogin 的 hash33，用于 ptqrtoken（init = 0）和 g_tk（init = 5381）。
pub fn hash33(s: &str, init: i64) -> i64 {
    let mut h = init;
    for c in s.chars() {
        h = h.wrapping_add((h << 5).wrapping_add(c as i64));
    }
    h & 0x7fff_ffff
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sign_shape() {
        let s = sign(r#"{"comm":{"ct":11}}"#);
        assert!(s.starts_with("zzc"));
        assert!(s.len() > 30);
    }
}
