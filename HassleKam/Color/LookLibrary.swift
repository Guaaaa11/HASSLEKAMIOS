//
//  LookLibrary.swift
//  HassleKam iOS
//
//  内置色彩库：19 款胶片/机身色彩 + 哈苏 HNCS 基线。
//  每款都由「五点曲线 + 3×3 矩阵 + 饱和/反差 + 光晕 + 颗粒」描述，
//  由 LookRenderer 翻译成 Core Image 链；.cube 是额外叠加层。
//

import Foundation
import CoreGraphics

enum LookLibrary {

    // MARK: 曲线工具

    /// 生成一条以中灰为支点的 S 曲线；`lift` 抬黑位（褪色感）
    static func sCurve(_ amount: Double, lift: Double = 0) -> [CurvePoint] {
        func y(_ x: Double) -> Double {
            let t = (x - 0.5) * amount + 0.5
            let clamped = min(max(t, 0), 1)
            let shoulder = clamped + 0.16 * amount * (clamped - 0.5) * (1 - abs(clamped - 0.5) * 2)
            let v = min(max(shoulder, 0), 1)
            return v * (1 - lift) + lift
        }
        return [
            CurvePoint(0, CGFloat(y(0))),
            CurvePoint(0.25, CGFloat(y(0.25))),
            CurvePoint(0.5, CGFloat(y(0.5))),
            CurvePoint(0.75, CGFloat(y(0.75))),
            CurvePoint(1, CGFloat(y(1)))
        ]
    }

    static func monoMatrix() -> [Double] {
        [0.26, 0.60, 0.14,
         0.26, 0.60, 0.14,
         0.26, 0.60, 0.14]
    }

    private static func make(_ id: String,
                             _ name: String,
                             _ group: LookGroup,
                             _ tone: [CurvePoint],
                             _ matrix: [Double] = [1, 0, 0, 0, 1, 0, 0, 0, 1],
                             sat: Double = 1,
                             contrast: Double = 1,
                             brightness: Double = 0,
                             halation: Double = 0,
                             grain: Double = 0.05,
                             temp: Double = 0,
                             lift: Double = 0) -> Look {
        Look(id: id,
             name: name,
             group: group,
             spec: LookSpec(tone: tone,
                            matrix: matrix,
                            saturation: sat,
                            contrast: contrast,
                            brightness: brightness,
                            halation: halation,
                            grain: grain,
                            temperatureShift: temp,
                            lift: lift),
             cube: nil)
    }

    // MARK: 基线

    /// 哈苏 HNCS 自然色：清雅、肤色准、高光从容
    static let standard: Look = make(
        "hasselblad.hncs", "HNCS 自然", .hasselblad,
        sCurve(1.02, lift: 0.004),
        [1.015, 0.010, -0.025,
         -0.010, 1.020, -0.010,
         -0.005, 0.020, 1.005],
        sat: 1.02, contrast: 1.0, grain: 0.03, temp: 40
    )

    // MARK: 19 款

