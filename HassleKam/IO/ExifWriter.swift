//
//  ExifWriter.swift
//  HassleKam iOS
//
//  用 ImageIO 写 JPEG，并保留真实的 ISO / 快门 / 光圈 / 焦距 / 镜头 / 机身信息。
//  这样导出的照片在 iOS「照片」、Lightroom、Phocus 里都能看到拍摄参数。
//

import UIKit
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

enum ExifWriter {

    @discardableResult
    static func writeJPEG(_ image: UIImage,
                          exif: PhotoExifInfo,
                          quality: CGFloat = 0.94,
                          to url: URL) -> Bool {
        guard let cgImage = image.cgImage else { return false }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL,
                                                               UTType.jpeg.identifier as CFString,
                                                               1, nil) else {
            return false
        }

        var properties: [CFString: Any] = [:]
        properties[kCGImageDestinationLossyCompressionQuality] = quality
        properties[kCGImagePropertyExifDictionary] = exifDictionary(exif)
        properties[kCGImagePropertyTIFFDictionary] = tiffDictionary(exif)

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }

    private static func exifDictionary(_ exif: PhotoExifInfo) -> [CFString: Any] {
        var dict: [CFString: Any] = [:]

        if exif.iso > 0 {
            dict[kCGImagePropertyExifISOSpeedRatings] = [exif.iso]
        }
        if let seconds = shutterSeconds(from: exif.shutterText) {
            dict[kCGImagePropertyExifExposureTime] = seconds
        }
        if exif.aperture > 0 {
            dict[kCGImagePropertyExifFNumber] = exif.aperture
        }
        if exif.focalLengthMM > 0 {
            dict[kCGImagePropertyExifFocalLength] = exif.focalLengthMM
            dict[kCGImagePropertyExifFocalLenIn35mmFilm] = Int(exif.focalLengthMM.rounded())
        }
        dict[kCGImagePropertyExifLensModel] = exif.lensName
        dict[kCGImagePropertyExifDateTimeOriginal] = exifDateString()
        dict[kCGImagePropertyExifDateTimeDigitized] = exifDateString()
        dict[kCGImagePropertyExifUserComment] = "\(exif.cameraBody) · \(exif.deviceName)"
        dict[kCGImagePropertyExifColorSpace] = 1
        return dict
    }

    private static func tiffDictionary(_ exif: PhotoExifInfo) -> [CFString: Any] {
        [
            kCGImagePropertyTIFFMake: "Hassle Kam",
            kCGImagePropertyTIFFModel: exif.deviceName,
            kCGImagePropertyTIFFSoftware: "Hassle Kam iOS",
            kCGImagePropertyTIFFDateTime: exifDateString()
        ]
    }

    private static func exifDateString() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.string(from: Date())
    }

    /// "1/125s" → 0.008
    private static func shutterSeconds(from text: String) -> Double? {
        if text.contains("/") {
            let parts = text.replacingOccurrences(of: "s", with: "").split(separator: "/")
            if parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]), b != 0 {
                return a / b
            }
        }
        let trimmed = text.replacingOccurrences(of: "s", with: "")
        return Double(trimmed)
    }
}
