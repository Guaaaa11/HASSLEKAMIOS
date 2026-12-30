//
//  CaptureStore.swift
//  HassleKam iOS
//
//  出片落盘：写入 App 沙盒 Documents/Captures，同时尽力加入系统「照片」。
//  图库读的就是这个目录（不依赖 PhotoKit 读取权限，避免重复授权）。
//

import UIKit
import Photos
import ImageIO

struct CaptureItem: Identifiable, Equatable {
    let id: String          // 文件名
    let url: URL
    let dngURL: URL?
    let date: Date
    let thumbnail: UIImage

    static func == (lhs: CaptureItem, rhs: CaptureItem) -> Bool { lhs.id == rhs.id }
}

final class CaptureStore {

    static let shared = CaptureStore()

    private let fileManager = FileManager.default
    private let thumbnailCache = NSCache<NSURL, UIImage>()
    private let ioQueue = DispatchQueue(label: "com.hasslekan.store", qos: .userInitiated)

    let directory: URL

    private init() {
        let base = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("Captures", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    // MARK: 保存

    func save(image: UIImage, dng: Data?, exif: PhotoExifInfo) -> CapturedResult? {
        let now = Date()
        let stamp = Self.fileStamp(now)
        let jpegURL = directory.appendingPathComponent("HassleKam_\(stamp).jpg")

        guard ExifWriter.writeJPEG(image, exif: exif, to: jpegURL) else { return nil }

        var dngURL: URL?
        if let dng, !dng.isEmpty {
            let url = directory.appendingPathComponent("HassleKam_\(stamp).dng")
            do {
                try dng.write(to: url, options: .atomic)
                dngURL = url
            } catch {
                print("DNG 写入失败: \(error)")
            }
        }

        addToPhotoLibrary(jpegURL)

        let thumb = image.preparingThumbnail(of: CGSize(width: 320, height: 320)) ?? image
        return CapturedResult(id: UUID(),
                              thumbnail: thumb,
                              jpegURL: jpegURL,
                              dngURL: dngURL,
                              exif: exif,
                              createdAt: now)
    }

    // MARK: 读取

    func items() -> [CaptureItem] {
        let urls = (try? fileManager.contentsOfDirectory(at: directory,
                                                        includingPropertiesForKeys: [.creationDateKey],
                                                        options: [.skipsHiddenFiles])) ?? []
        let jpegs = urls.filter { $0.pathExtension.lowercased() == "jpg" }
        var result: [CaptureItem] = []
        result.reserveCapacity(jpegs.count)

        for url in jpegs {
            let values = try? url.resourceValues(forKeys: [.creationDateKey])
            let date = values?.creationDate ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
            let dng = url.deletingPathExtension().appendingPathExtension("dng")
            let thumb = thumbnail(for: url) ?? UIImage()
            result.append(CaptureItem(id: url.lastPathComponent,
                                      url: url,
                                      dngURL: fileManager.fileExists(atPath: dng.path) ? dng : nil,
                                      date: date,
                                      thumbnail: thumb))
        }
        return result.sorted { $0.date > $1.date }
    }

    func thumbnail(for url: URL, maxPixel: CGFloat = 420) -> UIImage? {
        if let cached = thumbnailCache.object(forKey: url as NSURL) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        thumbnailCache.setObject(image, forKey: url as NSURL)
        return image
    }

    func delete(_ item: CaptureItem) {
        try? fileManager.removeItem(at: item.url)
        if let dng = item.dngURL { try? fileManager.removeItem(at: dng) }
        thumbnailCache.removeObject(forKey: item.url as NSURL)
    }

    var count: Int {
        (try? fileManager.contentsOfDirectory(atPath: directory.path))?
            .filter { $0.lowercased().hasSuffix(".jpg") }.count ?? 0
    }

    var storageBytes: Int64 {
        let urls = (try? fileManager.contentsOfDirectory(at: directory,
                                                        includingPropertiesForKeys: [.fileSizeKey],
                                                        options: [.skipsHiddenFiles])) ?? []
        return urls.reduce(0) { partial, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return partial + Int64(size)
        }
    }

    // MARK: 系统照片

    private func addToPhotoLibrary(_ url: URL) {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            performAdd(url)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] newStatus in
                guard newStatus == .authorized || newStatus == .limited else { return }
                self?.performAdd(url)
            }
        default:
            break
        }
    }

    private func performAdd(_ url: URL) {
        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: url, options: nil)
        }, completionHandler: { success, error in
            if let error {
                print("加入系统照片失败: \(error)")
            } else if success {
                print("已加入系统照片: \(url.lastPathComponent)")
            }
        })
    }

    // MARK: 工具

    private static func fileStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return formatter.string(from: date)
    }
}
