import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// OCI Config 文本自动解析器（对齐 Mac 端 `TenantsViewModel.parseAddConfig`：自动提取 user/fingerprint/tenancy/region/PEM 块并生成别名）
struct OciConfigParseResult: Equatable, Sendable {
    var userOCID: String = ""
    var fingerprint: String = ""
    var tenancyOCID: String = ""
    var region: String = ""
    var privateKeyPEM: String = ""
    var suggestedName: String = ""
    var parsedFieldCount: Int = 0
}

enum OciConfigParser {
    private static let regions: [(code: String, name: String, flag: String)] = [
        // Asia Pacific
        ("ap-tokyo-1", "日本东京", "🇯🇵"),
        ("ap-osaka-1", "日本大阪", "🇯🇵"),
        ("ap-chuncheon-1", "韩国春川", "🇰🇷"),
        ("ap-seoul-1", "韩国首尔", "🇰🇷"),
        ("ap-singapore-1", "新加坡", "🇸🇬"),
        ("ap-singapore-2", "新加坡西", "🇸🇬"),
        ("ap-kulai-2", "古来", "🇲🇾"),
        ("ap-batam-1", "巴淡", "🇮🇩"),
        ("ap-mumbai-1", "孟买", "🇮🇳"),
        ("ap-hyderabad-1", "海得拉巴", "🇮🇳"),
        ("ap-melbourne-1", "墨尔本", "🇦🇺"),
        ("ap-sydney-1", "澳大利亚悉尼", "🇦🇺"),

        // Europe
        ("eu-frankfurt-1", "德国法兰克福", "🇩🇪"),
        ("uk-london-1", "英国伦敦", "🇬🇧"),
        ("uk-cardiff-1", "纽波特", "🇬🇧"),
        ("eu-amsterdam-1", "荷兰阿姆斯特丹", "🇳🇱"),
        ("eu-paris-1", "法国巴黎", "🇫🇷"),
        ("eu-marseille-1", "马赛", "🇫🇷"),
        ("eu-milan-1", "米兰", "🇮🇹"),
        ("eu-turin-1", "都灵", "🇮🇹"),
        ("eu-madrid-1", "马德里", "🇪🇸"),
        ("eu-madrid-3", "马德里 3", "🇪🇸"),
        ("eu-zurich-1", "苏黎世", "🇨🇭"),
        ("eu-stockholm-1", "斯德哥尔摩", "🇸🇪"),
        ("eu-jovanovac-1", "约万诺瓦茨", "🇷🇸"),
        ("il-jerusalem-1", "耶路撒冷", "🇮🇱"),

        // Middle East / Africa
        ("me-jeddah-1", "吉达", "🇸🇦"),
        ("me-riyadh-1", "利雅得", "🇸🇦"),
        ("me-dubai-1", "迪拜", "🇦🇪"),
        ("me-abudhabi-1", "阿布扎比", "🇦🇪"),
        ("af-casablanca-1", "卡萨布兰卡", "🇲🇦"),
        ("af-johannesburg-1", "约翰内斯堡", "🇿🇦"),

        // Americas
        ("us-ashburn-1", "美国阿什本", "🇺🇸"),
        ("us-phoenix-1", "美国凤凰城", "🇺🇸"),
        ("us-sanjose-1", "美国圣何塞", "🇺🇸"),
        ("us-chicago-1", "芝加哥", "🇺🇸"),
        ("ca-toronto-1", "加拿大多伦多", "🇨🇦"),
        ("ca-montreal-1", "蒙特利尔", "🇨🇦"),
        ("mx-queretaro-1", "克雷塔罗", "🇲🇽"),
        ("mx-monterrey-1", "蒙特雷", "🇲🇽"),
        ("sa-saopaulo-1", "巴西圣保罗", "🇧🇷"),
        ("sa-vinhedo-1", "维尼耶多", "🇧🇷"),
        ("sa-santiago-1", "圣地亚哥", "🇨🇱"),
        ("sa-valparaiso-1", "瓦尔帕莱索", "🇨🇱"),
        ("sa-bogota-1", "波哥大", "🇨🇴")
    ]

    static var regionSelectOptions: [OciSelectOption] {
        regions.map {
            OciSelectOption(id: $0.code, title: $0.name, subtitle: $0.code, emoji: $0.flag)
        }
    }

