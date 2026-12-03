import Foundation
import SwiftUI

/// 流式 VT100 / ANSI / OSC 终端缓冲区（支持分包拼接、光标回退重绘、清行清屏、\r 覆盖与 16 色 SGR 彩色输出）
struct TerminalStreamBuffer: Sendable {
    struct StyledChar: Equatable, Sendable {
        var char: Character
        var fgCode: Int? // 30-37, 90-97
        var bold: Bool = false
    }

    struct TerminalLine: Identifiable, Equatable, Sendable {
        let id: Int
        var cells: [StyledChar] = []

        var plainText: String {
            String(cells.map(\.char))
        }
    }

    private enum ParseState: Sendable {
        case normal
        case escape
        case csi(String)
        case osc(String)
        case oscEscape(String)
        case charset
    }

    private(set) var lines: [TerminalLine] = [TerminalLine(id: 0)]
    private(set) var windowTitle: String = ""
    private var cursorRow: Int = 0
    private var cursorCol: Int = 0
    private var nextLineId: Int = 1
    private var state: ParseState = .normal
    private var currentFg: Int? = nil
    private var currentBold: Bool = false
    private let maxLines: Int

    init(maxLines: Int = 400) {
        self.maxLines = maxLines
    }

    mutating func clear() {
        lines = [TerminalLine(id: nextLineId)]
        nextLineId += 1
        cursorRow = 0
        cursorCol = 0
        state = .normal
    }

    /// 追加一行系统提示文本（如本地状态提示）
    mutating func appendSystemLine(_ text: String, fgCode: Int? = nil) {
        if !lines[cursorRow].cells.isEmpty {
            newLine()
        }
        let savedFg = currentFg
        let savedBold = currentBold
        currentFg = fgCode
        currentBold = false
        for ch in text {
            writeChar(ch)
        }
        currentFg = savedFg
        currentBold = savedBold
        newLine()
    }

    /// 流式喂入 PTY 原始字符串块（可跨分包处理未闭合的 ESC / CSI / OSC 序列）
    mutating func feed(_ chunk: String) {
        for scalar in chunk.unicodeScalars {
            processScalar(scalar)
        }
    }

    private mutating func processScalar(_ scalar: UnicodeScalar) {
        let v = scalar.value
        switch state {
        case .normal:
            switch v {
            case 0x1B: // ESC
                state = .escape
            case 0x07: // BEL
                break
            case 0x08: // BS
                if cursorCol > 0 { cursorCol -= 1 }
            case 0x09: // TAB
                let spaces = 4 - (cursorCol % 4)
                for _ in 0..<spaces { writeChar(" ") }
            case 0x0A: // LF
                newLine()
            case 0x0D: // CR
                cursorCol = 0
            case 0x00...0x1F, 0x7F:
                break
            default:
                writeChar(Character(scalar))
            }

        case .escape:
            switch v {
            case 0x5B: // '[' → CSI
                state = .csi("")
            case 0x5D: // ']' → OSC
                state = .osc("")
            case 0x28, 0x29, 0x2A, 0x2B: // '(', ')', '*', '+' → 字符集选择（多 1 字节）
                state = .charset
            default:
                // 单字节 ESC 指令（ESC =, ESC >, ESC 7, ESC 8, ESC M 等）
                state = .normal
            }

        case .charset:
            state = .normal

        case .csi(var params):
            // CSI 终止字节范围为 0x40 ('@') ... 0x7E ('~')
            if v >= 0x40 && v <= 0x7E {
                handleCSI(params: params, final: Character(scalar))
                state = .normal
            } else if params.count < 64 {
                params.unicodeScalars.append(scalar)
                state = .csi(params)
            } else {
                state = .normal
            }

        case .osc(var buf):
            if v == 0x07 { // BEL 终止 OSC
                handleOSC(buf)
                state = .normal
            } else if v == 0x1B {
                state = .oscEscape(buf)
            } else if buf.count < 256 {
                buf.unicodeScalars.append(scalar)
                state = .osc(buf)
            } else {
                state = .normal
            }

        case .oscEscape(let buf):
            if v == 0x5C { // '\' → ST (ESC \)
                handleOSC(buf)
                state = .normal
            } else {
                state = .normal
            }
        }
    }

    private mutating func handleOSC(_ content: String) {
        // 形如 "2;root@k3s-master:~" 或 "0;title"
        if let semi = content.firstIndex(of: ";") {
            let code = content[..<semi]
            if code == "0" || code == "2" {
                windowTitle = String(content[content.index(after: semi)...])
            }
        }
    }

