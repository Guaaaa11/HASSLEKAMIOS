//
//  HDRFusion.swift
//  HassleKam iOS
//
//  多帧 HDR 融合（iOS 版实现，与 Android 的 NormalHdrPlus 不等价）。
//
//  Android 版在 Camera2 上拿 16-bit Bayer 做 4 级金字塔配准 + DCT-II Wiener merge，
//  iOS 拿不到 Bayer 域，只能走 AVCapturePhotoOutput 的 ±EV 包围（JPEG/DNG），
//  在亮度域做「暗部取亮帧、高光取暗帧」的遮罩融合。
//  效果接近手机 HDR，但不会有 AGC 那种逐像素配准的锐度。
//

import CoreImage
import CoreImage.CIFilterBuiltins

enum HDRFusion {

    /// frames 顺序必须与包围偏置一致：[-2EV, 0EV, +2EV]
    static func merge(frames: [CIImage]) -> CIImage {
        guard frames.count >= 2 else { return frames.first ?? CIImage.empty() }
        let base = frames.count == 3 ? frames[1] : frames[0]
        var result = base

        // 亮帧（+EV）压回中间调 → 只补暗部
        if let bright = frames.last, frames.count >= 3 {
            let pulled = exposure(bright, ev: -2)
            let mask = luminanceMask(from: base,
                                     points: [CGPoint(x: 0, y: 1),
                                              CGPoint(x: 0.22, y: 0.92),
                                              CGPoint(x: 0.45, y: 0.45),
                                              CGPoint(x: 0.70, y: 0.10),
                                              CGPoint(x: 1, y: 0)])
            result = blend(foreground: pulled, background: result, mask: mask, strength: 0.82)
        }

        // 暗帧（−EV）拉回中间调 → 只补高光
        if let dark = frames.first, frames.count >= 3 {
            let pushed = exposure(dark, ev: 2)
            let mask = luminanceMask(from: base,
                                     points: [CGPoint(x: 0, y: 0),
                                              CGPoint(x: 0.50, y: 0.04),
                                              CGPoint(x: 0.72, y: 0.36),
                                              CGPoint(x: 0.88, y: 0.86),
                                              CGPoint(x: 1, y: 1)])
            result = blend(foreground: pushed, background: result, mask: mask, strength: 0.88)
        }

        return result
    }

    // MARK: 工具

    private static func exposure(_ image: CIImage, ev: Float) -> CIImage {
        let f = CIFilter.exposureAdjust()
        f.inputImage = image
        f.ev = ev
        return f.outputImage ?? image
    }

    private static func luminanceMask(from image: CIImage, points: [CGPoint]) -> CIImage {
        let gray = CIFilter.colorMatrix()
        gray.inputImage = image
        gray.rVector = CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0)
        gray.gVector = CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0)
        gray.bVector = CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0)
        gray.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        gray.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        guard let luma = gray.outputImage else { return image }

        guard points.count == 5 else { return luma }
        let curve = CIFilter.toneCurve()
        curve.inputImage = luma
        curve.point0 = points[0]
        curve.point1 = points[1]
        curve.point2 = points[2]
        curve.point3 = points[3]
        curve.point4 = points[4]
        return curve.outputImage ?? luma
    }

    private static func blend(foreground: CIImage, background: CIImage, mask: CIImage, strength: Double) -> CIImage {
        let filter = CIFilter.blendWithMask()
        filter.inputImage = foreground
        filter.backgroundImage = background
        filter.maskImage = mask.cropped(to: background.extent)
        guard let merged = filter.outputImage else { return foreground }
        return LookRenderer.mix(merged, over: background, amount: strength)
    }
}