    static func parse(_ rawText: String) -> OciConfigParseResult {
        var result = OciConfigParseResult()
        let text = rawText.replacingOccurrences(of: "\r\n", with: "\n")

        // 1. 提取 PEM 私钥块（如果用户一并粘贴）
        if let begin = text.range(of: "-----BEGIN "),
           let endMarker = text.range(of: "-----END ", range: begin.upperBound..<text.endIndex),
           let endLine = text.range(of: "-----", range: endMarker.upperBound..<text.endIndex) {
            result.privateKeyPEM = String(text[begin.lowerBound..<endLine.upperBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            result.parsedFieldCount += 1
        }

        // 2. 逐行解析 key=value
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("[") else { continue }
            guard let eqIdx = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eqIdx]).trimmingCharacters(in: .whitespaces).lowercased()
            let val = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
            guard !val.isEmpty else { continue }

            switch key {
            case "user":
                result.userOCID = val
                result.parsedFieldCount += 1
            case "fingerprint":
                result.fingerprint = val
                result.parsedFieldCount += 1
            case "tenancy":
                result.tenancyOCID = val
                result.parsedFieldCount += 1
            case "region":
                result.region = val
                result.parsedFieldCount += 1
            default:
                break
            }
        }

        if !result.region.isEmpty {
            let suffix = result.tenancyOCID.suffix(4)
            result.suggestedName = suffix.isEmpty ? result.region : "\(result.region)-\(suffix)"
        }
        return result
    }
}

/// 复刻 Mac 端「API 导入租户」弹窗（剪贴板配置解析、`.pem` 文件导入和 OCI 区域选择）。
struct TenantApiImportSheet: View {
    let session: AppSession
    let palette: AppPalette
    var prefillTenantName: String = ""
    var prefillRegion: String = ""

