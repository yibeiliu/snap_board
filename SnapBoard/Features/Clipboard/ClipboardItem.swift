import AppKit

/// 剪贴板记录类型（文字 / 图片 / 文件，C-02）。
enum ClipboardItemType: String {
    case text
    case image
    case file
}

/// 一条剪贴板历史记录。
struct ClipboardItem: Identifiable, Equatable {
    let id: String
    let type: ClipboardItemType
    /// 文字内容（type == .text 时有效）；type == .file 时复用此字段存放文件路径（多文件以换行分隔）。
    let text: String?
    /// 图片文件在沙盒容器内的绝对路径（type == .image 时有效）。
    let imagePath: String?
    let createdAt: Date

    static func == (lhs: ClipboardItem, rhs: ClipboardItem) -> Bool {
        lhs.id == rhs.id
    }

    /// 文件路径列表（仅 type == .file 有效）。
    var filePaths: [String] {
        guard type == .file, let text else { return [] }
        return text.components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    /// 内容签名：用于去重与「取用回写」时避免重复记录。
    var signature: String {
        switch type {
        case .text: return "T:" + (text ?? "")
        case .image: return "I:" + (imagePath ?? "")
        case .file: return "F:" + (text ?? "")
        }
    }

    /// 列表中显示的文字摘要（首行、去多余空白、截断）。
    var summary: String {
        guard let text else { return "" }
        let firstLine = text
            .components(separatedBy: .newlines)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? text
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(120))
    }

    /// 文件列表的展示文案：单个显示文件名，多个显示「首个 等 N 项」。
    var fileSummary: String {
        let paths = filePaths
        guard let first = paths.first else { return "文件" }
        let name = (first as NSString).lastPathComponent
        return paths.count > 1 ? "\(name) 等 \(paths.count) 项" : name
    }

    /// 文字是否在列表行内展示不全（多行，或单行超过摘要截断长度）。
    /// 仅此情况下列表行才提示「→ 预览」。
    var isTextTruncated: Bool {
        guard type == .text, let text else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let nonEmptyLines = trimmed.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if nonEmptyLines.count > 1 { return true }
        return trimmed.count > 120
    }
}
