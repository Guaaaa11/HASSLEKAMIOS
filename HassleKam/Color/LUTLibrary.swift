//
//  LUTLibrary.swift
//  HassleKam iOS
//
//  自定义 .cube 管理：导入 → 校验 → 落盘 → 转成 Look 参与实时预览与出片。
//  对应 Android 版「导入 .cube LUT 带 GPU 预览」的能力。
//

import Foundation
import UIKit

final class LUTLibrary: ObservableObject {

    static let shared = LUTLibrary()

    @Published private(set) var looks: [Look] = []
    @Published var lastError: String?

    private let fileManager = FileManager.default
    let directory: URL

    private init() {
        let base = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("LUTs", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        reload()
    }

    func reload() {
        let urls = (try? fileManager.contentsOfDirectory(at: directory,
                                                        includingPropertiesForKeys: nil)) ?? []
        let cubeURLs = urls.filter { $0.pathExtension.lowercased() == "cube" }
        var loaded: [Look] = []
        for url in cubeURLs {
            do {
                let cube = try CubeLUT.load(from: url)
                loaded.append(makeLook(cube: cube, url: url))
            } catch {
                print("LUT 解析失败 \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        looks = loaded.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    /// 从「文件」App 选中的 .cube 导入
    @discardableResult
    func importCube(from url: URL) -> Look? {
        // 从「文件」App 拿到的 URL 是安全作用域资源，必须先开权限再读
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        do {
            let cube = try CubeLUT.load(from: url)

            let target = directory.appendingPathComponent(url.lastPathComponent)
            if fileManager.fileExists(atPath: target.path) {
                try? fileManager.removeItem(at: target)
            }
            try fileManager.copyItem(at: url, to: target)

            let look = makeLook(cube: cube, url: target)
            looks.append(look)
            looks.sort { $0.name.localizedCompare($1.name) == .orderedAscending }
            return look
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func remove(_ look: Look) {
        if let url = lookURL(for: look) {
            try? fileManager.removeItem(at: url)
        }
        looks.removeAll { $0.id == look.id }
    }

    func lookURL(for look: Look) -> URL? {
        guard look.id.hasPrefix("lut.") else { return nil }
        let filename = String(look.id.dropFirst("lut.".count))
        return directory.appendingPathComponent(filename)
    }

    private func makeLook(cube: CubeLUT, url: URL) -> Look {
        // 基础色调取中性，只让 LUT 本身决定观感
        let spec = LookSpec(tone: LookLibrary.sCurve(1.0, lift: 0.0),
                            matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1],
                            saturation: 1,
                            contrast: 1,
                            brightness: 0,
                            halation: 0,
                            grain: 0,
                            temperatureShift: 0,
                            lift: 0)
        return Look(id: "lut.\(url.lastPathComponent)",
                    name: cube.title,
                    group: .custom,
                    spec: spec,
                    cube: cube)
    }
}