    private mutating func handleCSI(params: String, final: Character) {
        // 私有模式（以 ? / > / = 开头，如 ?2004h, ?1h, ?25l）直接忽略
        if params.hasPrefix("?") || params.hasPrefix(">") || params.hasPrefix("=") {
            return
        }
        let nums = params.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
        let first = nums.first ?? 0

        switch final {
        case "m": // SGR 颜色与样式
            applySGR(params.isEmpty ? [0] : nums)

        case "K": // EL 擦除当前行
            var cells = lines[cursorRow].cells
            if first == 0 {
                if cursorCol < cells.count {
                    cells.removeSubrange(cursorCol..<cells.count)
                }
            } else if first == 1 {
                let end = min(cursorCol + 1, cells.count)
                for i in 0..<end { cells[i] = StyledChar(char: " ", fgCode: nil) }
            } else if first == 2 {
                cells.removeAll()
                cursorCol = 0
            }
            lines[cursorRow].cells = cells

        case "J": // ED 清屏
            if first == 2 || first == 3 {
                clear()
            } else if first == 0 {
                if cursorCol < lines[cursorRow].cells.count {
                    lines[cursorRow].cells.removeSubrange(cursorCol..<lines[cursorRow].cells.count)
                }
            }

        case "D": // CUB 光标左移
            let n = max(1, first)
            cursorCol = max(0, cursorCol - n)

        case "C": // CUF 光标右移
            let n = max(1, first)
            cursorCol += n

        case "G": // CHA 光标移至指定列（1-based）
            cursorCol = max(0, max(1, first) - 1)

        case "P": // DCH 删除光标处字符
            let n = max(1, first)
            if cursorCol < lines[cursorRow].cells.count {
                let end = min(cursorCol + n, lines[cursorRow].cells.count)
                lines[cursorRow].cells.removeSubrange(cursorCol..<end)
            }

        case "H", "f": // CUP 光标定位（如 clear 后的 ESC[H）
            if params.isEmpty || (first <= 1 && (nums.count < 2 || nums[1] <= 1)) {
                cursorCol = 0
            }

        default:
            break
        }
    }

    private mutating func applySGR(_ codes: [Int]) {
        var i = 0
        while i < codes.count {
            let code = codes[i]
            switch code {
            case 0:
                currentFg = nil
                currentBold = false
            case 1:
                currentBold = true
            case 22:
                currentBold = false
            case 30...37, 90...97:
                currentFg = code
            case 39:
                currentFg = nil
            case 38:
                // 256 色 (38;5;n) 或真彩色 (38;2;r;g;b) 跳过扩展参数
                if i + 1 < codes.count {
                    if codes[i + 1] == 5 { i += 2 }
                    else if codes[i + 1] == 2 { i += 4 }
                }
            case 48:
                if i + 1 < codes.count {
                    if codes[i + 1] == 5 { i += 2 }
                    else if codes[i + 1] == 2 { i += 4 }
                }
            default:
                break
            }
            i += 1
        }
    }

    private mutating func writeChar(_ ch: Character) {
        while lines[cursorRow].cells.count < cursorCol {
            lines[cursorRow].cells.append(StyledChar(char: " ", fgCode: nil))
        }
        let cell = StyledChar(char: ch, fgCode: currentFg, bold: currentBold)
        if cursorCol < lines[cursorRow].cells.count {
            lines[cursorRow].cells[cursorCol] = cell
        } else {
            lines[cursorRow].cells.append(cell)
        }
        cursorCol += 1
    }

    private mutating func newLine() {
        lines.append(TerminalLine(id: nextLineId))
        nextLineId += 1
        cursorRow = lines.count - 1
        cursorCol = 0
        if lines.count > maxLines {
            let drop = lines.count - maxLines
            lines.removeFirst(drop)
            cursorRow = max(0, cursorRow - drop)
        }
    }

    /// 将单行渲染为带 ANSI 真彩色的 SwiftUI `AttributedString`
    static func attributedString(for line: TerminalLine, defaultColor: Color) -> AttributedString {
        guard !line.cells.isEmpty else { return AttributedString(" ") }
        var result = AttributedString()
        var runText = ""
        var runFg = line.cells[0].fgCode
        var runBold = line.cells[0].bold

        func flush() {
            guard !runText.isEmpty else { return }
            var seg = AttributedString(runText)
            seg.foregroundColor = ansiColor(for: runFg) ?? defaultColor
            if runBold {
                seg.font = .system(size: 12, weight: .bold, design: .monospaced)
            }
            result.append(seg)
            runText = ""
        }

        for cell in line.cells {
            if cell.fgCode != runFg || cell.bold != runBold {
                flush()
                runFg = cell.fgCode
                runBold = cell.bold
            }
            runText.append(cell.char)
        }
        flush()
        return result
    }

    private static func ansiColor(for code: Int?) -> Color? {
        guard let code else { return nil }
        switch code {
        case 30: return Color(hex: "6b7280")
        case 31, 91: return Color(hex: "f26d6d") // 红
        case 32, 92: return Color(hex: "4ae390") // 绿
        case 33, 93: return Color(hex: "f5c15d") // 黄
        case 34, 94: return Color(hex: "60a5fa") // 蓝
        case 35, 95: return Color(hex: "c084fc") // 紫（zsh root 用户名）
        case 36, 96: return Color(hex: "2dd4bf") // 青（@ / ~ / ⇒）
        case 37, 97: return Color(hex: "e5e7eb")
        case 90: return Color(hex: "9ca3af")
        default: return nil
        }
    }
}
