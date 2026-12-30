//
//  LookRenderer.swift
//  HassleKam iOS
//
//  把 LookSpec 翻译成 Core Image 滤镜链，并负责裁剪画幅、缩放、出图。
//  链路顺序：曝光补偿 → 色温 → 五点曲线 → 3×3 矩阵 → 饱和/反差 → 光晕 → 颗粒 → .cube
//

import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Metal

enum LookRenderer {

    /// 全局共用一个 CIContext（Metal 优先），避免每帧重建
    static let context: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: [CIContextOption.cacheIntermediates: false])
        }
        return CIContext(options: [CIContextOption.useSoftwareRenderer: false])
    }()

    // MARK: - 主链路

    static func apply(_ look: Look, to input: CIImage, ev: Float = 0) -> CIImage {
        var image = input

        if abs(ev) > 0.01 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = image
            f.ev = ev
            image = f.outputImage ?? image
        }

        let spec = look.spec

        if abs(spec.temperatureShift) > 1 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = image
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: CGFloat(6500 + spec.temperatureShift), y: 0)
            image = f.outputImage ?? image
        }

        if spec.tone.count == 5 {
            let f = CIFilter.toneCurve()
            f.inputImage = image
            f.point0 = CGPoint(x: spec.tone[0].x, y: spec.tone[0].y)
            f.point1 = CGPoint(x: spec.tone[1].x, y: spec.tone[1].y)
            f.point2 = CGPoint(x: spec.tone[2].x, y: spec.tone[2].y)
            f.point3 = CGPoint(x: spec.tone[3].x, y: spec.tone[3].y)
            f.point4 = CGPoint(x: spec.tone[4].x, y: spec.tone[4].y)
            image = f.outputImage ?? image
        }

        if spec.matrix.count == 9 {
            let m = spec.matrix.map { CGFloat($0) }
            let f = CIFilter.colorMatrix()
            f.inputImage = image
            f.rVector = CIVector(x: m[0], y: m[1], z: m[2], w: 0)
            f.gVector = CIVector(x: m[3], y: m[4], z: m[5], w: 0)
            f.bVector = CIVector(x: m[6], y: m[7], z: m[8], w: 0)
            f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            f.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            image = f.outputImage ?? image
        }

        if abs(spec.saturation - 1) > 0.001 || abs(spec.contrast - 1) > 0.001 || abs(spec.brightness) > 0.001 {
            let f = CIFilter.colorControls()
            f.inputImage = image
            f.saturation = Float(spec.saturation)
            f.contrast = Float(spec.contrast)
            f.brightness = Float(spec.brightness)
            image = f.outputImage ?? image
        }

        if spec.halation > 0.01 {
            image = applyHalation(to: image, amount: spec.halation)
        }

        if spec.grain > 0.005 {
            image = applyGrain(to: image, amount: spec.grain)
        }

        if let cube = look.cube {
            image = applyCube(cube, to: image)
        }

        return image
    }

    // MARK: - 光晕（CineStill / Vision3 的高光红晕）

    static func applyHalation(to image: CIImage, amount: Double) -> CIImage {
        let bloom = CIFilter.bloom()
        bloom.inputImage = image
        bloom.radius = Float(6 + 16 * amount)
        bloom.intensity = Float(0.30 + 0.55 * amount)
        guard let halo = bloom.outputImage else { return image }

        // 只保留红橙光晕：把 G / B 压到很低的固定比例
        let tint = CIFilter.colorMatrix()
        tint.inputImage = halo
        tint.rVector = CIVector(x: 1.30, y: 0, z: 0, w: 0)
        tint.gVector = CIVector(x: 0.32, y: 0, z: 0, w: 0)
        tint.bVector = CIVector(x: 0.26, y: 0, z: 0, w: 0)
        tint.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        guard let tinted = tint.outputImage else { return image }

        let screen = CIFilter.screenBlendMode()
        screen.inputImage = tinted
        screen.backgroundImage = image
        guard let screened = screen.outputImage else { return image }

        return mix(screened, over: image, amount: 0.20 + 0.45 * amount)
    }

    // MARK: - 颗粒

    static func applyGrain(to image: CIImage, amount: Double) -> CIImage {
        guard let generator = CIFilter.randomGenerator().outputImage else { return image }
        let extent = image.extent
        let noise = generator
            .cropped(to: extent)
            .transformed(by: CGAffineTransform(scaleX: 1.6, y: 1.6))
            .cropped(to: extent)

        let mono = CIFilter.colorControls()
        mono.inputImage = noise
        mono.saturation = 0
        mono.contrast = 1.35
        mono.brightness = 0.02
        guard let grainLayer = mono.outputImage else { return image }

        let overlay = CIFilter.overlayBlendMode()
        overlay.inputImage = grainLayer
        overlay.backgroundImage = image
        guard let overlaid = overlay.outputImage else { return image }

        return mix(overlaid, over: image, amount: min(0.85, amount * 1.6))
    }

    // MARK: - .cube

    static func applyCube(_ cube: CubeLUT, to image: CIImage) -> CIImage {
        let f = CIFilter.colorCubeWithColorSpace()
        f.inputImage = image
        f.cubeDimension = Float(cube.dimension)
        f.cubeData = cube.data
        f.colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return f.outputImage ?? image
    }

    // MARK: - 混合工具

    /// 用灰底遮罩做 `amount` 强度的混合（0 = 原图，1 = 目标）
    static func mix(_ foreground: CIImage, over background: CIImage, amount: Double) -> CIImage {
        let value = min(max(amount, 0), 1)
        if value <= 0 { return background }
        if value >= 0.999 { return foreground }

        let generator = CIFilter.constantColorGenerator()
        generator.color = CIColor(red: CGFloat(value), green: CGFloat(value), blue: CGFloat(value), alpha: 1)
        guard let mask = generator.outputImage?.cropped(to: background.extent) else { return background }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = foreground
        blend.backgroundImage = background
        blend.maskImage = mask
        return blend.outputImage ?? foreground
    }

    // MARK: - 几何

    /// 居中裁剪到指定画幅（不会拉伸）
    static func crop(_ image: CIImage, toAspect aspect: CGFloat) -> CIImage {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0, aspect > 0 else { return image }
        let current = extent.width / extent.height
        var rect = extent
        if current > aspect {
            // 太宽：左右裁
            let newWidth = extent.height * aspect
            rect = CGRect(x: extent.midX - newWidth / 2, y: extent.minY, width: newWidth, height: extent.height)
        } else if current < aspect {
            let newHeight = extent.width / aspect
            rect = CGRect(x: extent.minX, y: extent.midY - newHeight / 2, width: extent.width, height: newHeight)
        }
        return image.cropped(to: rect.integral)
    }

    /// 等比缩放到指定长边
    static func resize(_ image: CIImage, longEdge: CGFloat) -> CIImage {
        let extent = image.extent
        let longest = max(extent.width, extent.height)
        guard longest > longEdge, longest > 0 else { return image }
        let scale = longEdge / longest
        let f = CIFilter.lanczosScaleTransform()
        f.inputImage = image
        f.scale = Float(scale)
        f.aspectRatio = 1
        guard let out = f.outputImage else { return image }
        return out.cropped(to: CGRect(x: 0, y: 0,
                                      width: (extent.width * scale).rounded(),
                                      height: (extent.height * scale).rounded()))
    }

    // MARK: - 渲染出图

    static func makeUIImage(from image: CIImage, scale: CGFloat = 1) -> UIImage? {
        let extent = image.extent
        guard extent.width > 1, extent.height > 1 else { return nil }
        guard let cg = context.createCGImage(image, from: extent) else { return nil }
        return UIImage(cgImage: cg, scale: scale, orientation: .up)
    }

    static func makeCGImage(from image: CIImage) -> CGImage? {
        context.createCGImage(image, from: image.extent)
    }
}
