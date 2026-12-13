import Foundation
import SwiftData

/// 备份与恢复：把数据库文件（含较大字段的外部文件，如食物图片）、体态照片和设置打包成一个 .zip（标准 ZIP，不压缩）。
/// 恢复在下次启动、打开数据库之前进行，保证完整一致。Key（钥匙串）不在备份里。
enum BackupService {
    static let marker = "zilv-backup.json"
    static var pendingDir: URL { URL.applicationSupportDirectory.appending(path: "PendingRestore", directoryHint: .isDirectory) }
    static var defaultStore: URL { URL.applicationSupportDirectory.appending(path: "default.store") }

    /// SwiftData 把较大的字段（@Attribute(.externalStorage)，如食物图片）存在数据库旁边的这个目录里
    static func externalDataDir(for store: URL) -> URL {
        store.deletingLastPathComponent()
            .appending(path: ".\(store.deletingPathExtension().lastPathComponent)_SUPPORT/_EXTERNAL_DATA", directoryHint: .isDirectory)
    }

    struct Info: Codable { var app = "紫律"; var version = 1; var createdAt: Date; var files: [String] }

    // MARK: 备份

    /// 生成备份文件（临时目录），返回文件地址
    @MainActor
    static func makeBackup(container: ModelContainer, now: Date = .now) throws -> URL {
        try container.mainContext.save()
        let store = container.configurations.first?.url ?? defaultStore
        var entries: [(String, Data)] = []
        for suffix in ["", "-wal", "-shm"] {
            let u = URL(fileURLWithPath: store.path + suffix)
            if let d = try? Data(contentsOf: u) { entries.append(("store/" + u.lastPathComponent, d)) }
        }
        guard entries.contains(where: { $0.0 == "store/" + store.lastPathComponent }) else { throw CocoaError(.fileNoSuchFile) }
        for f in (try? FileManager.default.contentsOfDirectory(at: externalDataDir(for: store), includingPropertiesForKeys: nil)) ?? [] {
            if let d = try? Data(contentsOf: f) { entries.append(("store-ext/" + f.lastPathComponent, d)) }
        }
        let photos = BodyMeasurement.photoDir
        for f in (try? FileManager.default.contentsOfDirectory(at: photos, includingPropertiesForKeys: nil)) ?? [] {
            if let d = try? Data(contentsOf: f) { entries.append(("photos/" + f.lastPathComponent, d)) }
        }
        if let id = Bundle.main.bundleIdentifier, let prefs = UserDefaults.standard.persistentDomain(forName: id),
           let d = try? PropertyListSerialization.data(fromPropertyList: prefs, format: .binary, options: 0) {
            entries.append(("settings.plist", d))
        }
        let info = Info(createdAt: now, files: entries.map(\.0))
        entries.insert((marker, try JSONEncoder().encode(info)), at: 0)
        let name = "紫律备份-\(now.formatted(.iso8601.year().month().day())).zip"
        let url = FileManager.default.temporaryDirectory.appending(path: name)
        try BackupArchive.write(entries).write(to: url, options: .atomic)
        return url
    }

    // MARK: 恢复

    enum RestoreError: LocalizedError {
        case notBackup, noStore
        var errorDescription: String? {
            switch self {
            case .notBackup: return "这不是紫律的备份文件。"
            case .noStore: return "备份里没有数据库。"
            }
        }
    }

