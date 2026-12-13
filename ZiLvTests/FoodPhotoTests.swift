import XCTest
import SwiftData
import UIKit
import ImageIO
import UniformTypeIdentifiers
@testable import ZiLv

/// 食物图片：缩小、转正、去元数据；用户图片的优先级；复制内置带图；初始化 / 备份覆盖
@MainActor
final class FoodPhotoTests: XCTestCase {

    // MARK: 测试图片

    /// 左半红、右半蓝的 w×h 图片（原始像素，不含方向）
    private func halves(_ w: Int, _ h: Int) -> CGImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        return r.image { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
            UIColor.blue.setFill(); ctx.fill(CGRect(x: w / 2, y: 0, width: w - w / 2, height: h))
        }.cgImage!
    }

    /// 像照片的图：渐变 + 若干圆
    private func photoLike(_ w: Int, _ h: Int) -> CGImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        return r.image { ctx in
            let cg = ctx.cgContext
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [UIColor.systemOrange.cgColor, UIColor.brown.cgColor, UIColor.systemYellow.cgColor] as CFArray,
                               locations: [0, 0.5, 1])!
            cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: w, y: h), options: [])
            for i in 0..<40 {
                UIColor(hue: CGFloat(i) / 40, saturation: 0.6, brightness: 0.9, alpha: 0.7).setFill()
                cg.fillEllipse(in: CGRect(x: (i * 97) % w, y: (i * 53) % h, width: 60 + i * 7, height: 50 + i * 5))
            }
        }.cgImage!
    }

    /// 带方向标记、GPS、拍摄时间、相机型号的 JPEG（模拟相册原图）
    private func jpegWithMetadata(_ cg: CGImage, orientation: Int) -> Data {
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        let props: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 39.9, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 116.4, kCGImagePropertyGPSLongitudeRef: "E"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:01:02 03:04:05",
                                             kCGImagePropertyExifUserComment: "secret"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: "iPhone 18 Pro"],
        ]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    private func info(_ data: Data) -> (w: Int, h: Int, props: [CFString: Any], type: String, image: CGImage) {
        let src = CGImageSourceCreateWithData(data as CFData, nil)!
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
        return (img.width, img.height, props, CGImageSourceGetType(src) as String? ?? "", img)
    }

    /// 某点的颜色（0…255 RGB）
    private func pixel(_ cg: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int) {
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return (Int(px[0]), Int(px[1]), Int(px[2]))
    }

    // MARK: 图片处理

    func testLibraryPhotoDownscaledOrientedAndStripped() throws {
        // 原图 3000×2000 横向像素，方向 6（显示时顺时针转 90° → 竖图）；左半红 → 转正后在上半
        let raw = jpegWithMetadata(halves(3000, 2000), orientation: 6)
        let out = try XCTUnwrap(FoodPhotoProcessor.process(data: raw))
        let i = info(out)
        XCTAssertEqual(max(i.w, i.h), 400, "长边 400 px")
        XCTAssertEqual(i.h, 400); XCTAssertEqual(i.w, 267, accuracy: 1)
        let top = pixel(i.image, x: i.w / 2, y: 40), bottom = pixel(i.image, x: i.w / 2, y: i.h - 40)
        XCTAssertGreaterThan(top.r, 180); XCTAssertLessThan(top.b, 80)
        XCTAssertGreaterThan(bottom.b, 180); XCTAssertLessThan(bottom.r, 80)
        // 元数据：没有 GPS、拍摄时间、备注、相机型号；方向已应用（无标记或为 1）
        XCTAssertNil(i.props[kCGImagePropertyGPSDictionary])
        let exif = i.props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(exif[kCGImagePropertyExifDateTimeOriginal])
        XCTAssertNil(exif[kCGImagePropertyExifUserComment])
        let tiff = i.props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(tiff[kCGImagePropertyTIFFMake]); XCTAssertNil(tiff[kCGImagePropertyTIFFModel])
        XCTAssertEqual(i.props[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        XCTAssertFalse(out.range(of: Data("iPhone 18 Pro".utf8)) != nil, "相机型号不能出现在文件里")
        XCTAssertFalse(out.range(of: Data("secret".utf8)) != nil)
        XCTAssertTrue([UTType.heic.identifier, UTType.jpeg.identifier].contains(i.type), i.type)
        print("FoodPhoto: 格式 \(i.type)，两色图 \(out.count) 字节（原图 \(raw.count)）")
    }

    func testCameraImageOrientationApplied() throws {
        // 相机给的 UIImage：像素 800×400，方向 .right（显示为竖图 400×800）
        let ui = UIImage(cgImage: halves(800, 400), scale: 1, orientation: .right)
        let out = try XCTUnwrap(FoodPhotoProcessor.process(ui))
        let i = info(out)
        XCTAssertEqual(i.w, 200); XCTAssertEqual(i.h, 400)
        XCTAssertGreaterThan(pixel(i.image, x: 100, y: 30).r, 180, "左半（红）转正后在上面")
        XCTAssertGreaterThan(pixel(i.image, x: 100, y: 370).b, 180)
        XCTAssertNil(i.props[kCGImagePropertyGPSDictionary])
    }

    func testSmallImageNotUpscaledAndBytesBounded() throws {
        let small = try XCTUnwrap(FoodPhotoProcessor.process(UIImage(cgImage: halves(120, 80))))
        XCTAssertEqual(info(small).w, 120); XCTAssertEqual(info(small).h, 80)

        // 像照片的 4032×3024 图：处理后长边 400，大小有上限
        let big = jpegWithMetadata(photoLike(4032, 3024), orientation: 1)
        let out = try XCTUnwrap(FoodPhotoProcessor.process(data: big))
        XCTAssertEqual(info(out).w, 400); XCTAssertEqual(info(out).h, 300)
        XCTAssertLessThan(out.count, 60_000, "一张小图不超过 60 KB")
        let cam = try XCTUnwrap(FoodPhotoProcessor.process(UIImage(cgImage: photoLike(4032, 3024))))
        XCTAssertLessThan(cam.count, 60_000)
        print("FoodPhoto: 照片样图 4032×3024 原 \(big.count) 字节 → 相册 \(out.count) 字节 / 相机 \(cam.count) 字节")

        // 最坏情况：满屏随机噪点（细节最多，最难压缩），仍有上限
        var rng = SystemRandomNumberGenerator()
        let w = 1600, h = 1200
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) { let v = UInt32.random(in: 0...UInt32.max, using: &rng); bytes[i * 4] = UInt8(v & 255); bytes[i * 4 + 1] = UInt8((v >> 8) & 255); bytes[i * 4 + 2] = UInt8((v >> 16) & 255) }
        let noise = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
        let worst = try XCTUnwrap(FoodPhotoProcessor.process(UIImage(cgImage: noise)))
        XCTAssertLessThan(worst.count, 200_000, "噪点图也不超过 200 KB")
        print("FoodPhoto: 噪点图 1600×1200 → \(worst.count) 字节")

        // 透明 PNG 也能处理（白底）
        let png = UIImage(cgImage: halves(500, 500)).pngData()!
        XCTAssertNotNil(FoodPhotoProcessor.process(data: png))
        XCTAssertNil(FoodPhotoProcessor.process(data: Data("not an image".utf8)))
    }

    /// 真实照片（内置配图，Wikimedia 实拍）处理后的大小；以及 JPEG 备用编码同样不带元数据
    func testRealPhotoSizeAndJPEGFallback() throws {
        var sizes: [Int] = []
        for c in FoodImages.credits.prefix(20) {
            guard let url = Bundle.main.url(forResource: (c.file as NSString).deletingPathExtension, withExtension: "jpg"),
                  let raw = try? Data(contentsOf: url) else { continue }
            let out = try XCTUnwrap(FoodPhotoProcessor.process(data: raw))
            XCTAssertLessThanOrEqual(max(info(out).w, info(out).h), 400)
            XCTAssertLessThan(out.count, 80_000)
            sizes.append(out.count)
        }
        XCTAssertFalse(sizes.isEmpty)
        print("FoodPhoto: 实拍配图 \(sizes.count) 张，处理后 \(sizes.min()!)…\(sizes.max()!) 字节，平均 \(sizes.reduce(0, +) / sizes.count)")

        let jpg = try XCTUnwrap(FoodPhotoProcessor.encode(photoLike(400, 300), type: .jpeg, quality: FoodPhotoProcessor.jpegQuality))
        let i = info(jpg)
        XCTAssertEqual(i.type, UTType.jpeg.identifier)
        XCTAssertNil(i.props[kCGImagePropertyGPSDictionary])
        XCTAssertNil((i.props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel])
    }

    func testCacheFingerprintSeesWholeData() {
        var a = Data(repeating: 7, count: 5000), b = a
        b[4999] = 8
        XCTAssertNotEqual(FoodPhotoCache.fingerprint(a), FoodPhotoCache.fingerprint(b), "只改结尾也要换缓存键")
        a[0] = 7
        XCTAssertEqual(FoodPhotoCache.fingerprint(a), FoodPhotoCache.fingerprint(Data(repeating: 7, count: 5000)))
    }

    // MARK: 优先级

    private func container() throws -> ModelContainer {
        try ModelContainer(for: AppSchema.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    func testUserPhotoPrecedence() throws {
        let c = try container(), ctx = c.mainContext
        let a = Data("A".utf8), b = Data("B".utf8), cc = Data("C".utf8), d = Data("D".utf8)
        let mine = CustomFood(name: "土鸡蛋", per100: Per100(kcal: 150, protein: 13, carbs: 1, fat: 10)); mine.photoData = a
        let copy = CustomFood(name: "鸡蛋", variant: "水煮", per100: Per100(kcal: 143, protein: 13, carbs: 1, fat: 9.5))
        copy.basedOnBuiltInKey = "鸡蛋|水煮"; copy.photoData = cc
        let bar = CustomFood(name: "蛋白棒", brand: "示例", per100: Per100(kcal: 380, protein: 33, carbs: 38, fat: 12)); bar.kind = .product
        bar.photoData = d
        let none = CustomFood(name: "米饭", per100: Per100(kcal: 116, protein: 2.6, carbs: 26, fat: 0.3))
        [mine, copy, bar, none].forEach(ctx.insert)
        ctx.insert(BuiltInFoodPhoto(key: "鸡蛋", photoData: b))
        try ctx.save()

        let idx = FoodPhotoIndex()
        idx.reload(ctx)
        // 来自自建食物：那条的图片
        XCTAssertEqual(idx.photo(name: "土鸡蛋", source: .custom), a)
        XCTAssertEqual(idx.photo(name: "鸡蛋", variant: "水煮", source: .custom), cc)
        XCTAssertEqual(idx.photo(name: "示例 蛋白棒", source: .label), d, "成品记录名带品牌")
        // 来自内置库：内置换的图，不用同名副本的
        XCTAssertEqual(idx.photo(name: "鸡蛋", variant: "水煮", source: .database), b)
        XCTAssertEqual(idx.photo(name: "鸡蛋·水煮"), b, "记录名带状态，按食物库匹配")
        // 没有用户图片：nil（再由内置配图 / 默认图标接手）
        XCTAssertNil(idx.photo(name: "米饭", source: .custom))
        XCTAssertNil(idx.photo(name: "米饭", source: .database))
        XCTAssertNotNil(FoodImages.image(forFood: "米饭"), "回落到内置配图")

        // 恢复默认图片
        BuiltInFoodPhoto.set(nil, for: "鸡蛋", in: ctx)
        idx.reload(ctx)
        XCTAssertNil(idx.photo(name: "鸡蛋", source: .database))
        XCTAssertNil(BuiltInFoodPhoto.find("鸡蛋", in: ctx))
        // 删掉自建食物后不再找到
        ctx.delete(mine); try ctx.save(); idx.reload(ctx)
        XCTAssertNil(idx.photo(name: "土鸡蛋", source: .custom))
        idx.clear()
        XCTAssertNil(idx.photo(name: "鸡蛋", variant: "水煮", source: .custom))
    }

    func testBuiltInPhotoSetReplaceAndNoCopy() throws {
        let c = try container(), ctx = c.mainContext
        BuiltInFoodPhoto.set(Data("1".utf8), for: "鸡蛋", in: ctx)
        BuiltInFoodPhoto.set(Data("2".utf8), for: "鸡蛋", in: ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<BuiltInFoodPhoto>()), 1, "更换不新增")
        XCTAssertEqual(BuiltInFoodPhoto.find("鸡蛋", in: ctx)?.photoData, Data("2".utf8))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<CustomFood>()), 0, "换内置图片不复制食物")
        // 只换图片 → 不复制；改了营养 → 复制；都没改（「复制为自定义」）→ 复制
        XCTAssertFalse(BuiltInFoodPhoto.createsCopy(nutritionChanged: false, photoChanged: true))
        XCTAssertTrue(BuiltInFoodPhoto.createsCopy(nutritionChanged: true, photoChanged: true))
        XCTAssertTrue(BuiltInFoodPhoto.createsCopy(nutritionChanged: true, photoChanged: false))
        XCTAssertTrue(BuiltInFoodPhoto.createsCopy(nutritionChanged: false, photoChanged: false))
        // 只含部分模型的数据库：不读不写，不崩
        let partial = try ModelContainer(for: CustomFood.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        BuiltInFoodPhoto.set(Data("x".utf8), for: "鸡蛋", in: partial.mainContext)
        XCTAssertNil(BuiltInFoodPhoto.find("鸡蛋", in: partial.mainContext))
    }

    /// 编辑内置食物的营养 → 复制成自定义：带上内置换的图片（和表单同一流程：打开时读自选图片，保存时写进副本）
    func testCopyInheritsBuiltInPhoto() throws {
        let c = try container(), ctx = c.mainContext
        let pic = try XCTUnwrap(FoodPhotoProcessor.process(UIImage(cgImage: halves(900, 600))))
        BuiltInFoodPhoto.set(pic, for: "鸡蛋", in: ctx)
        let egg = try XCTUnwrap(FoodDatabase.named("鸡蛋"))
        let v = try XCTUnwrap(egg.variant("水煮") ?? egg.variants.first)
        let formPhoto = BuiltInFoodPhoto.find(egg.name, in: ctx)?.photoData
        var edit = LabelEdit(builtIn: egg, variant: v)
        edit.kcal = 150
        let copy = edit.makeFood(kind: .ingredient, source: .custom)
        copy.photoData = formPhoto
        copy.basedOnBuiltInKey = CustomFood.builtInKey(egg.name, v.label)
        ctx.insert(copy); try ctx.save()
        XCTAssertEqual(copy.photoData, pic)
        // 之后恢复内置的默认图片，副本的图片不受影响
        BuiltInFoodPhoto.set(nil, for: "鸡蛋", in: ctx)
        let back = try ctx.fetch(FetchDescriptor<CustomFood>()).first
        XCTAssertEqual(back?.photoData, pic)
    }

    // MARK: 旧数据 / 初始化 / 备份

    func testOldDataDecodesWithoutPhoto() throws {
        // 新字段是可选的外部存储：旧库升级（轻量迁移）后为 nil
        let entity = try XCTUnwrap(Schema([CustomFood.self]).entities.first { $0.name == "CustomFood" })
        let attr = try XCTUnwrap(entity.attributes.first { $0.name == "photoData" })
        XCTAssertTrue(attr.isOptional)
        XCTAssertTrue(attr.options.contains(.externalStorage))
        let f = CustomFood(name: "旧食物", per100: Per100(kcal: 100, protein: 1, carbs: 1, fat: 1))
        XCTAssertNil(f.photoData)
        XCTAssertTrue(AppSchema.models.contains { $0 == BuiltInFoodPhoto.self }, "初始化会删除内置换的图片")
    }

    func testResetDeletesPhotos() throws {
        let c = try container(), ctx = c.mainContext
        let f = CustomFood(name: "土鸡蛋", per100: Per100(kcal: 150, protein: 13, carbs: 1, fat: 10)); f.photoData = Data("A".utf8)
        ctx.insert(f)
        ctx.insert(BuiltInFoodPhoto(key: "鸡蛋", photoData: Data("B".utf8)))
        try ctx.save()
        try AppReset.deleteAllRecords(ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<CustomFood>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<BuiltInFoodPhoto>()), 0)
        XCTAssertEqual(StorageUsage.foodPhotoBytes(ctx), 0)
    }

    func testBackupIncludesPhotos() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let schema = Schema([CustomFood.self, BuiltInFoodPhoto.self])
        let small = try XCTUnwrap(FoodPhotoProcessor.process(UIImage(cgImage: photoLike(1200, 900))))
        // 大字段一定存在外部文件里，测试外部目录也进了备份
        let large = Data((0..<600_000).map { UInt8(truncatingIfNeeded: $0 &* 2654435761 >> 13) })
        let src = dir.appending(path: "a.store")
        do {
            let c = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: src))
            let f = CustomFood(name: "土鸡蛋", per100: Per100(kcal: 150, protein: 13, carbs: 1, fat: 10)); f.photoData = small
            let g = CustomFood(name: "大图", per100: Per100(kcal: 1, protein: 0, carbs: 0, fat: 0)); g.photoData = large
            c.mainContext.insert(f); c.mainContext.insert(g)
            c.mainContext.insert(BuiltInFoodPhoto(key: "鸡蛋", photoData: small))
            try c.mainContext.save()
            XCTAssertEqual(StorageUsage.foodPhotoBytes(c.mainContext), small.count * 2 + large.count)
            let extFiles = (try? FileManager.default.contentsOfDirectory(atPath: BackupService.externalDataDir(for: src).path)) ?? []
            print("FoodPhoto: 外部存储文件 \(extFiles.count) 个（小图 \(small.count) 字节）")
            XCTAssertFalse(extFiles.isEmpty, "大字段在外部目录")
            let zip = try BackupService.makeBackup(container: c)
            let names = try BackupArchive.read(Data(contentsOf: zip)).map(\.0)
            XCTAssertTrue(names.contains { $0.hasPrefix("store-ext/") })
            _ = try BackupService.stageRestore(from: zip)
        }
        let dst = dir.appending(path: "b.store")
        BackupService.applyPendingRestoreIfNeeded(store: dst)
        let c2 = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: dst))
        let foods = try c2.mainContext.fetch(FetchDescriptor<CustomFood>())
        XCTAssertEqual(foods.first { $0.name == "土鸡蛋" }?.photoData, small)
        XCTAssertEqual(foods.first { $0.name == "大图" }?.photoData, large)
        XCTAssertEqual(BuiltInFoodPhoto.find("鸡蛋", in: c2.mainContext)?.photoData, small)
    }
}
