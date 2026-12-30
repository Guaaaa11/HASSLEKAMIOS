//
//  CameraModel.swift
//  HassleKam iOS
//
//  机身、画幅、镜头、调色、相框、拍摄请求等核心数据模型。
//  与 Android 版（Hassle Kam / XPAN-MODE）的用户可见概念一一对应。
//

import Foundation
import CoreGraphics
import AVFoundation

// MARK: - 机身

enum CameraBody: String, CaseIterable, Identifiable {
    case xpan
    case x2d

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .xpan: return "XPAN"
        case .x2d:  return "X2D II"
        }
    }

    var specLine: String {
        switch self {
        case .xpan: return "65:24  ·  XPan Classic"
        case .x2d:  return "4:3 / 16:9  ·  X2D II"
        }
    }

    /// 机身支持的画幅（切换机身时自动收敛）
    var ratios: [FrameRatio] {
        switch self {
        case .xpan: return [.xpan]
        case .x2d:  return [.fourThree, .sixteenNine]
        }
    }

    var defaultRatio: FrameRatio { ratios[0] }

    /// 机身主色（UI 强调色）
    var accentHex: String {
        switch self {
        case .xpan: return "#C8A464"
        case .x2d:  return "#8FA9B8"
        }
    }
}

// MARK: - 画幅

enum FrameRatio: String, CaseIterable, Identifiable {
    case xpan
    case fourThree
    case sixteenNine

    var id: String { rawValue }

    var aspect: CGFloat {
        switch self {
        case .xpan:        return 65.0 / 24.0     // 2.7083
        case .fourThree:   return 4.0 / 3.0
        case .sixteenNine: return 16.0 / 9.0
        }
    }

    var label: String {
        switch self {
        case .xpan:        return "65:24"
        case .fourThree:   return "4:3"
        case .sixteenNine: return "16:9"
        }
    }

    /// 与画幅匹配的机位（XPAN 用宽幅构图提示）
    var compositionHint: String {
        switch self {
        case .xpan:        return "宽幅 · 留白与横向节奏"
        case .fourThree:   return "中画幅 · 稳定三角"
        case .sixteenNine: return "影院 · 中心构图"
        }
    }
}

// MARK: - 镜头

struct LensOption: Identifiable, Equatable {
    let id: String              // AVCaptureDevice.uniqueID
    let displayName: String     // "14mm"
    let focalLengthMM: Double   // 35mm 等效
    let rawFocalLength: Float   // 设备物理焦距
    let minZoom: CGFloat
    let maxZoom: CGFloat
    let isVirtual: Bool
}

// MARK: - 手动参数

struct ManualState: Equatable {
    var enabled: Bool = false
    /// 感光度，0 表示自动
    var iso: Float = 0
    /// 快门秒数，0 表示自动
    var shutterSeconds: Double = 0
    /// 曝光补偿（-2 ... +2），与机身 EV 标尺联动
    var ev: Float = 0
    /// 色温 K，0 表示自动
    var kelvin: Float = 0
    /// 对焦位置 0...1，-1 表示自动
    var focusPosition: Float = -1

    var isIsoManual: Bool { iso > 0 }
    var isShutterManual: Bool { shutterSeconds > 0 }
    var isWbManual: Bool { kelvin > 0 }
    var isFocusManual: Bool { focusPosition >= 0 }

    static let `default` = ManualState()
}

// MARK: - 调色

struct CurvePoint: Equatable {
    var x: CGFloat
    var y: CGFloat
    init(_ x: CGFloat, _ y: CGFloat) { self.x = x; self.y = y }
}

/// 一套「色调」描述。所有字段都会翻译成 Core Image 滤镜链。
struct LookSpec: Equatable {
    /// 五点曲线（必须是递增 x）
    var tone: [CurvePoint]
    /// 3×3 颜色矩阵，行主序：R' = m0*R + m1*G + m2*B ...
    var matrix: [Double]
    var saturation: Double
    var contrast: Double
    var brightness: Double
    /// 高光光晕强度（0 = 关闭），CineStill / Vision3 类夜景胶片靠它
    var halation: Double
    /// 颗粒强度 0...1
    var grain: Double
    /// 色温偏移，正值偏暖（K）
    var temperatureShift: Double
    /// 淡入黑位（抬影）0...1，胶片褪色感
    var lift: Double

