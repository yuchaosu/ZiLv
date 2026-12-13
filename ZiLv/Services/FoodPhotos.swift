import Foundation
import SwiftData
import UIKit
import ImageIO
import UniformTypeIdentifiers
import Observation

// MARK: - 内置食物的自选图片

/// 用户给内置食物换的图片（按内置食物名称，各状态共用，和内置配图一致）。内置数据本身不动；删掉这条 = 恢复默认图片
@Model
final class BuiltInFoodPhoto {
    /// 内置食物名称（FoodItem.name）
    var key: String = ""
    @Attribute(.externalStorage) var photoData: Data?
    var updatedAt: Date = Date.now

    init(key: String, photoData: Data?) {
        self.key = key
        self.photoData = photoData
        self.updatedAt = .now
    }

    /// 读取某个内置食物的自选图片记录
    @MainActor
    static func find(_ key: String, in context: ModelContext) -> BuiltInFoodPhoto? {
        guard inSchema(context) else { return nil }
        var d = FetchDescriptor<BuiltInFoodPhoto>(predicate: #Predicate { $0.key == key })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    /// 只含部分模型的调试 / 示例数据库里没有这张表：不读不写
    static func inSchema(_ context: ModelContext) -> Bool {
        context.container.schema.entities.contains { $0.name == "BuiltInFoodPhoto" }
    }

    /// 内置食物表单点保存：只换了图片 → 只存图片，不复制；改了营养（或什么都没改，即「复制为自定义」）→ 复制一份
    static func createsCopy(nutritionChanged: Bool, photoChanged: Bool) -> Bool { nutritionChanged || !photoChanged }

    /// 设置（data 非空）或恢复默认（nil）。使用指南进行中不保存
    @MainActor
    static func set(_ data: Data?, for key: String, in context: ModelContext) {
        guard !TutorialCenter.isActive, !key.isEmpty, inSchema(context) else { return }
        let existing = (try? context.fetch(FetchDescriptor<BuiltInFoodPhoto>(predicate: #Predicate { $0.key == key }))) ?? []
        if let data {
            if let first = existing.first {
                first.photoData = data
                first.updatedAt = .now
                existing.dropFirst().forEach(context.delete)
            } else {
                context.insert(BuiltInFoodPhoto(key: key, photoData: data))
            }
        } else {
            existing.forEach(context.delete)
        }
        try? context.save()
        FoodPhotoIndex.shared.reload(context)
    }
}

// MARK: - 图片处理：缩小、转正、去元数据

/// 食物图片只存一张小图：长边 400 px，HEIC 质量 0.6（不支持 HEIC 时 JPEG 0.7）；
/// 按拍摄方向转正后重新编码，不带任何元数据（EXIF、GPS、相机型号…）
enum FoodPhotoProcessor {
    static let maxEdge = 400
    static let heicQuality = 0.6
    static let jpegQuality = 0.7

    /// 相机拍的照片（UIImage 带方向）
    static func process(_ image: UIImage) -> Data? {
        let w = image.size.width * image.scale, h = image.size.height * image.scale
        guard w > 0, h > 0 else { return nil }
        let k = min(1, CGFloat(maxEdge) / max(w, h))
        let size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        // draw(in:) 按 imageOrientation 画，输出像素已经是正的
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let cg = rendered.cgImage else { return nil }
        return encode(cg)
    }

    /// 相册选的原始文件（JPEG / HEIC / PNG…，可能带方向标记和定位）
    static func process(data: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // 按 EXIF 方向转正
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return encode(flatten(cg) ?? cg)
    }

    /// 去掉透明通道（PNG 截图等），白底
    private static func flatten(_ cg: CGImage) -> CGImage? {
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return nil
        default: break
        }
        guard let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return ctx.makeImage()
    }

    /// 只写像素和压缩质量，不写任何元数据
    static func encode(_ cg: CGImage) -> Data? {
        encode(cg, type: .heic, quality: heicQuality) ?? encode(cg, type: .jpeg, quality: jpegQuality)
    }

    static func encode(_ cg: CGImage, type: UTType, quality: Double) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest), out.length > 0 else { return nil }
        return out as Data
    }
}

// MARK: - 缩略图缓存与查找

/// 已解码的食物图片（列表滚动时不重复解码）。按图片内容做键，换图后自动失效
enum FoodPhotoCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 300
        return c
    }()

