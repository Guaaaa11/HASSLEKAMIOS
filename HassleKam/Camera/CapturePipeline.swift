//
//  CapturePipeline.swift
//  HassleKam iOS
//
//  拍后处理：多帧融合 → 画幅裁剪 → 降采样 → 调色 → 相框。
//  与 Android 的 HDR/MultiFrame/LunaNight 出片链对应，但实现完全不同（无 Bayer 域）。
//

import UIKit
import CoreImage

enum CapturePipeline {

    /// JPEG 帧数组（HDR 时按 [-2EV, 0EV, +2EV] 顺序）
    static func process(frames: [Data],
                        request: CaptureRequest,
                        exif: PhotoExifInfo) -> UIImage? {
        var images: [CIImage] = []
        for data in frames {
            if let image = CIImage(data: data, options: [CIImageOption.applyOrientationProperty: true]) {
                images.append(image)
            }
        }
        guard let first = images.first else { return nil }

        // 包围帧尺寸可能差一两个像素，统一到第一帧范围
        let reference = first.extent
        images = images.map { $0.extent.size == reference.size ? $0 : $0.cropped(to: reference) }

        var image = images.count >= 2 ? HDRFusion.merge(frames: images) : first

        // 画幅
        image = LookRenderer.crop(image, toAspect: request.ratio.aspect)

        // 控制体积：长边 3200（XPAN 宽幅时短边仍够用）
        image = LookRenderer.resize(image, longEdge: 3200)

        // 手动模式下的 EV 由机身无法施加，改在后期补
        let ev: Float = request.manual ? request.ev : 0
        image = LookRenderer.apply(request.look, to: image, ev: ev)

        guard let rendered = LookRenderer.makeUIImage(from: image) else { return nil }
        return FrameRenderer.render(rendered, style: request.frame, exif: exif)
    }

    /// 只做调色预览（低分辨率），给色板/滤镜条使用
    static func preview(from image: CIImage, look: Look, ratio: FrameRatio, longEdge: CGFloat = 520) -> UIImage? {
        var out = LookRenderer.crop(image, toAspect: ratio.aspect)
        out = LookRenderer.resize(out, longEdge: longEdge)
        out = LookRenderer.apply(look, to: out)
        return LookRenderer.makeUIImage(from: out)
    }
}