    /// 检查备份并放到待恢复目录；下次启动时生效
    static func stageRestore(from url: URL) throws -> Info {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let entries = try BackupArchive.read(Data(contentsOf: url))
        guard let m = entries.first(where: { $0.0 == marker }), let info = try? JSONDecoder().decode(Info.self, from: m.1) else {
            throw RestoreError.notBackup
        }
        guard entries.contains(where: { $0.0.hasPrefix("store/") && $0.0.hasSuffix(".store") }) else { throw RestoreError.noStore }
        try? FileManager.default.removeItem(at: pendingDir)
        for (name, data) in entries {
            let dest = pendingDir.appending(path: name)
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: dest, options: .atomic)
        }
        return info
    }

    static var hasPendingRestore: Bool { FileManager.default.fileExists(atPath: pendingDir.appending(path: marker).path) }

    /// App 启动、打开数据库之前调用
    static func applyPendingRestoreIfNeeded(store: URL = defaultStore) {
        guard hasPendingRestore else { return }
        let fm = FileManager.default
        let storeDir = pendingDir.appending(path: "store")
        if let files = try? fm.contentsOfDirectory(at: storeDir, includingPropertiesForKeys: nil), !files.isEmpty {
            for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: store.path + suffix) }
            for f in files {
                let suffix = f.lastPathComponent.hasSuffix("-wal") ? "-wal" : f.lastPathComponent.hasSuffix("-shm") ? "-shm" : ""
                try? fm.copyItem(at: f, to: URL(fileURLWithPath: store.path + suffix))
            }
            // 外部字段文件跟着数据库一起换（备份里没有就清空，旧库的不再被引用）
            let ext = externalDataDir(for: store)
            try? fm.removeItem(at: ext)
            if let extFiles = try? fm.contentsOfDirectory(at: pendingDir.appending(path: "store-ext"), includingPropertiesForKeys: nil),
               !extFiles.isEmpty {
                try? fm.createDirectory(at: ext, withIntermediateDirectories: true)
                for f in extFiles { try? fm.copyItem(at: f, to: ext.appending(path: f.lastPathComponent)) }
            }
        }
        let photos = pendingDir.appending(path: "photos")
        if let files = try? fm.contentsOfDirectory(at: photos, includingPropertiesForKeys: nil) {
            for f in files {
                let dest = BodyMeasurement.photoDir.appending(path: f.lastPathComponent)
                try? fm.removeItem(at: dest)
                try? fm.copyItem(at: f, to: dest)
            }
        }
        if let d = try? Data(contentsOf: pendingDir.appending(path: "settings.plist")),
           let prefs = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
           let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.setPersistentDomain(prefs, forName: id)
        }
        try? fm.removeItem(at: pendingDir)
    }

    // MARK: CSV

    static func csv(_ rows: [[String]]) -> String {
        rows.map { $0.map { v in
            v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
        }.joined(separator: ",") }.joined(separator: "\n")
    }

    @MainActor
    static func workoutsCSV(_ sessions: [WorkoutSession], records: [WorkoutRecord]) -> String {
        var rows = [["日期", "训练", "动作", "组类型", "重量(kg)", "次数", "秒", "距离(km)", "余力", "右侧重量(kg)", "右侧次数", "右侧秒", "输入重量", "输入单位", "右侧输入重量", "左右记录"]]
        let f = ISO8601DateFormatter()
        for s in sessions.sorted(by: { $0.startedAt < $1.startedAt }) where !s.isActive {
            for e in s.exercises {
                for x in e.sets where x.done {
                    // 公斤取到 0.001；另附输入的原值和单位（旧数据没有 = 空）
                    // 双手各一个：重量是每手的；展开了左右手不同重量时右侧重量单独列
                    let entry = x.weightEntry(.left), right = x.hasSides ? x.weightEntry(.right) : nil
                    rows.append([f.string(from: s.startedAt), s.displayTitle, e.name, x.kind.rawValue, WeightUnit.trimmed(x.weight), "\(x.reps)",
                                 x.seconds.cleanString, x.distanceKm.cleanString, x.rir.map(String.init) ?? "",
                                 x.hasSides ? WeightUnit.trimmed(x.weight(.right)) : "", x.rightReps.map(String.init) ?? "",
                                 x.rightSeconds.map(\.cleanString) ?? "",
                                 entry.map { WeightUnit.trimmed($0.value) } ?? "", (entry ?? right)?.unit.rawValue ?? "",
                                 right.map { WeightUnit.trimmed($0.value) } ?? "",
                                 e.sideMode == .bilateral ? "" : e.sideMode.shortTitle + (e.sideMode.perHand ? "（重量按每手）" : "")])
                }
            }
        }
        rows.append([])
        rows.append(["日期", "运动", "分钟", "消耗(千卡)", "距离(km)"])
        for r in records.sorted(by: { $0.date < $1.date }) {
            rows.append([f.string(from: r.date), r.exerciseName, r.durationMinutes.cleanString, "\(Int(r.calories))", r.distanceKm.cleanString])
        }
        return "\u{FEFF}" + csv(rows)   // 带 BOM，Excel 打开中文不乱码
    }

    @MainActor
    static func foodsCSV(_ foods: [FoodEntry]) -> String {
        // 营养素（膳食纤维、钠、维生素、矿物质…）各占一列；没有数据留空（不是 0）
        let micros = Micro.displayOrder
        var rows = [["日期", "餐次", "名称", "克", "千卡", "蛋白(g)", "碳水(g)", "脂肪(g)"] + micros.map { "\($0.title)(\($0.unit))" }]
        let f = ISO8601DateFormatter()
        for e in foods.sorted(by: { $0.date < $1.date }) {
            let m = e.micros
            rows.append([f.string(from: e.date), e.meal.title, e.name, "\(Int(e.grams))", "\(Int(e.calories))",
                         e.protein.cleanString, e.carbs.cleanString, e.fat.cleanString]
                        + micros.map { x in m[x].map { String(format: "%.4g", $0) } ?? "" })
        }
        return "\u{FEFF}" + csv(rows)
    }
}

