import AppKit

/// 截图保存服务（M2-05，O-03/G-04）：把渲染好的合成图编码为 PNG 并写入用户在
/// `NSSavePanel` 中选定的位置（沙盒下由保存面板授予写入权限，符合 AGENTS.md §3）。
final class ImageSaveService {

    enum SaveError: LocalizedError {
        case encodeFailed
        case writeFailed(underlying: Error)

        var errorDescription: String? {
            switch self {
            case .encodeFailed: return "图片编码失败。"
            case .writeFailed(let e): return "写入文件失败：\(e.localizedDescription)"
            }
        }
    }

    /// 把 image 写为 PNG 到 url，并应用用户在保存面板选择的 Finder 标签。
    func write(_ image: NSImage, to url: URL, tags: [String]?) throws {
        guard let data = pngData(from: image) else { throw SaveError.encodeFailed }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw SaveError.writeFailed(underlying: error)
        }
        if let tags, !tags.isEmpty {
            try? (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
        }
    }

    /// 从 NSImage 取全分辨率 PNG 数据（tiffRepresentation 保留原始像素尺寸）。
    private func pngData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