    @Environment(\.dismiss) private var dismiss
    @State private var rawConfigText = ""
    @State private var parsedCount = 0
    @State private var customName = ""
    @State private var userOCID = ""
    @State private var fingerprint = ""
    @State private var tenancyOCID = ""
    @State private var region = "ap-tokyo-1"
    @State private var privateKeyPEM = ""
    @State private var importedFileName = ""
    @State private var showPemFilePicker = false
    @State private var isSubmitting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // 1. Mac 同款「API 配置快速导入」高亮卡片
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(palette.onAccent)
                                .frame(width: 24, height: 24)
                                .background(palette.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            Text(L("API 配置快速导入"))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            if parsedCount > 0 {
                                StatusPill(text: "已识别 \(parsedCount) 项", tone: .success, palette: palette)
                            }
                            Spacer()
                            Button {
                                if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                                    rawConfigText = pasted
                                    applyParse(pasted, showToast: true)
                                } else {
                                    session.toast.show("剪贴板暂无文本内容", isError: true)
                                }
                            } label: {
                                Label(L("粘贴读取"), systemImage: "doc.on.clipboard")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5.5)
                                    .background(palette.card)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(palette.accentBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }

                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $rawConfigText)
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(minHeight: 92)
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .background(palette.card)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                                .onChange(of: rawConfigText) { _, newValue in
                                    applyParse(newValue, showToast: false)
                                }

                            if rawConfigText.isEmpty {
                                Text("[DEFAULT]\nuser=ocid1.user.oc1..\nfingerprint=xx:xx:...\ntenancy=ocid1.tenancy.oc1..\nregion=ap-tokyo-1")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.textTertiary)
                                    .padding(14)
                                    .allowsHitTesting(false)
                            }
                        }

                        Text(L("粘贴 Oracle Cloud Console 配置文件（可同时包含 PEM 私钥块），系统将自动解析并填充下方全部字段。"))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(13)
                    .background(palette.accentSoft.opacity(palette.isDark ? 0.55 : 0.75))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.accentBorder, lineWidth: 1))

                    // 2. 自动填充的表单字段
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 11) {
                            fieldRow(title: "自定义名称", placeholder: "如 sg-singapore-main", text: $customName)

                            VStack(alignment: .leading, spacing: 5) {
                                Text(L("主区域 (Region)"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                OciSelectField(
                                    title: "选择主区域 (Region)",
                                    selectedValue: region,
                                    options: OciConfigParser.regionSelectOptions,
                                    palette: palette,
                                    placeholder: "请选择或输入区域代码",
                                    allowCustomInput: true,
                                    customPlaceholder: "自定义区域代码，如 ap-mumbai-1",
                                    onSelect: { region = $0 }
                                )
                            }

                            fieldRow(title: "Tenancy OCID", placeholder: "ocid1.tenancy.oc1..aaaa...", text: $tenancyOCID, mono: true)
                            fieldRow(title: "User OCID", placeholder: "ocid1.user.oc1..aaaa...", text: $userOCID, mono: true)
                            fieldRow(title: "Fingerprint", placeholder: "aa:bb:cc:dd:...", text: $fingerprint, mono: true)

                            // Private Key PEM（支持文件导入 + 剪贴板粘贴）
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Private Key (.pem)")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                    if !importedFileName.isEmpty {
                                        StatusPill(text: importedFileName, tone: .teal, palette: palette, mono: true)
                                    }
                                    Spacer()
                                    Button {
                                        showPemFilePicker = true
                                    } label: {
                                        Label(L("选 .pem 文件"), systemImage: "folder")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(palette.teal)
                                    }
                                    .buttonStyle(.plain)
                                }

                                TextEditor(text: $privateKeyPEM)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(minHeight: 88)
                                    .scrollContentBackground(.hidden)
                                    .padding(8)
                                    .background(palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(palette.border, lineWidth: 1))
                            }
                        }
                    }

                    OciPrimaryButton(
                        title: "校验并导入租户",
                        systemImage: "checkmark.shield",
                        isLoading: isSubmitting,
                        palette: palette
                    ) {
                        guard !tenancyOCID.isEmpty, !userOCID.isEmpty, !fingerprint.isEmpty, !privateKeyPEM.isEmpty else {
                            session.toast.show("请完整填写 Tenancy、User、Fingerprint 与 PEM 私钥", isError: true)
                            return
                        }
                        Task {
                            isSubmitting = true
                            let ok = await session.importTenantAPI(
                                customName: customName.trimmingCharacters(in: .whitespacesAndNewlines),
                                userOCID: userOCID.trimmingCharacters(in: .whitespacesAndNewlines),
                                fingerprint: fingerprint.trimmingCharacters(in: .whitespacesAndNewlines),
                                tenancyOCID: tenancyOCID.trimmingCharacters(in: .whitespacesAndNewlines),
                                region: region.trimmingCharacters(in: .whitespacesAndNewlines),
                                privateKeyPEM: privateKeyPEM.trimmingCharacters(in: .whitespacesAndNewlines)
                            )
                            isSubmitting = false
                            if ok { dismiss() }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L(prefillTenantName.isEmpty ? "API 导入租户" : "重新授权 · \(prefillTenantName)"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if !prefillTenantName.isEmpty && customName.isEmpty {
                    customName = prefillTenantName
                }
                if !prefillRegion.isEmpty {
                    region = prefillRegion
                }
            }
            .fileImporter(
                isPresented: $showPemFilePicker,
                allowedContentTypes: [.data, .plainText],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    if let content = try? String(contentsOf: url, encoding: .utf8) {
                        privateKeyPEM = content.trimmingCharacters(in: .whitespacesAndNewlines)
                        importedFileName = url.lastPathComponent
                        session.toast.show("已读取私钥文件：\(url.lastPathComponent)")
                    } else {
                        session.toast.show("读取私钥文件失败", isError: true)
                    }
                case .failure(let err):
                    session.toast.show(err.localizedDescription, isError: true)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }

    private func applyParse(_ text: String, showToast: Bool) {
        let parsed = OciConfigParser.parse(text)
        parsedCount = parsed.parsedFieldCount
        if !parsed.userOCID.isEmpty { userOCID = parsed.userOCID }
        if !parsed.fingerprint.isEmpty { fingerprint = parsed.fingerprint }
        if !parsed.tenancyOCID.isEmpty { tenancyOCID = parsed.tenancyOCID }
        if !parsed.region.isEmpty { region = parsed.region }
        if !parsed.privateKeyPEM.isEmpty { privateKeyPEM = parsed.privateKeyPEM }
        if customName.isEmpty && !parsed.suggestedName.isEmpty {
            customName = parsed.suggestedName
        }
        if showToast {
            if parsed.parsedFieldCount > 0 {
                session.toast.show("已自动识别并填充 \(parsed.parsedFieldCount) 个配置字段")
            } else {
                session.toast.show("未检测到标准 OCI Config 字段，请检查格式", isError: true)
            }
        }
    }

    private func fieldRow(title: String, placeholder: String, text: Binding<String>, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L(title))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
            TextField(L(placeholder), text: text)
                .font(mono ? .system(size: 12.5, design: .monospaced) : .system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(9)
                .background(palette.recessed)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(palette.border, lineWidth: 1))
        }
    }
}