    static let identity = LookSpec(
        tone: [CurvePoint(0, 0), CurvePoint(0.25, 0.25), CurvePoint(0.5, 0.5), CurvePoint(0.75, 0.75), CurvePoint(1, 1)],
        matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1],
        saturation: 1,
        contrast: 1,
        brightness: 0,
        halation: 0,
        grain: 0,
        temperatureShift: 0,
        lift: 0
    )
}

enum LookGroup: String, CaseIterable, Identifiable {
    case hasselblad
    case kodak
    case fuji
    case cinema
    case mono
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hasselblad: return "哈苏"
        case .kodak:      return "柯达"
        case .fuji:       return "富士"
        case .cinema:     return "电影"
        case .mono:       return "黑白"
        case .custom:     return "自定义"
        }
    }
}

struct Look: Identifiable, Equatable {
    let id: String
    let name: String
    let group: LookGroup
    let spec: LookSpec
    /// 若来自导入的 .cube，则带上 LUT 引用
    var cube: CubeLUT?

    static func == (lhs: Look, rhs: Look) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.spec == rhs.spec
    }
}

// MARK: - 相框

enum FrameStyle: String, CaseIterable, Identifiable {
    case none
    case xpanBlack
    case xpanWhite
    case hasselbladSlate
    case filmStrip
    case galleryMat
    case minimal
    case dateStamp
    case exifBlock
    case signature

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none:             return "无框"
        case .xpanBlack:        return "XPAN 黑框"
        case .xpanWhite:        return "XPAN 白框"
        case .hasselbladSlate:  return "哈苏灰板"
        case .filmStrip:        return "胶片齿孔"
        case .galleryMat:       return "展陈卡纸"
        case .minimal:          return "极简细线"
        case .dateStamp:        return "日期印章"
        case .exifBlock:        return "参数块"
        case .signature:        return "签名水印"
        }
    }
}

// MARK: - 拍摄请求

struct CaptureRequest {
    var body: CameraBody
    var ratio: FrameRatio
    var look: Look
    var frame: FrameStyle
    var hdr: Bool
    var raw: Bool
    var ev: Float
    /// 是否处于手动模式（决定 EV 由机身施加还是后期施加）
    var manual: Bool
    var gridEnabled: Bool

    static let `default` = CaptureRequest(
        body: .x2d,
        ratio: .fourThree,
        look: LookLibrary.standard,
        frame: .none,
        hdr: false,
        raw: false,
        ev: 0,
        manual: false,
        gridEnabled: true
    )
}

// MARK: - EXIF 摘要（用于相框与写入）

struct PhotoExifInfo: Equatable {
    var cameraBody: String
    var deviceName: String
    var lensName: String
    var focalLengthMM: Double
    var aperture: Double
    var shutterText: String
    var iso: Int
    var dateText: String

    static let empty = PhotoExifInfo(
        cameraBody: "Hassle Kam",
        deviceName: "iPhone",
        lensName: "—",
        focalLengthMM: 0,
        aperture: 0,
        shutterText: "—",
        iso: 0,
        dateText: ""
    )

    /// 相框第二行
    var line1: String {
        "\(cameraBody)  ·  \(lensName)"
    }

    var line2: String {
        var parts: [String] = []
        if focalLengthMM > 0 { parts.append(String(format: "%.0fmm", focalLengthMM)) }
        if aperture > 0 { parts.append(String(format: "f/%.1f", aperture)) }
        parts.append(shutterText)
        if iso > 0 { parts.append("ISO \(iso)") }
        return parts.joined(separator: "  ")
    }

    var line3: String { dateText }

    var signatureLine: String {
        "\(cameraBody) · \(lensName) · \(shutterText) · ISO \(iso)"
    }
}
