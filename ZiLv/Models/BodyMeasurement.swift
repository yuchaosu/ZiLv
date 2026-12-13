import Foundation
import SwiftData
import UIKit

/// 围度与体态照片（照片只存在本机 App 内，不写入「健康」、不上传）
@Model
final class BodyMeasurement {
    var uid: String = UUID().uuidString
    var date: Date = Date.now
    /// 厘米，-1 表示没量
    var waistCm: Double = -1
    var chestCm: Double = -1
    var hipCm: Double = -1
    var armCm: Double = -1
    var thighCm: Double = -1
    var neckCm: Double = -1
    var note: String = ""
    /// 照片文件名（Application Support/BodyPhotos）
    var photoFile: String?

    init(date: Date = .now) { self.date = date }

    static let fields: [(title: String, key: ReferenceWritableKeyPath<BodyMeasurement, Double>)] = [
        ("腰围", \.waistCm), ("胸围", \.chestCm), ("臀围", \.hipCm), ("臂围", \.armCm), ("大腿围", \.thighCm), ("颈围", \.neckCm)
    ]

    static var photoDir: URL {
        let d = URL.applicationSupportDirectory.appending(path: "BodyPhotos", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    var photoURL: URL? { photoFile.map { Self.photoDir.appending(path: $0) } }
    var photo: UIImage? { photoURL.flatMap { UIImage(contentsOfFile: $0.path) } }

    func setPhoto(_ image: UIImage?) {
        if let old = photoURL { try? FileManager.default.removeItem(at: old) }
        photoFile = nil
        guard let image, let data = image.jpegData(compressionQuality: 0.8) else { return }
        let name = "\(uid)-\(Int(Date.now.timeIntervalSince1970)).jpg"
        try? data.write(to: Self.photoDir.appending(path: name), options: [.atomic, .completeFileProtection])
        photoFile = name
    }
}

/// 长度单位跟重量单位走：公斤 ↔ 厘米，磅 ↔ 英寸
enum LengthUnit {
    static var usesInches: Bool { WeightUnit.body == .lb }
    static var symbol: String { usesInches ? "in" : "cm" }
    static func fromCm(_ cm: Double) -> Double { usesInches ? cm / 2.54 : cm }
    static func toCm(_ v: Double) -> Double { usesInches ? v * 2.54 : v }
    static func text(_ cm: Double) -> String { cm < 0 ? "—" : String(format: "%.1f %@", fromCm(cm), symbol) }
}