/// 最小的 ZIP 读写（只用「存储」方式，不压缩）：备份内部使用
enum BackupArchive {
    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }
    static func crc32(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for b in d { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }

    private static func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    private static func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) } }

    static func write(_ entries: [(String, Data)]) -> Data {
        var out = Data()
        var central = Data()
        for (name, data) in entries {
            let n = Array(name.utf8)
            let crc = crc32(data)
            let offset = UInt32(out.count)
            out += le32(0x04034b50) + le16(20) + le16(0x0800) + le16(0) + le16(0) + le16(0)
            out += le32(crc) + le32(UInt32(data.count)) + le32(UInt32(data.count)) + le16(n.count) + le16(0)
            out += n; out += data
            central += le32(0x02014b50) + le16(20) + le16(20) + le16(0x0800) + le16(0) + le16(0) + le16(0)
            central += le32(crc) + le32(UInt32(data.count)) + le32(UInt32(data.count)) + le16(n.count) + le16(0) + le16(0)
            central += le16(0) + le16(0) + le32(0) + le32(offset) + n
        }
        let cdOffset = UInt32(out.count)
        out += central
        out += le32(0x06054b50) + le16(0) + le16(0) + le16(entries.count) + le16(entries.count)
        out += le32(UInt32(central.count)) + le32(cdOffset) + le16(0)
        return out
    }

    enum ArchiveError: Error { case corrupt, unsupported }

    static func read(_ data: Data) throws -> [(String, Data)] {
        let b = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 1 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 3 < b.count ? u16(o) | u16(o + 2) << 16 : 0 }
        guard b.count >= 22 else { throw ArchiveError.corrupt }
        var eocd = -1
        for i in stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1) where u32(i) == 0x06054b50 { eocd = i; break }
        guard eocd >= 0 else { throw ArchiveError.corrupt }
        var p = u32(eocd + 16)
        var out: [(String, Data)] = []
        for _ in 0..<u16(eocd + 10) {
            guard u32(p) == 0x02014b50 else { throw ArchiveError.corrupt }
            let method = u16(p + 10), size = u32(p + 20), nlen = u16(p + 28), xlen = u16(p + 30), clen = u16(p + 32), local = u32(p + 42)
            let name = String(decoding: b[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            p += 46 + nlen + xlen + clen
            guard method == 0 else { throw ArchiveError.unsupported }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + size <= b.count else { throw ArchiveError.corrupt }
            let d = Data(b[start..<(start + size)])
            guard crc32(d) == UInt32(truncatingIfNeeded: u32(p - 46 - nlen - xlen - clen + 16)) else { throw ArchiveError.corrupt }
            out.append((name, d))
        }
        return out
    }
}
