//
//  ManualPanel.swift
//  HassleKam iOS
//
//  手动曝光面板：ISO / 快门 / 白平衡 / 手动对焦 / AE-Lock。
//  对应 Android 版「手动机身」那一层操控。
//

import SwiftUI

struct ManualSheet: View {
    @ObservedObject var engine: CameraEngine
    @Environment(\.dismiss) private var dismiss

    private static let allShutterPresets: [Double] = [
        1.0 / 8000, 1.0 / 4000, 1.0 / 2000, 1.0 / 1000, 1.0 / 500,
        1.0 / 250, 1.0 / 125, 1.0 / 60, 1.0 / 30, 1.0 / 15,
        1.0 / 8, 1.0 / 4, 1.0 / 2, 1.0, 2.0
    ]

    private var shutterPresets: [Double] {
        let range = engine.shutterRange
        let filtered = Self.allShutterPresets.filter { $0 >= range.lowerBound && $0 <= range.upperBound }
        return filtered.isEmpty ? [1.0 / 60] : filtered
    }

    private var kelvinPresets: [Float] { [3200, 4300, 5200, 6500, 8000] }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    masterSwitch
                    isoSection
                    shutterSection
                    whiteBalanceSection
                    focusSection
                    actionRow
                }
                .padding(16)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear { syncFromEngine() }
    }

    private var header: some View {
        HStack {
            Text("手动控制")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.paper)
            Spacer()
            Text(engine.lenses.first(where: { $0.id == engine.activeLensID })?.displayName ?? "—")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.muted)
            Button("完成") { dismiss() }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.amber)
                .padding(.leading, 10)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var masterSwitch: some View {
        Toggle(isOn: Binding(
            get: { engine.manual.enabled },
            set: { newValue in
                engine.manual.enabled = newValue
                if newValue && engine.manual.iso == 0 {
                    engine.manual.iso = max(engine.isoRange.lowerBound, 100)
                }
                if newValue && engine.manual.shutterSeconds == 0 {
                    engine.manual.shutterSeconds = 1.0 / 125
                }
                engine.applyManualState()
                Haptics.selection()
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("完全手动")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.paper)
                Text("关闭后回到连续自动曝光 / 自动白平衡")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
            }
        }
        .tint(Theme.amber)
    }

    private var isoSection: some View {
        section(title: "ISO", value: engine.manual.isIsoManual ? "\(Int(engine.manual.iso))" : "AUTO") {
            Slider(value: Binding(
                get: { Double(engine.manual.iso > 0 ? engine.manual.iso : max(engine.isoRange.lowerBound, 100)) },
                set: { newValue in
                    engine.manual.iso = Float(newValue).rounded()
                    engine.applyManualState()
                }
            ), in: Double(engine.isoRange.lowerBound)...Double(engine.isoRange.upperBound), step: 1)
            .tint(Theme.amber)

            HStack {
                Text("\(Int(engine.isoRange.lowerBound))")
                Spacer()
                Text("\(Int(engine.isoRange.upperBound))")
            }
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(Theme.muted)

            Button("回到 AUTO") {
                engine.manual.iso = 0
                engine.applyManualState()
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.muted)
            .buttonStyle(.plain)
        }
    }

    private var shutterSection: some View {
        section(title: "快门", value: engine.manual.isShutterManual
                ? CameraEngine.shutterText(seconds: engine.manual.shutterSeconds)
                : "AUTO") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(shutterPresets.indices, id: \.self) { index in
                        let seconds = shutterPresets[index]
                        let isOn = engine.manual.isShutterManual
                            && abs(engine.manual.shutterSeconds - seconds) < 1e-6
                        Chip(title: CameraEngine.shutterText(seconds: seconds), isOn: isOn) {
                            engine.manual.shutterSeconds = seconds
                            engine.applyManualState()
                            Haptics.selection()
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Button("回到 AUTO") {
                engine.manual.shutterSeconds = 0
                engine.applyManualState()
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.muted)
            .buttonStyle(.plain)
        }
    }

    private var whiteBalanceSection: some View {
        section(title: "白平衡", value: engine.manual.isWbManual ? "\(Int(engine.manual.kelvin))K" : "AUTO") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(kelvinPresets, id: \.self) { value in
                        let isOn = engine.manual.isWbManual && abs(engine.manual.kelvin - value) < 1
                        Chip(title: "\(Int(value))K", isOn: isOn) {
                            engine.manual.kelvin = value
                            engine.applyManualState()
                            Haptics.selection()
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if engine.manual.isWbManual {
                Slider(value: Binding(
                    get: { Double(engine.manual.kelvin) },
                    set: { newValue in
                        engine.manual.kelvin = Float(newValue).rounded()
                        engine.applyManualState()
                    }
                ), in: 2000...10000, step: 50)
                .tint(Theme.amber)
            }

            Button("回到 AUTO") {
                engine.manual.kelvin = 0
                engine.applyManualState()
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.muted)
            .buttonStyle(.plain)
        }
    }

    private var focusSection: some View {
        section(title: "对焦", value: engine.manual.isFocusManual
                ? String(format: "MF %.2f", engine.manual.focusPosition)
                : "AF") {
            Slider(value: Binding(
                get: { Double(engine.manual.focusPosition >= 0 ? engine.manual.focusPosition : 0.5) },
                set: { newValue in
                    engine.manual.focusPosition = Float(newValue)
                    engine.applyManualState()
                }
            ), in: 0...1)
            .tint(Theme.amber)

            HStack(spacing: 10) {
                Text("近")
                Spacer()
                Text("∞")
            }
            .font(.system(size: 10))
            .foregroundStyle(Theme.muted)

            Button("回到 AF") {
                engine.manual.focusPosition = -1
                engine.applyManualState()
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.muted)
            .buttonStyle(.plain)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                engine.lockExposure()
                Haptics.impact(.light)
            } label: {
                Label("AE/AF 锁定", systemImage: "lock.shield")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.paper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Theme.panelElevated))
            }
            .buttonStyle(.plain)

            Spacer()

            Text("机身：Hassle Kam iOS")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder
    private func section<Content: View>(title: String,
                                        value: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .tracking(1.0)
                Spacer()
                Text(value)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.amber)
            }
            content()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.panel)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.6)
                )
        )
    }

    private func syncFromEngine() {
        if engine.manual.iso == 0 {
            engine.manual.iso = 0
        }
    }
}
