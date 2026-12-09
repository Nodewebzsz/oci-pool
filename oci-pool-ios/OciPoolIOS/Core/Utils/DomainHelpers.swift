import Foundation
import CryptoKit

/// 客户端版本始终读取安装包；服务端版本由接口单独提供。
enum AppVersion {
    static var current: String {
        display(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }

    static func display(_ raw: String?) -> String {
        var version = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if version.lowercased().hasPrefix("v-") { version = String(version.dropFirst(2)) }
        else if version.lowercased().hasPrefix("v") { version = String(version.dropFirst()) }
        return version.isEmpty ? "未知版本" : "v" + version
    }
}

// MARK: - 开机规格校验、Always Free 免费守护与美元月费估算（对齐 page-tenant-boot-create.jsx）

enum ComputeShape: String, CaseIterable, Identifiable, Sendable {
    case a1Flex = "VM.Standard.A1.Flex"
    case e2Micro = "VM.Standard.E2.1.Micro"
    case e4Flex = "VM.Standard.E4.Flex"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .a1Flex: return "A1.Flex"
        case .e2Micro: return "E2.1.Micro"
        case .e4Flex: return "E4.Flex"
        }
    }

    var subtitle: String {
        switch self {
        case .a1Flex: return "Ampere ARM"
        case .e2Micro: return "AMD · 微型保活"
        case .e4Flex: return "AMD · 弹性通用"
        }
    }

    var isARM: Bool { self == .a1Flex }
}

/// 每日抢机时段解析结果（对齐 Web `TIME_PRESETS` 与 `dayGap` 规则）
struct DayGapRange: Equatable, Sendable {
    let allDay: Bool
    let valid: Bool
    let startHour: Int
    let endHour: Int
    let description: String

    static func parse(_ raw: String) -> DayGapRange {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return DayGapRange(allDay: true, valid: true, startHour: 0, endHour: 24, description: "全天 24 小时持续轮询抢机")
        }
        let parts = trimmed.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2,
              let s = Int(parts[0]),
              let e = Int(parts[1]),
              s >= 0, e <= 24, s < e else {
            return DayGapRange(allDay: false, valid: false, startHour: 0, endHour: 0, description: "时段格式有误（需为 起始小时-结束小时，如 1-8，且不支持跨天）")
        }
        let sStr = String(format: "%02d:00", s)
        let eStr = String(format: "%02d:00", e)
        return DayGapRange(
            allDay: false,
            valid: true,
            startHour: s,
            endHour: e,
            description: "仅在每日 \(sStr) ~ \(eStr) 期间尝试抢机，其余时间静默挂起"
        )
    }
}

/// Always Free 守护与月度费用估算结果
struct BootCostEstimate: Equatable, Sendable {
    let isAlwaysFree: Bool
    let monthlyUSD: Double
    let isGoldenRatioAligned: Bool
    let warningMessage: String?

    var formattedMonthlyUSD: String {
        String(format: "$%.2f", monthlyUSD)
    }
}

enum BootCreateValidator {
    /// ARM Always Free 单租户上限：4 OCPU / 24 GB RAM / 200 GB 总引导卷
    static let maxFreeArmOcpu = 4
    static let maxFreeArmMemoryGB = 24
    static let maxFreeBootVolumeGB = 200

    static func evaluate(
        shape: ComputeShape,
        ocpu: Int,
        memoryGB: Int,
        bootVolumeGB: Int
    ) -> BootCostEstimate {
        let golden = shape == .a1Flex ? (memoryGB == ocpu * 6) : true

        switch shape {
        case .a1Flex:
            let freeOcpu = max(0, ocpu - maxFreeArmOcpu)
            let freeMem = max(0, memoryGB - maxFreeArmMemoryGB)
            let extraVol = max(0, bootVolumeGB - maxFreeBootVolumeGB)
            // OCI 官方按量费率：A1 OCPU $0.01/h, RAM $0.0015/GB/h, BootVolume $0.0255/GB/月
            let monthly = Double(freeOcpu) * 0.01 * 730.0
                + Double(freeMem) * 0.0015 * 730.0
                + Double(extraVol) * 0.0255
            let isFree = (freeOcpu == 0 && freeMem == 0 && extraVol == 0)
            let warning: String? = isFree ? nil : "当前配置超出 Always Free 免费额度，可能产生按量计费"
            return BootCostEstimate(
                isAlwaysFree: isFree,
                monthlyUSD: (monthly * 100).rounded() / 100,
                isGoldenRatioAligned: golden,
                warningMessage: warning
            )
        case .e2Micro:
            let extraVol = max(0, bootVolumeGB - maxFreeBootVolumeGB)
            let monthly = Double(extraVol) * 0.0255
            let isFree = extraVol == 0
            return BootCostEstimate(
                isAlwaysFree: isFree,
                monthlyUSD: (monthly * 100).rounded() / 100,
                isGoldenRatioAligned: true,
                warningMessage: isFree ? nil : "引导卷超出 200 GB 免费总上限"
            )
        case .e4Flex:
            let monthly = Double(ocpu) * 0.025 * 730.0
                + Double(memoryGB) * 0.0015 * 730.0
                + Double(max(0, bootVolumeGB - maxFreeBootVolumeGB)) * 0.0255
            return BootCostEstimate(
                isAlwaysFree: false,
                monthlyUSD: (monthly * 100).rounded() / 100,
                isGoldenRatioAligned: true,
                warningMessage: "E4.Flex 为付费通用型规格，请确认租户已升级"
            )
        }
    }
}

