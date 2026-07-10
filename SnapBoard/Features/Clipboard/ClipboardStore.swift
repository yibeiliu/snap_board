import AppKit
import SQLite3

/// 剪贴板历史持久化（ADR-001：SQLite）。
/// 线程安全：所有数据库访问都串行化在内部私有队列上，可从任意线程调用。
/// 文字与元数据存 SQLite；图片存沙盒容器内的 PNG 文件，库里仅存路径。
final class ClipboardStore {

    private let queue = DispatchQueue(label: "com.snapboard.clipboardstore")
    private var db: OpaquePointer?
    private let baseDir: URL
    private let imagesDir: URL

    // SQLITE_TRANSIENT 让 SQLite 复制传入的字符串，避免悬垂指针。
    private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                               in: .userDomainMask).first!
        baseDir = support.appendingPathComponent("SnapBoard", isDirectory: true)
        imagesDir = baseDir.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: imagesDir,
                                                 withIntermediateDirectories: true)
        queue.sync { openAndMigrate() }
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    private func openAndMigrate() {
        let dbURL = baseDir.appendingPathComponent("clipboard.sqlite")
        guard sqlite3_open(dbURL.path, &db) == SQLITE_OK else {
            NSLog("[SnapBoard] 打开剪贴板数据库失败")
            return
        }
        let sql = """
        CREATE TABLE IF NOT EXISTS items (
            id TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            text TEXT,
            image_path TEXT,
            created_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_items_created ON items(created_at DESC);
        """
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK {
            NSLog("[SnapBoard] 建表失败: \(lastError())")
        }
    }

    private func lastError() -> String {
        String(cString: sqlite3_errmsg(db))
    }

    // MARK: 写入图片文件
    /// 把图片写为 PNG 到容器内，返回绝对路径；失败返回 nil。
    func saveImageFile(_ image: NSImage) -> String? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(using: .png, properties: [:]) else { return nil }
        let url = imagesDir.appendingPathComponent(UUID().uuidString + ".png")
        do {
            try data.write(to: url)
            return url.path
        } catch {
            NSLog("[SnapBoard] 写入剪贴板图片失败: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: 插入
    func insert(_ item: ClipboardItem) {
        queue.sync {
            let sql = "INSERT OR REPLACE INTO items (id, type, text, image_path, created_at) VALUES (?, ?, ?, ?, ?);"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                NSLog("[SnapBoard] 插入准备失败: \(lastError())"); return
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, item.id, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, item.type.rawValue, -1, SQLITE_TRANSIENT)
            if let text = item.text {
                sqlite3_bind_text(stmt, 3, text, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(stmt, 3)
            }
            if let path = item.imagePath {
                sqlite3_bind_text(stmt, 4, path, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(stmt, 4)
            }
            sqlite3_bind_double(stmt, 5, item.createdAt.timeIntervalSince1970)
            if sqlite3_step(stmt) != SQLITE_DONE {
                NSLog("[SnapBoard] 插入失败: \(lastError())")
            }
        }
    }

    // MARK: 查询最近 N 条（按时间倒序）
    func fetchRecent(limit: Int) -> [ClipboardItem] {
        queue.sync {
            var result: [ClipboardItem] = []
            let sql = "SELECT id, type, text, image_path, created_at FROM items ORDER BY created_at DESC LIMIT ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(limit))
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = String(cString: sqlite3_column_text(stmt, 0))
                let typeRaw = String(cString: sqlite3_column_text(stmt, 1))
                let text = sqlite3_column_text(stmt, 2).map { String(cString: $0) }
                let imagePath = sqlite3_column_text(stmt, 3).map { String(cString: $0) }
                let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4))
                guard let type = ClipboardItemType(rawValue: typeRaw) else { continue }
                result.append(ClipboardItem(id: id, type: type, text: text,
                                            imagePath: imagePath, createdAt: createdAt))
            }
            return result
        }
    }

    /// 最近一条的内容签名，用于启动时初始化去重基线。
    func latestSignature() -> String? {
        fetchRecent(limit: 1).first?.signature
    }

    /// 删除单条历史（C-07）：若为图片则一并删除其文件。
    func delete(id: String) {
        queue.sync {
            // 先取该行图片路径删文件。
            var sel: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT image_path FROM items WHERE id = ?;", -1, &sel, nil) == SQLITE_OK {
                sqlite3_bind_text(sel, 1, id, -1, SQLITE_TRANSIENT)
                if sqlite3_step(sel) == SQLITE_ROW, let c = sqlite3_column_text(sel, 0) {
                    try? FileManager.default.removeItem(atPath: String(cString: c))
                }
            }
            sqlite3_finalize(sel)

            var del: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM items WHERE id = ?;", -1, &del, nil) == SQLITE_OK {
                sqlite3_bind_text(del, 1, id, -1, SQLITE_TRANSIENT)
                if sqlite3_step(del) != SQLITE_DONE {
                    NSLog("[SnapBoard] 删除单条失败: \(lastError())")
                }
            }
            sqlite3_finalize(del)
        }
    }

    /// 清空全部历史（删除所有行 + 图片文件）。
    func clearAll() {
        queue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT image_path FROM items WHERE type = 'image';", -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let c = sqlite3_column_text(stmt, 0) {
                        try? FileManager.default.removeItem(atPath: String(cString: c))
                    }
                }
            }
            sqlite3_finalize(stmt)
            if sqlite3_exec(db, "DELETE FROM items;", nil, nil, nil) != SQLITE_OK {
                NSLog("[SnapBoard] 清空历史失败: \(lastError())")
            }
        }
    }

    // MARK: 滚动淘汰，仅保留最近 limit 条，并删除被淘汰图片文件（C-03）
    func trim(to limit: Int) {
        queue.sync {
            // 先取出将被删除的图片路径，删文件。
            let selectSQL = "SELECT image_path FROM items WHERE type = 'image' AND id NOT IN (SELECT id FROM items ORDER BY created_at DESC LIMIT ?);"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, selectSQL, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, Int32(limit))
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let c = sqlite3_column_text(stmt, 0) {
                        try? FileManager.default.removeItem(atPath: String(cString: c))
                    }
                }
            }
            sqlite3_finalize(stmt)

            let deleteSQL = "DELETE FROM items WHERE id NOT IN (SELECT id FROM items ORDER BY created_at DESC LIMIT ?);"
            var del: OpaquePointer?
            if sqlite3_prepare_v2(db, deleteSQL, -1, &del, nil) == SQLITE_OK {
                sqlite3_bind_int(del, 1, Int32(limit))
                if sqlite3_step(del) != SQLITE_DONE {
                    NSLog("[SnapBoard] 淘汰失败: \(lastError())")
                }
            }
            sqlite3_finalize(del)
        }
    }
}
