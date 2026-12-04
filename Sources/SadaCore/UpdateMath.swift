import CryptoKit
import Foundation

/// The pure parts of self-update, kept here so they are unit tested.
public enum UpdateMath {
    /// "1.10" is newer than "1.9"; a leading "v" is ignored; missing parts count as 0.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                .split(separator: ".")
                .map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// True only if `signatureText` (base64 Ed25519) was made over `data` by the key whose
    /// public half is `publicKey` (base64, raw 32 bytes).
    public static func verify(_ data: Data, signatureText: String, publicKey: String) -> Bool {
        guard let keyData = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let sig = Data(base64Encoded: signatureText.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return false }
        return key.isValidSignature(sig, for: data)
    }
}