// MARK: - 真实 RFC 6238 TOTP 生成器（用于离线 MFA 令牌库）

enum TotpGenerator {
    /// 根据 Base32 密钥与当前时间生成 6 位动态口令（HMAC-SHA1，步长 30s）
    static func code(secretBase32: String, date: Date = Date(), period: TimeInterval = 30, digits: Int = 6) -> String {
        guard let keyData = base32Decode(secretBase32), !keyData.isEmpty else {
            return "000000"
        }
        let counter = UInt64(floor(date.timeIntervalSince1970 / period))
        var bigEndianCounter = counter.bigEndian
        let counterData = Data(bytes: &bigEndianCounter, count: MemoryLayout<UInt64>.size)

        let key = SymmetricKey(data: keyData)
        let mac = Data(HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key))
        guard let lastByte = mac.last else { return "000000" }
        let offset = Int(lastByte & 0x0f)
        guard offset + 4 <= mac.count else { return "000000" }

        let truncated =
            (UInt32(mac[offset] & 0x7f) << 24) |
            (UInt32(mac[offset + 1]) << 16) |
            (UInt32(mac[offset + 2]) << 8) |
            UInt32(mac[offset + 3])

        let modulo = UInt32(pow(10.0, Double(digits)))
        let otp = truncated % modulo
        return String(format: "%0\(digits)u", otp)
    }

    static func remainingSeconds(date: Date = Date(), period: Int = 30) -> Int {
        let elapsed = Int(floor(date.timeIntervalSince1970)) % period
        return period - elapsed
    }

    static func formattedSixDigits(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return "\(code.prefix(3)) \(code.suffix(3))"
    }

    static func base32Decode(_ input: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var lookup: [Character: UInt8] = [:]
        for (i, ch) in alphabet.enumerated() { lookup[ch] = UInt8(i) }

        let cleaned = input.uppercased().filter { $0 != "=" && !$0.isWhitespace && $0 != "-" }
        var buffer: UInt32 = 0
        var bitsLeft = 0
        var out = Data()

        for ch in cleaned {
            guard let val = lookup[ch] else { return nil }
            buffer = (buffer << 5) | UInt32(val)
            bitsLeft += 5
            if bitsLeft >= 8 {
                bitsLeft -= 8
                out.append(UInt8((buffer >> bitsLeft) & 0xFF))
            }
        }
        return out
    }
}

// MARK: - 隐私脱敏工具（对齐列表脱敏开关）

enum PrivacyMasker {
    static func maskIP(_ ip: String) -> String {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else {
            return ip.count > 8 ? "\(ip.prefix(4))***\(ip.suffix(4))" : "***"
        }
        return "\(parts[0]).\(parts[1]).***.***"
    }

    static func maskEmail(_ email: String) -> String {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "—" else { return "—" }
        let parts = trimmed.split(separator: "@", maxSplits: 1)
        // NOTE: 非邮箱格式字符串回退至通用名称脱敏，避免退化为无辨识度的纯 "***"
        guard parts.count == 2 else { return maskName(trimmed) }
        let user = String(parts[0])
        let domain = String(parts[1])
        let visible = user.prefix(min(4, max(1, user.count / 2)))
        return "\(visible)***@\(domain)"
    }

    static func maskName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "—" else { return "—" }
        if trimmed.count == 1 { return "\(trimmed)***" }
        if trimmed.count == 2 { return "\(trimmed.prefix(1))***" }
        return "\(trimmed.prefix(1))***\(trimmed.suffix(1))"
    }
}
