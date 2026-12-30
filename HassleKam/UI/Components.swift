//
//  Components.swift
//  HassleKam iOS
//
//  取景器与机身甲板上的通用小组件：网格、水平仪、EV 标尺、快门、胶囊按钮。
//

import SwiftUI

// MARK: - 构图网格

struct GridOverlay: View {
    let style: GridStyle

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { path in
                switch style {
                case .none:
                    break
                case .thirds:
                    for ratio in [1.0 / 3.0, 2.0 / 3.0] {
                        path.move(to: CGPoint(x: w * ratio, y: 0))
                        path.addLine(to: CGPoint(x: w * ratio, y: h))
                        path.move(to: CGPoint(x: 0, y: h * ratio))
                        path.addLine(to: CGPoint(x: w, y: h * ratio))
                    }
                case .golden:
                    for ratio in [0.382, 0.618] {
                        path.move(to: CGPoint(x: w * ratio, y: 0))
                        path.addLine(to: CGPoint(x: w * ratio, y: h))
                        path.move(to: CGPoint(x: 0, y: h * ratio))
                        path.addLine(to: CGPoint(x: w, y: h * ratio))
                    }
                case .cross:
                    path.move(to: CGPoint(x: w / 2, y: h * 0.42))
                    path.addLine(to: CGPoint(x: w / 2, y: h * 0.58))
                    path.move(to: CGPoint(x: w * 0.46, y: h / 2))
                    path.addLine(to: CGPoint(x: w * 0.54, y: h / 2))
                }
            }
            .stroke(Color.white.opacity(0.32), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 水平仪

struct LevelIndicator: View {
    /// 接入 CoreMotion 时把 roll 换成陀螺仪读数；当前保持水平参考线
    var roll: Double = 0

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width * 0.42
            ZStack {
                Capsule()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: width, height: 1)
                Capsule()
                    .fill(abs(roll) < 1.2 ? Theme.amber : Color.white.opacity(0.8))
                    .frame(width: width * 0.30, height: 2)
                    .rotationEffect(.degrees(roll))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - EV 标尺

struct EVScale: View {
    @Binding var value: Float
    var onChange: (Float) -> Void

    private let lower: Float = -2
    private let upper: Float = 2

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let normalized = CGFloat((value - lower) / (upper - lower))
            let knobX = max(0, min(normalized, 1)) * width

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: 1)
                    .padding(.horizontal, 1)

                // 刻度
                ForEach(0..<17, id: \.self) { index in
                    let t = CGFloat(index) / 16.0
                    let isMajor = index % 4 == 0
                    Rectangle()
                        .fill(Color.white.opacity(isMajor ? 0.6 : 0.28))
                        .frame(width: 1, height: isMajor ? 9 : 5)
                        .position(x: t * width, y: geo.size.height / 2)
                }

                // 中心刻度（0 EV）
                Rectangle()
                    .fill(Theme.amber)
                    .frame(width: 1.5, height: 13)
                    .position(x: width / 2, y: geo.size.height / 2)

                Capsule()
                    .fill(Color.white)
                    .frame(width: 3, height: 15)
                    .position(x: knobX, y: geo.size.height / 2)
                    .shadow(color: .black.opacity(0.5), radius: 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let ratio = min(max(gesture.location.x / width, 0), 1)
                        let raw = lower + Float(ratio) * (upper - lower)
                        let snapped = (raw * 3).rounded() / 3
                        if snapped != value {
                            value = snapped
                            onChange(snapped)
                            Haptics.selection()
                        }
                    }
            )
        }
        .frame(height: 22)
    }
}

// MARK: - 快门

struct ShutterButton: View {
    var isBusy: Bool
    var accent: Color
    var action: () -> Void

    @State private var pressed = false

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(accent.opacity(0.9), lineWidth: 1.6)
                .frame(width: 76, height: 76)

            Circle()
                .fill(isBusy ? Color.white.opacity(0.35) : Color.white)
                .frame(width: 62, height: 62)
                .scaleEffect(pressed ? 0.92 : 1)

            if isBusy {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.black)
            }
        }
        .frame(width: 88, height: 88)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressed { pressed = true }
                }
                .onEnded { _ in
                    pressed = false
                    if !isBusy { action() }
                }
        )
        .accessibilityLabel("快门")
    }
}

// MARK: - 胶囊

struct Chip: View {
    let title: String
    var isOn: Bool = false
    var accent: Color = Theme.amber
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(isOn ? Color.black : Color.white.opacity(0.85))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(isOn ? accent : Color.white.opacity(0.10))
                )
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(isOn ? 0 : 0.12), lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 细线

struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 0.5)
    }
}
