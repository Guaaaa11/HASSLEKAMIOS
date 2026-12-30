//
//  FrameRenderer.swift
//  HassleKam iOS
//
//  10 款相框 / 水印，全部本地 Core Graphics 绘制，不依赖第三方素材。
//  文字内容来自 PhotoExifInfo（机身、镜头、焦距、光圈、快门、ISO、日期）。
//

import UIKit

enum FrameRenderer {

    static func render(_ image: UIImage, style: FrameStyle, exif: PhotoExifInfo) -> UIImage {
        guard style != .none else { return image }
        switch style {
        case .none:            return image
        case .dateStamp:       return drawDateStamp(image, exif)
        case .signature:       return drawSignature(image, exif)
        case .xpanBlack:       return drawBordered(image, exif, style: style)
        case .xpanWhite:       return drawBordered(image, exif, style: style)
        case .hasselbladSlate: return drawBordered(image, exif, style: style)
        case .galleryMat:      return drawBordered(image, exif, style: style)
        case .exifBlock:       return drawBordered(image, exif, style: style)
        case .minimal:         return drawBordered(image, exif, style: style)
        case .filmStrip:       return drawFilmStrip(image, exif)
        }
    }

    // MARK: - 配置

    private struct StyleConfig {
        var background: UIColor
        var textColor: UIColor
        var marginRatio: CGFloat
        var bottomExtra: CGFloat      // 相对宽度的额外底边
        var titleSize: CGFloat
        var monoSize: CGFloat
        var hairline: Bool
        var alignRight: Bool
    }

