import Foundation
import Security

/// 使用服务端 RSA 公钥进行 PKCS#1 v1.5 密码加密（对齐 Web / Mac 登录协议）
enum RSAHelper {
    /// 从 `/login` HTML 提取 `window.RSA_PUBLIC_KEY`
    static func extractPublicKey(from html: String) -> String? {
        let pattern = #"window\.RSA_PUBLIC_KEY\s*=\s*"([A-Za-z0-9+/=\r\n]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return String(html[range])
    }

    static func encrypt(plainText: String, publicKeyBase64: String) -> String? {
        let cleaned = publicKeyBase64
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()

        guard let derData = Data(base64Encoded: cleaned) else { return nil }
        let keyData = stripPKCS8Header(from: derData) ?? derData

        let attrs: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits: 2048
        ]
        var error: Unmanaged<CFError>?
        guard let secKey = SecKeyCreateWithData(keyData as CFData, attrs as CFDictionary, &error) else {
            return nil
        }
        guard let plainData = plainText.data(using: .utf8) else { return nil }
        var encError: Unmanaged<CFError>?
        guard let cipherData = SecKeyCreateEncryptedData(
            secKey,
            .rsaEncryptionPKCS1,
            plainData as CFData,
            &encError
        ) else {
            return nil
        }
        return (cipherData as Data).base64EncodedString()
    }

    private static func stripPKCS8Header(from data: Data) -> Data? {
        let bytes = [UInt8](data)
        var i = 0

        func readByte() -> UInt8? {
            guard i < bytes.count else { return nil }
            defer { i += 1 }
            return bytes[i]
        }

        func readLength() -> Int? {
            guard let first = readByte() else { return nil }
            if first & 0x80 == 0 { return Int(first) }
            let numBytes = Int(first & 0x7F)
            var len = 0
            for _ in 0..<numBytes {
                guard let b = readByte() else { return nil }
                len = (len << 8) | Int(b)
            }
            return len
        }

        guard readByte() == 0x30, readLength() != nil else { return nil }
        guard readByte() == 0x30, let algoLen = readLength() else { return nil }
        i += algoLen
        guard readByte() == 0x03, readLength() != nil else { return nil }
        guard readByte() != nil else { return nil }
        guard i < bytes.count else { return nil }
        return Data(bytes[i...])
    }
}
