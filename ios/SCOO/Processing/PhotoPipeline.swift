import UIKit
import CoreImage
import Vision
import Photos
import CoreLocation
import ImageIO
import UniformTypeIdentifiers

actor PhotoPipeline {
    private let context = CIContext(options: [.cacheIntermediates: false])

    /// `takenAt`: when the photo was taken (an imported photo's own date); printed by `dateStamp` and written into
    /// the JPEG's metadata so the Photos app shows the right day.
    /// `takenZone`: the time zone where it was taken (an imported photo's own EXIF offset), so the printed date and
    /// the file's local time are that place's, e.g. a Tokyo photo from 00:30 on 1월 1일 stays on 1월 1일.
    func process(data: Data, look: FilmLook, mode: CaptureMode, dateStamp: Bool, grain: Bool = true, aspectRatio: CGFloat? = nil,
                 sticker: UIImage? = nil, spot: CompanionSpot? = nil, takenAt: Date = Date(),
                 takenZone: TimeZone = .current) throws -> ProcessedPhoto {
        guard let uiImage = UIImage(data: data) else { throw SCOOError.message("사진을 열 수 없어요.") }
        // UIKit normalizes all EXIF orientations before cropping or Vision analysis.
        let size = uiImage.size
        let scale = min(1, 2400 / max(size.width, size.height))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let normalized = UIGraphicsImageRenderer(size: CGSize(width: size.width * scale, height: size.height * scale), format: format)
            .image { _ in uiImage.draw(in: CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)) }
        guard let cg = normalized.cgImage else { throw SCOOError.message("사진을 변환하지 못했어요.") }
        let original = CIImage(cgImage: cg)
        let targetRatio = min(3, max(0.25, aspectRatio ?? (original.extent.width / original.extent.height)))
        var rect = original.extent
        if rect.width / rect.height > targetRatio {
            let width = rect.height * targetRatio
            rect.origin.x = (rect.width - width) / 2; rect.size.width = width
        } else {
            let height = rect.width / targetRatio
            rect.origin.y = (rect.height - height) / 2; rect.size.height = height
        }
        let cropped = original.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        guard let analysisImage = context.createCGImage(cropped, from: cropped.extent) else {
            throw SCOOError.message("사진을 분석할 수 없어요.")
        }
        // Classification and quality use the plain scene; the friend is added afterwards so it never
        // changes the food guess or the light bonus, but it still receives the same film look.
        let classification = classify(analysisImage, mode: mode)
        let bonus = quality(analysisImage)
        var filmInput = cropped
        // A camera photo has the screen's shape; an imported one keeps its own.
        let place = aspectRatio == nil ? spot?.fitted(in: cropped.extent.size) : spot
        if let sticker, let place, let together = draw(sticker, at: place, on: analysisImage) {
            filmInput = CIImage(cgImage: together)
        }
        let result = look.apply(to: filmInput, finishing: true, grained: grain)
        guard let rendered = context.createCGImage(result, from: result.extent) else {
            throw SCOOError.message("필터를 적용하지 못했어요.")
        }
        var image = UIImage(cgImage: rendered)
        if dateStamp {
            image = DateStamp.draw(on: image, date: takenAt, zone: takenZone, format: format)
        }
        guard let jpeg = PhotoMetadata.jpeg(image, takenAt: takenAt, zone: takenZone) else { throw SCOOError.message("JPEG를 만들지 못했어요.") }
        return ProcessedPhoto(jpeg: jpeg, isFood: classification.0, bonus: bonus, classificationNote: classification.1, labels: classification.2)
    }

    /// Draws the friend into the frame at the same spot the viewfinder showed it. Returns nil if the image is missing.
    /// `sticker`: the floating friend's or baby's picture (made on the main thread).
    private func draw(_ sticker: UIImage, at spot: CompanionSpot, on base: CGImage) -> CGImage? {
        let size = CGSize(width: base.width, height: base.height)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let frame = spot.frame(in: size)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIImage(cgImage: base).draw(in: CGRect(origin: .zero, size: size))
            // Same soft drop shadow as on screen, scaled to the photo.
            context.cgContext.setShadow(offset: CGSize(width: 0, height: frame.width * 0.05), blur: frame.width * 0.07,
                                        color: UIColor.black.withAlphaComponent(0.28).cgColor)
            sticker.draw(in: frame)
        }.cgImage
    }

    /// (is food, note, scene labels). Labels are read in every mode for 오늘의 미션; the mode only overrides the food guess.
    private func classify(_ image: CGImage, mode: CaptureMode) -> (Bool, String, [String]) {
        let request = VNClassifyImageRequest()
        let labels: [String]
        var failed = false
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            labels = (request.results ?? []).prefix(30).filter { $0.confidence >= 0.2 }.map(\.identifier)
        } catch {
            labels = []
            failed = true
        }
        if mode == .food { return (true, "음식 모드를 직접 선택했어요.", labels) }
        if mode == .daily { return (false, "일상 모드를 직접 선택했어요.", labels) }
        if failed { return (false, "자동 분류를 사용할 수 없어 일상으로 기록했어요.", labels) }
        do {
            let foodTerms: Set<String> = ["food", "food_and_drink", "food_and_beverage", "meal", "dish", "cuisine", "dessert", "pizza", "pasta", "bread", "cake", "cookie", "sushi", "salad", "soup", "sandwich", "fruit", "vegetable", "coffee", "tea", "beverage", "ice_cream", "chocolate", "pastry", "noodle", "rice", "steak", "hamburger", "seafood"]
            let match = request.results?.prefix(25).first { result in
                let identifier = result.identifier.lowercased().replacingOccurrences(of: " ", with: "_")
                return result.confidence >= 0.25 && foodTerms.contains(where: { term in
                    identifier == term || identifier.hasPrefix(term + "_") || identifier.hasSuffix("_" + term)
                })
            }
            if let match { return (true, "음식 추정 · \(match.identifier) \(Int(match.confidence * 100))%", labels) }
            return (false, "일상으로 분류했어요. 음식이면 촬영 전 음식 모드를 골라 주세요.", labels)
        }
    }

    private func quality(_ image: CGImage) -> Int {
        let width = 96, height = 128
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn = bytes.withUnsafeMutableBytes { pointer -> Bool in
            guard let ctx = CGContext(data: pointer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? GrowthRules.qualityBonus(luminance: bytes.map(Double.init), width: width, height: height) : 0
    }
}

/// The date printed in the corner, like an old compact digital camera: orange digits, "2026 . 08 . 22".
enum DateStamp {
    static let color = UIColor(red: 1, green: 0.55, blue: 0.13, alpha: 0.96)

    /// The day as it was where the photo was taken (`zone`).
    static func text(_ date: Date, zone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy . MM . dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        return formatter.string(from: date)
    }

    static func draw(on image: UIImage, date: Date, zone: TimeZone = .current, format: UIGraphicsImageRendererFormat) -> UIImage {
        // Measured on 4:3 compact-camera photos: digits about 2.4% of the width tall, ending 6% from the right
        // and 9% from the bottom. A short side keeps the same size, so tall phone photos read the same.
        let short = min(image.size.width, image.size.height)
        let font = UIFont.monospacedDigitSystemFont(ofSize: short * 0.042, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: short * 0.002]
        let text = Self.text(date, zone: zone) as NSString
        let size = text.size(withAttributes: attributes)
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
            text.draw(at: CGPoint(x: image.size.width - size.width - short * 0.06,
                                  y: image.size.height - size.height - short * 0.075), withAttributes: attributes)
        }
    }
}