    static let filmLooks: [Look] = [

        // 哈苏
        make("xpan.faded", "XPAN 褪色", .hasselblad,
             sCurve(1.04, lift: 0.055),
             [1.02, 0.012, -0.030,
              -0.008, 1.005, 0.004,
              0.006, 0.018, 1.000],
             sat: 0.86, contrast: 1.04, halation: 0.18, grain: 0.10, temp: -260, lift: 0.05),

        make("xpan.slate", "X2D 岩板", .hasselblad,
             sCurve(1.10, lift: 0.012),
             [1.030, 0.000, -0.030,
              -0.012, 1.020, -0.008,
              -0.010, 0.010, 1.020],
             sat: 0.98, contrast: 1.08, grain: 0.04, temp: -80),

        // 柯达
        make("kodak.portra400", "Portra 400", .kodak,
             sCurve(1.02, lift: 0.028),
             [1.045, 0.020, -0.055,
              -0.012, 1.020, -0.005,
              0.000, 0.018, 1.010],
             sat: 0.97, contrast: 1.02, grain: 0.13, temp: 180),

        make("kodak.portra800", "Portra 800", .kodak,
             sCurve(0.98, lift: 0.042),
             [1.050, 0.024, -0.060,
              -0.010, 1.016, 0.000,
              0.004, 0.020, 1.004],
             sat: 0.93, contrast: 1.00, grain: 0.19, temp: 260, lift: 0.03),

        make("kodak.ektar100", "Ektar 100", .kodak,
             sCurve(1.14, lift: 0.0),
             [1.060, -0.020, -0.020,
              -0.020, 1.010, 0.010,
              -0.005, 0.005, 1.060],
             sat: 1.20, contrast: 1.12, grain: 0.05, temp: 70),

        make("kodak.gold200", "Gold 200", .kodak,
             sCurve(1.03, lift: 0.030),
             [1.070, 0.030, -0.070,
              -0.005, 1.020, -0.005,
              0.000, 0.020, 1.000],
             sat: 1.08, contrast: 1.02, grain: 0.11, temp: 400, lift: 0.02),

        make("kodak.kodachrome64", "Kodachrome 64", .kodak,
             sCurve(1.20, lift: 0.008),
             [1.080, -0.010, -0.050,
              -0.020, 1.040, -0.010,
              -0.010, 0.010, 1.060],
             sat: 1.10, contrast: 1.22, grain: 0.06, temp: 120),

        // 富士
        make("fuji.velvia50", "Velvia 50", .fuji,
             sCurve(1.22, lift: 0.0),
             [1.070, -0.010, -0.040,
              -0.010, 1.080, -0.050,
              -0.020, 0.000, 1.090],
             sat: 1.34, contrast: 1.20, grain: 0.03, temp: -40),

        make("fuji.provia100f", "Provia 100F", .fuji,
             sCurve(1.08, lift: 0.006),
             [1.030, 0.000, -0.020,
              -0.008, 1.020, -0.005,
              -0.005, 0.010, 1.020],
             sat: 1.12, contrast: 1.08, grain: 0.04, temp: -30),

        make("fuji.astia100f", "Astia 100F", .fuji,
             sCurve(1.02, lift: 0.014),
             [1.035, 0.012, -0.040,
              -0.008, 1.025, -0.005,
              0.000, 0.015, 1.015],
             sat: 1.02, contrast: 1.02, grain: 0.06, temp: 90),

        make("fuji.classicchrome", "Classic Chrome", .fuji,
             sCurve(1.06, lift: 0.032),
             [0.980, 0.015, 0.010,
              -0.010, 1.000, 0.008,
              0.010, 0.020, 1.030],
             sat: 0.82, contrast: 1.05, grain: 0.08, temp: -220, lift: 0.03),

        make("fuji.superia400", "Superia 400", .fuji,
             sCurve(1.05, lift: 0.035),
             [1.030, 0.010, -0.045,
              -0.020, 1.040, 0.000,
              0.010, 0.030, 1.010],
             sat: 1.10, contrast: 1.04, grain: 0.18, temp: -110, lift: 0.02),

        // 电影
        make("cine.cinestill800t", "CineStill 800T", .cinema,
             sCurve(1.04, lift: 0.046),
             [0.980, 0.020, 0.040,
              -0.010, 1.000, 0.010,
              0.020, 0.005, 1.060],
             sat: 0.95, contrast: 1.05, halation: 0.85, grain: 0.15, temp: -900, lift: 0.04),

        make("cine.vision3_250d", "Vision3 250D", .cinema,
             sCurve(1.02, lift: 0.024),
             [1.030, 0.010, -0.035,
              -0.010, 1.015, -0.005,
              0.000, 0.015, 1.020],
             sat: 1.02, contrast: 1.02, halation: 0.38, grain: 0.09, temp: 90),

        make("cine.eterna500t", "Eterna 500T", .cinema,
             sCurve(0.90, lift: 0.062),
             [1.000, 0.010, 0.010,
              -0.010, 1.000, 0.000,
              0.010, 0.010, 1.030],
             sat: 0.84, contrast: 0.96, halation: 0.30, grain: 0.12, temp: -520, lift: 0.05),

        make("cine.teal_orange", "青橙院线", .cinema,
             sCurve(1.16, lift: 0.020),
             [1.040, 0.000, -0.030,
              -0.020, 1.030, -0.010,
              0.020, 0.010, 1.060],
             sat: 1.06, contrast: 1.12, halation: 0.14, grain: 0.06, temp: -60),

        // 黑白
        make("mono.acros100", "Acros 100", .mono,
             sCurve(1.16, lift: 0.010),
             monoMatrix(),
             sat: 1.0, contrast: 1.14, grain: 0.05, temp: 0),

        make("mono.trix400", "Tri-X 400", .mono,
             sCurve(1.26, lift: 0.018),
             monoMatrix(),
             sat: 1.0, contrast: 1.24, grain: 0.26),

        make("mono.hp5", "HP5 Plus", .mono,
             sCurve(1.10, lift: 0.038),
             monoMatrix(),
             sat: 1.0, contrast: 1.10, grain: 0.21, temp: 0),
    ]

    /// 全部（基线在前）
    static var all: [Look] { [standard] + filmLooks }

    static func look(named name: String) -> Look? {
        all.first { $0.name == name || $0.id == name }
    }
}