    static func image(_ data: Data) -> UIImage? {
        let key = fingerprint(data) as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let img = UIImage(data: data)?.preparingForDisplay() ?? UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }

    static func removeAll() { cache.removeAllObjects() }

    /// 全部字节的 FNV-1a（Data 自带的 hash 只看开头几十字节，同类图片会撞）
    static func fingerprint(_ data: Data) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        data.withUnsafeBytes { buf in
            for b in buf { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        }
        return "\(data.count)-\(String(h, radix: 36))"
    }
}

/// 按名称找用户设的食物图片（记录行、食材行只有名称）。从数据库读一次，食物 / 图片有改动时重新读
@MainActor
@Observable
final class FoodPhotoIndex {
    static let shared = FoodPhotoIndex()

    /// 自建食物："名称|状态" 和 "名称"（含品牌的显示名也算）
    private(set) var customByKey: [String: Data] = [:]
    private(set) var customByName: [String: Data] = [:]
    /// 内置食物的自选图片：按内置名称
    private(set) var builtIn: [String: Data] = [:]

    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private weak var container: ModelContainer?

    /// App 启动时接上数据库：先读一次，之后自建食物 / 内置图片保存时自动重读
    func attach(_ container: ModelContainer) {
        self.container = container
        reload(container.mainContext)
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { note in
            guard Self.touchesPhotos(note.userInfo) else { return }
            MainActor.assumeIsolated {
                guard let c = FoodPhotoIndex.shared.container else { return }
                FoodPhotoIndex.shared.reload(c.mainContext)
            }
        }
    }

    nonisolated static func touchesPhotos(_ info: [AnyHashable: Any]?) -> Bool {
        guard let info else { return false }
        let names: Set<String> = ["CustomFood", "BuiltInFoodPhoto"]
        for k in [ModelContext.NotificationKey.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers] {
            if let ids = info[k.rawValue] as? [PersistentIdentifier], ids.contains(where: { names.contains($0.entityName) }) { return true }
        }
        return false
    }

    func reload(_ context: ModelContext) {
        let foods = (try? context.fetch(FetchDescriptor<CustomFood>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let photos = BuiltInFoodPhoto.inSchema(context) ? ((try? context.fetch(FetchDescriptor<BuiltInFoodPhoto>())) ?? []) : []
        load(foods: foods, builtIns: photos)
    }

    /// 建索引（较早建的优先，和列表一致）
    func load(foods: [CustomFood], builtIns: [BuiltInFoodPhoto]) {
        var byKey: [String: Data] = [:], byName: [String: Data] = [:], bi: [String: Data] = [:]
        // 只按名称找时：没有状态的那条优先
        let ordered = foods.filter { $0.variant.isEmpty } + foods.filter { !$0.variant.isEmpty }
        for f in ordered {
            guard let d = f.photoData, !d.isEmpty else { continue }
            for n in Set([f.name, f.displayName]) {
                let k = CustomFood.builtInKey(n, f.variant)
                if byKey[k] == nil { byKey[k] = d }
                if byName[n] == nil { byName[n] = d }
            }
        }
        for p in builtIns { if let d = p.photoData, !d.isEmpty { bi[p.key] = d } }
        customByKey = byKey; customByName = byName; builtIn = bi
    }

    /// 初始化后清空
    func clear() {
        customByKey = [:]; customByName = [:]; builtIn = [:]
        FoodPhotoCache.removeAll()
    }

    /// 内置食物的自选图片（按名称；带状态 / 品牌的记录名按食物库匹配）
    func builtInPhoto(forFood name: String) -> Data? {
        guard !builtIn.isEmpty else { return nil }
        if let d = builtIn[name] { return d }
        if let f = FoodDatabase.bestMatch(for: name) { return builtIn[f.name] }
        return nil
    }

    /// 用户图片优先级：来自自建食物（source 不是内置库）→ 那条自建食物的图片；
    /// 再看内置食物的自选图片。都没有返回 nil（调用方再用内置配图 / 默认图标）
    func photo(name: String, variant: String = "", source: IngredientSource? = nil) -> Data? {
        if source != .database {
            if let d = customByKey[CustomFood.builtInKey(name, variant)] ?? customByName[name] { return d }
        }
        return builtInPhoto(forFood: name)
    }
}