/// The JPEG with its date (and a camera name) inside, so the Photos app files it on the day it was taken.
/// Location is not written into the file (a shared photo would carry it); `PhotoLibraryWriter` gives it to
/// the Photos app separately when the user keeps places.
enum PhotoMetadata {
    /// `zone`: where it was taken; the EXIF local time and its offset are written for that place.
    static func jpeg(_ image: UIImage, takenAt: Date, zone: TimeZone = .current, quality: CGFloat = 0.92) -> Data? {
        guard let cgImage = image.cgImage else { return image.jpegData(compressionQuality: quality) }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        let stamp = formatter.string(from: takenAt)
        let offset = zone.secondsFromGMT(for: takenAt)
        let zone = String(format: "%@%02d:%02d", offset >= 0 ? "+" : "-", abs(offset) / 3600, abs(offset) % 3600 / 60)
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: stamp,
                kCGImagePropertyExifDateTimeDigitized: stamp,
                kCGImagePropertyExifOffsetTimeOriginal: zone,
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFDateTime: stamp,
                kCGImagePropertyTIFFMake: "SCOO",
                kCGImagePropertyTIFFSoftware: "SCOO Camera",
            ],
        ]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// When an imported photo was taken, from its own metadata.
    static func takenAt(_ data: Data) -> Date? { taken(data)?.date }

    /// When and in which time zone an imported photo was taken. The EXIF time is the local time where it was taken;
    /// with its offset (OffsetTimeOriginal) it becomes the right moment, and the zone keeps that place's day.
    /// Without an offset it is read as this iPhone's time (zone nil).
    static func taken(_ data: Data) -> (date: Date, zone: TimeZone?)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let original = exif?[kCGImagePropertyExifDateTimeOriginal] as? String
        guard let text = original ?? tiff?[kCGImagePropertyTIFFDateTime] as? String else { return nil }
        // The offset that belongs to the time that was read.
        let offsetText = (original != nil ? exif?[kCGImagePropertyExifOffsetTimeOriginal] : exif?[kCGImagePropertyExifOffsetTime]) as? String
        return parse(text, offset: offsetText)
    }

    /// "2026:01:01 00:30:00" with "+09:00" → that moment, and a +9 zone.
    static func parse(_ text: String, offset: String?) -> (date: Date, zone: TimeZone?)? {
        let zone = offset.flatMap(Self.zone(fromOffset:))
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone ?? .current
        guard let date = formatter.date(from: text.trimmingCharacters(in: .whitespaces)) else { return nil }
        return (date, zone)
    }

    /// "+09:00", "-03:30" → a fixed zone; anything else → nil.
    static func zone(fromOffset text: String) -> TimeZone? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let sign = trimmed.first, sign == "+" || sign == "-" else { return nil }
        let parts = trimmed.dropFirst().split(separator: ":")
        guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]),
              (0...14).contains(hours), (0..<60).contains(minutes) else { return nil }
        let seconds = (hours * 3600 + minutes * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: seconds)
    }
}

enum PhotoLibraryWriter {
    /// Adding to Photos is not allowed (the user said no, or it is restricted).
    struct NotAllowed: LocalizedError {
        var errorDescription: String? { "사진 앱 저장 권한이 꺼져 있어요. 설정 > SCOO > 사진에서 허용해 주세요. 앱 안의 사진은 그대로 보관돼요." }
    }

    /// `date` and `location` go to the Photos app (not into the file), so the photo lands on the right day and place.
    static func save(_ data: Data, date: Date? = nil, location: PhotoLocation? = nil) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NotAllowed()
        }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
            if let date { request.creationDate = date }
            if let location { request.location = CLLocation(latitude: location.latitude, longitude: location.longitude) }
        }
    }

    static func saveVideo(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NotAllowed()
        }
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = false
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: options)
        }
    }
}
