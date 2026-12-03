import Foundation

/// 高级工作台与极速开机共用相同强度，至少包含大小写、数字和符号。
enum RootPasswordGenerator {
    static func generate() -> String {
        let upper = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
        let lower = Array("abcdefghijkmnopqrstuvwxyz")
        let digits = Array("23456789")
        let symbols = Array("!@#$%^&*-_+")
        let all = upper + lower + digits + symbols
        var chars: [Character] = [upper.randomElement()!, lower.randomElement()!, digits.randomElement()!, symbols.randomElement()!]
        while chars.count < 16 { chars.append(all.randomElement()!) }
        return String(chars.shuffled())
    }
}
