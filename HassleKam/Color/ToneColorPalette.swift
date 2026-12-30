//
//  ToneColorPalette.swift
//  HassleKam iOS
//
//  X2D II 的 Tone × Color 点阵色板：7 行色调 × 9 列色彩。
//  Android 版是一整块可上滑的宽色板，这里用同一套坐标逻辑生成 63 个独立 Look，
//  便于点阵预览、拖动选择与「锁定防误触」。
//

import Foundation
import CoreGraphics

enum ToneColorPalette {

    static let rowCount = 7
    static let colCount = 9

    static let rowNames: [String] = ["−3", "−2", "−1", "0", "+1", "+2", "+3"]
    static let rowHints: [String] = ["柔和抬影", "轻抬影", "略柔", "标准", "略硬", "硬朗", "厚重黑位"]

    static let colNames: [String] = ["冷青", "冷蓝", "冷灰", "中冷", "自然", "中暖", "暖沙", "暖金", "夕照"]

    /// 63 个点阵 Look，索引 = row * colCount + col
    static let looks: [Look] = {
        var result: [Look] = []
        result.reserveCapacity(rowCount * colCount)
        for row in 0..<rowCount {
            for col in 0..<colCount {
                result.append(makeLook(row: row, col: col))
            }
        }
        return result
    }()

    static func look(row: Int, col: Int) -> Look {
        let r = min(max(row, 0), rowCount - 1)
        let c = min(max(col, 0), colCount - 1)
        return looks[r * colCount + c]
    }

    /// 默认停在正中的「标准 × 自然」
    static let defaultLook: Look = look(row: 3, col: 4)

    private static func makeLook(row: Int, col: Int) -> Look {
        let toneAmount = 0.90 + 0.05 * Double(row)          // 0.90 → 1.20
        let lift = max(0.0, 0.055 - 0.011 * Double(row))     // 0.055 → 0.0
        let warmth = (Double(col) - 4.0) / 4.0               // -1 → +1

        // 色彩矩阵：暖时抬红压蓝，冷时相反；绿通道做极小的中间调平衡
        let rGain = 1.0 + 0.050 * warmth
        let gGain = 1.0 + 0.006 * (1.0 - abs(warmth))
        let bGain = 1.0 - 0.060 * warmth
        let matrix: [Double] = [
            rGain, 0.008, -0.020 * warmth,
            -0.006, gGain, -0.006,
            0.010 * warmth, 0.012, bGain
        ]

        let saturation = 0.98 + 0.03 * Double(col) / 4.0

        let spec = LookSpec(
            tone: LookLibrary.sCurve(toneAmount, lift: lift),
            matrix: matrix,
            saturation: saturation,
            contrast: 0.98 + 0.01 * Double(row),
            brightness: 0,
            halation: 0,
            grain: 0.03,
            temperatureShift: warmth * 520,
            lift: lift
        )

        let name = "\(colNames[col]) \(rowNames[row])"
        return Look(id: "palette.\(row).\(col)", name: name, group: .hasselblad, spec: spec, cube: nil)
    }
}
