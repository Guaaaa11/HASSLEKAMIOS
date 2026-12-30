//
//  CubeLUT.swift
//  HassleKam iOS
//
//  .cube 3D LUT 解析。与 Android 版的「导入 .cube，GPU 预览」对齐：
//  这里把整张 LUT 解析成 Core Image 可直接使用的 cube data（float32、RGBA 预乘）。
//

import Foundation

struct CubeLUT: Equatable {
    let title: String
    let dimension: Int
    /// 预乘 RGBA float32，索引顺序 index = (b * n + g) * n + r
    let data: Data

    enum LUTError: LocalizedError {
        case unreadable
        case notA3DLUT
        case badDimension
        case badValueCount(found: Int, expected: Int)
        case badDomain

        var errorDescription: String? {
            switch self {
            case .unreadable:            return "文件无法读取"
            case .notA3DLUT:             return "这是 1D LUT，当前只支持 3D LUT（LUT_3D_SIZE）"
            case .badDimension:          return "LUT 尺寸非法（支持 2–64）"
            case .badValueCount(let f, let e): return "LUT 数据行数不对：需要 \(e) 行，实际 \(f) 行"
            case .badDomain:             return "DOMAIN_MIN / DOMAIN_MAX 非 0–1 范围，暂不支持"
            }
        }
    }

    // MARK: 解析

    static func load(from url: URL) throws -> CubeLUT {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw LUTError.unreadable
        }
        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        return try parse(text: text, fallbackTitle: fallbackTitle)
    }

    static func parse(text: String, fallbackTitle: String) throws -> CubeLUT {
        var title = fallbackTitle
        var dimension = 0
        var domainMin = SIMD3<Double>(0, 0, 0)
        var domainMax = SIMD3<Double>(1, 1, 1)
        var has3D = false
        var rgbValues: [SIMD3<Double>] = []

        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
        for rawLine in lines {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            let upper = line.uppercased()
            if upper.hasPrefix("TITLE") {
                let value = String(line.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
                if !value.isEmpty { title = value }
                continue
            }
            if upper.hasPrefix("LUT_3D_SIZE") {
                let value = String(line.dropFirst("LUT_3D_SIZE".count))
                    .trimmingCharacters(in: .whitespaces)
                guard let n = Int(value) else { throw LUTError.badDimension }
                dimension = n
                has3D = true
                continue
            }
            if upper.hasPrefix("LUT_1D_SIZE") {
                throw LUTError.notA3DLUT
            }
            if upper.hasPrefix("DOMAIN_MIN") {
                let parts = numericParts(line, dropFirst: "DOMAIN_MIN".count)
                if parts.count == 3 { domainMin = SIMD3(parts[0], parts[1], parts[2]) }
                continue
            }
            if upper.hasPrefix("DOMAIN_MAX") {
                let parts = numericParts(line, dropFirst: "DOMAIN_MAX".count)
                if parts.count == 3 { domainMax = SIMD3(parts[0], parts[1], parts[2]) }
                continue
            }

            let parts = numericParts(line, dropFirst: 0)
            if parts.count >= 3 {
                rgbValues.append(SIMD3(parts[0], parts[1], parts[2]))
            }
        }

        guard has3D else { throw LUTError.notA3DLUT }
        guard dimension >= 2 && dimension <= 64 else { throw LUTError.badDimension }

        let expected = dimension * dimension * dimension
        guard rgbValues.count == expected else {
            throw LUTError.badValueCount(found: rgbValues.count, expected: expected)
        }
        // 绝大多数字典都是 0–1 域；非 0–1 域需要重映射，这里按 0–1 处理并在控制台提示。
        let eps = 1e-6
        if abs(domainMin.x) > eps || abs(domainMin.y) > eps || abs(domainMin.z) > eps
            || abs(domainMax.x - 1) > eps || abs(domainMax.y - 1) > eps || abs(domainMax.z - 1) > eps {
            print("⚠️ LUT DOMAIN 非 0–1（min=\(domainMin) max=\(domainMax)），按 0–1 直接映射")
        }

        // 打包成预乘 RGBA
        var floats = [Float](repeating: 0, count: expected * 4)
        for i in 0..<expected {
            let v = rgbValues[i]
            let r = Float(min(max(v.x, 0), 1))
            let g = Float(min(max(v.y, 0), 1))
            let b = Float(min(max(v.z, 0), 1))
            let base = i * 4
            floats[base + 0] = r
            floats[base + 1] = g
            floats[base + 2] = b
            floats[base + 3] = 1
        }
        let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }

        return CubeLUT(title: title, dimension: dimension, data: data)
    }

    private static func numericParts(_ line: String, dropFirst count: Int) -> [Double] {
        let body = String(line.dropFirst(count))
        let cleaned = body.replacingOccurrences(of: "\t", with: " ")
        return cleaned.split(separator: " ").compactMap { Double($0) }
    }
}