    private static func config(for style: FrameStyle) -> StyleConfig {
        switch style {
        case .xpanBlack:
            return StyleConfig(background: UIColor(white: 0.04, alpha: 1),
                               textColor: UIColor(white: 0.95, alpha: 1),
                               marginRatio: 0.028, bottomExtra: 0.075,
                               titleSize: 0.0130, monoSize: 0.0100,
                               hairline: false, alignRight: true)
        case .xpanWhite:
            return StyleConfig(background: UIColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1),
                               textColor: UIColor(white: 0.12, alpha: 1),
                               marginRatio: 0.028, bottomExtra: 0.075,
                               titleSize: 0.0130, monoSize: 0.0100,
                               hairline: false, alignRight: true)
        case .hasselbladSlate:
            return StyleConfig(background: UIColor(red: 0.913, green: 0.898, blue: 0.869, alpha: 1),
                               textColor: UIColor(red: 0.22, green: 0.22, blue: 0.215, alpha: 1),
                               marginRatio: 0.040, bottomExtra: 0.090,
                               titleSize: 0.0135, monoSize: 0.0098,
                               hairline: true, alignRight: false)
        case .galleryMat:
            return StyleConfig(background: UIColor(red: 0.937, green: 0.918, blue: 0.882, alpha: 1),
                               textColor: UIColor(red: 0.25, green: 0.24, blue: 0.22, alpha: 1),
                               marginRatio: 0.070, bottomExtra: 0.070,
                               titleSize: 0.0120, monoSize: 0.0092,
                               hairline: true, alignRight: false)
        case .exifBlock:
            return StyleConfig(background: UIColor(white: 0.062, alpha: 1),
                               textColor: UIColor(white: 0.88, alpha: 1),
                               marginRatio: 0.022, bottomExtra: 0.085,
                               titleSize: 0.0120, monoSize: 0.0095,
                               hairline: false, alignRight: false)
        case .minimal:
            return StyleConfig(background: UIColor(white: 0.08, alpha: 1),
                               textColor: UIColor(white: 0.82, alpha: 1),
                               marginRatio: 0.014, bottomExtra: 0.040,
                               titleSize: 0.0105, monoSize: 0.0088,
                               hairline: false, alignRight: true)
        default:
            return StyleConfig(background: .black, textColor: .white,
                               marginRatio: 0.03, bottomExtra: 0.06,
                               titleSize: 0.012, monoSize: 0.0095,
                               hairline: false, alignRight: true)
        }
    }

    // MARK: - 带边框的通用版式

    private static func drawBordered(_ image: UIImage, _ exif: PhotoExifInfo, style: FrameStyle) -> UIImage {
        let cfg = config(for: style)
        let w = image.size.width
        let h = image.size.height
        let margin = max(8, (w * cfg.marginRatio).rounded())
        let bottom = max(margin + 12, (w * cfg.bottomExtra).rounded())

        let canvas = CGSize(width: w + margin * 2, height: h + margin + bottom)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        return renderer.image { ctx in
            cfg.background.setFill()
            ctx.cgContext.fill(CGRect(origin: .zero, size: canvas))

            let photoRect = CGRect(x: margin, y: margin, width: w, height: h)
            image.draw(in: photoRect)

            if cfg.hairline {
                // 照片外一圈细线，模拟展陈卡纸的内框
                ctx.cgContext.setStrokeColor(cfg.textColor.withAlphaComponent(0.28).cgColor)
                ctx.cgContext.setLineWidth(max(1, w * 0.0012))
                ctx.cgContext.stroke(photoRect.insetBy(dx: -margin * 0.22, dy: -margin * 0.22))
            }

            let textTop = photoRect.maxY + margin * 0.55
            let textRect = CGRect(x: margin,
                                  y: textTop,
                                  width: w,
                                  height: max(0, canvas.height - textTop - margin * 0.30))
            drawText(exif: exif, in: textRect, cfg: cfg, canvasWidth: w, style: style)
        }
    }

    private static func drawText(exif: PhotoExifInfo,
                                 in rect: CGRect,
                                 cfg: StyleConfig,
                                 canvasWidth: CGFloat,
                                 style: FrameStyle) {
        let titleFont = UIFont.systemFont(ofSize: max(8, canvasWidth * cfg.titleSize), weight: .semibold)
        let monoFont = UIFont.monospacedSystemFont(ofSize: max(7, canvasWidth * cfg.monoSize), weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = cfg.alignRight ? .right : .left
        paragraph.lineBreakMode = .byTruncatingTail

        let title = NSAttributedString(string: "\(exif.cameraBody)  ·  \(exif.lensName)", attributes: [
            .font: titleFont,
            .foregroundColor: cfg.textColor,
            .paragraphStyle: paragraph,
            .kern: canvasWidth * 0.0012
        ])

        let detailText: String
        switch style {
        case .minimal:
            detailText = exif.line2
        case .galleryMat:
            detailText = "\(exif.line2)\n\(exif.line3)"
        case .exifBlock:
            detailText = "\(exif.line2)\n\(exif.line3)"
        default:
            detailText = "\(exif.line2)\n\(exif.line3)"
        }

        let detail = NSAttributedString(string: detailText, attributes: [
            .font: monoFont,
            .foregroundColor: cfg.textColor.withAlphaComponent(0.78),
            .paragraphStyle: paragraph
        ])

        let titleHeight = title.size().height
        title.draw(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: titleHeight + 2))
        detail.draw(in: CGRect(x: rect.minX,
                               y: rect.minY + titleHeight + canvasWidth * 0.006,
                               width: rect.width,
                               height: rect.height - titleHeight))
    }

    // MARK: - 胶片齿孔

    private static func drawFilmStrip(_ image: UIImage, _ exif: PhotoExifInfo) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let band = max(18, (h * 0.085).rounded())
        let canvas = CGSize(width: w, height: h + band * 2)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        return renderer.image { ctx in
            let context = ctx.cgContext
            UIColor(white: 0.09, alpha: 1).setFill()
            ctx.cgContext.fill(CGRect(origin: .zero, size: canvas))

            let photoRect = CGRect(x: 0, y: band, width: w, height: h)
            image.draw(in: photoRect)

            // 上下齿孔
            let holeWidth = max(10, w * 0.028)
            let holeHeight = band * 0.46
            let gap = holeWidth * 0.72
            UIColor(white: 0.96, alpha: 1).setFill()
            var x: CGFloat = gap * 0.5
            while x + holeWidth < w {
                let top = CGRect(x: x, y: (band - holeHeight) / 2, width: holeWidth, height: holeHeight)
                let bottom = CGRect(x: x, y: canvas.height - (band + holeHeight) / 2, width: holeWidth, height: holeHeight)
                UIBezierPath(roundedRect: top, cornerRadius: holeHeight * 0.22).fill()
                UIBezierPath(roundedRect: bottom, cornerRadius: holeHeight * 0.22).fill()
                x += holeWidth + gap
            }

            // 底边参数条
            let monoFont = UIFont.monospacedSystemFont(ofSize: max(9, w * 0.0135), weight: .medium)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: monoFont,
                .foregroundColor: UIColor(red: 0.95, green: 0.72, blue: 0.32, alpha: 1),
                .kern: w * 0.0015
            ]
            let stamp = NSAttributedString(string: "  \(exif.signatureLine)  ·  \(exif.dateText)", attributes: attrs)
            let size = stamp.size()
            stamp.draw(in: CGRect(x: 0,
                                  y: canvas.height - band + (band - size.height) / 2 - band * 0.05,
                                  width: w - band * 0.4,
                                  height: size.height))
            _ = context
        }
    }

    // MARK: - 日期印章（无边框）

    private static func drawDateStamp(_ image: UIImage, _ exif: PhotoExifInfo) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: image.size, format: format).image { ctx in
            image.draw(in: CGRect(origin: .zero, size: image.size))

            let fontSize = max(12, w * 0.022)
            let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold)
            let text = NSAttributedString(string: exif.dateText, attributes: [
                .font: font,
                .foregroundColor: UIColor(red: 0.98, green: 0.56, blue: 0.16, alpha: 0.92),
                .strokeColor: UIColor.black.withAlphaComponent(0.35),
                .strokeWidth: -1.5
            ])
            let size = text.size()
            let padding = w * 0.030
            text.draw(at: CGPoint(x: w - size.width - padding,
                                  y: h - size.height - padding))
            _ = ctx
        }
    }

    // MARK: - 签名水印（无边框）

    private static func drawSignature(_ image: UIImage, _ exif: PhotoExifInfo) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: image.size, format: format).image { ctx in
            image.draw(in: CGRect(origin: .zero, size: image.size))

            let fontSize = max(11, w * 0.016)
            let font = UIFont.italicSystemFont(ofSize: fontSize)
            let text = NSAttributedString(string: "Hassle Kam · \(exif.cameraBody) · \(exif.lensName)", attributes: [
                .font: font,
                .foregroundColor: UIColor.white.withAlphaComponent(0.88),
                .strokeColor: UIColor.black.withAlphaComponent(0.30),
                .strokeWidth: -1.2
            ])
            let size = text.size()
            let padding = w * 0.026
            text.draw(at: CGPoint(x: w - size.width - padding, y: h - size.height - padding))

            // 一条短细线
            ctx.cgContext.setStrokeColor(UIColor.white.withAlphaComponent(0.5).cgColor)
            ctx.cgContext.setLineWidth(max(1, w * 0.0015))
            ctx.cgContext.move(to: CGPoint(x: w - padding, y: h - padding * 0.55))
            ctx.cgContext.addLine(to: CGPoint(x: w - padding - size.width * 0.5, y: h - padding * 0.55))
            ctx.cgContext.strokePath()
        }
    }
}
