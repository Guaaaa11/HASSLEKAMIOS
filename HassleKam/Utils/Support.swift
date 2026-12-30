//
//  Support.swift
//  HassleKam iOS
//
//  触感、设备型号识别、配色与全局设置。
//

import SwiftUI
import UIKit

// MARK: - 触感

enum Haptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - 设备型号

enum DeviceNaming {
    /// 把 iPhone17,1 这类标识换成「iPhone 16 Pro」，取不到就回退系统名
    static func marketName() -> String {
        let identifier = machineIdentifier()
        if let name = table[identifier] { return name }
        if identifier.hasPrefix("iPhone") { return "iPhone" }
        if identifier.hasPrefix("iPad") { return "iPad" }
        return UIDevice.current.model
    }

    static func machineIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        var identifier = ""
        for child in mirror.children {
            if let value = child.value as? Int8, value != 0 {
                identifier.append(Character(UnicodeScalar(UInt8(value))))
            }
        }
        return identifier
    }

    private static let table: [String: String] = [
        "iPhone14,7": "iPhone 14",
        "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro",
        "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro",
        "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro",
        "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,5": "iPhone 16e",
        "iPhone18,1": "iPhone 17 Pro",
        "iPhone18,2": "iPhone 17 Pro Max",
        "iPhone18,3": "iPhone 17",
        "iPhone18,4": "iPhone Air"
    ]
}

// MARK: - 配色

extension Color {
    init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: text).scanHexInt64(&value)
        let r, g, b: Double
        if text.count == 6 {
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
        } else {
            r = 1; g = 1; b = 1
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

enum Theme {
    static let background = Color(hex: "#0B0B0C")
    static let panel = Color(hex: "#151516")
    static let panelElevated = Color(hex: "#1D1D1F")
    static let hairline = Color.white.opacity(0.10)
    static let amber = Color(hex: "#F47B20")
    static let paper = Color(hex: "#E6E2D9")
    static let muted = Color.white.opacity(0.55)
    static let secondaryText = Color.white.opacity(0.72)

    static func accent(for body: CameraBody) -> Color {
        Color(hex: body.accentHex)
    }
}

// MARK: - 网格

enum GridStyle: String, CaseIterable, Identifiable {
    case none
    case thirds
    case golden
    case cross

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none:   return "关闭"
        case .thirds: return "三分"
        case .golden: return "黄金"
        case .cross:  return "十字"
        }
    }
}

// MARK: - 屏幕方向

enum OrientationLock {
    /// 配合 AppDelegate.supportedInterfaceOrientationsFor 生效
    static func apply(locked: Bool) {
        AppDelegate.orientationMask = locked ? .portrait : .all
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: locked ? .portrait : .all))
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}

// MARK: - 全局设置
final class AppSettings: ObservableObject {

    private let defaults = UserDefaults.standard

    @Published var orientationLocked: Bool {
        didSet { defaults.set(orientationLocked, forKey: "hk.orientationLocked") }
    }
    @Published var gridStyle: GridStyle {
        didSet { defaults.set(gridStyle.rawValue, forKey: "hk.gridStyle") }
    }
    @Published var shutterSound: Bool {
        didSet { defaults.set(shutterSound, forKey: "hk.shutterSound") }
    }
    @Published var levelIndicator: Bool {
        didSet { defaults.set(levelIndicator, forKey: "hk.levelIndicator") }
    }
    @Published var defaultHDR: Bool {
        didSet { defaults.set(defaultHDR, forKey: "hk.defaultHDR") }
    }
    @Published var defaultRAW: Bool {
        didSet { defaults.set(defaultRAW, forKey: "hk.defaultRAW") }
    }
    @Published var saveToSystemPhotos: Bool {
        didSet { defaults.set(saveToSystemPhotos, forKey: "hk.saveToPhotos") }
    }
    @Published var selectedLookID: String {
        didSet { defaults.set(selectedLookID, forKey: "hk.selectedLook") }
    }
    @Published var selectedFrame: FrameStyle {
        didSet { defaults.set(selectedFrame.rawValue, forKey: "hk.selectedFrame") }
    }
    @Published var selectedBody: CameraBody {
        didSet { defaults.set(selectedBody.rawValue, forKey: "hk.selectedBody") }
    }

    init() {
        orientationLocked = defaults.object(forKey: "hk.orientationLocked") as? Bool ?? true
        gridStyle = GridStyle(rawValue: defaults.string(forKey: "hk.gridStyle") ?? "") ?? .thirds
        shutterSound = defaults.object(forKey: "hk.shutterSound") as? Bool ?? true
        levelIndicator = defaults.object(forKey: "hk.levelIndicator") as? Bool ?? false
        defaultHDR = defaults.object(forKey: "hk.defaultHDR") as? Bool ?? false
        defaultRAW = defaults.object(forKey: "hk.defaultRAW") as? Bool ?? false
        saveToSystemPhotos = defaults.object(forKey: "hk.saveToPhotos") as? Bool ?? true
        selectedLookID = defaults.string(forKey: "hk.selectedLook") ?? LookLibrary.standard.id
        selectedFrame = FrameStyle(rawValue: defaults.string(forKey: "hk.selectedFrame") ?? "") ?? .none
        selectedBody = CameraBody(rawValue: defaults.string(forKey: "hk.selectedBody") ?? "") ?? .x2d
    }
}
