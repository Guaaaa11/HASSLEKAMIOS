//
//  ToneColorPaletteView.swift
//  HassleKam iOS
//
//  X2D II 的 Tone × Color 点阵色板：7 行色调 × 9 列色彩 = 63 格。
//  与 Android 版一致的交互：点选、锁定防误触、整块上滑面板。
//

import SwiftUI

struct ToneColorPaletteView: View {
    @Binding var look: Look
    @Binding var locked: Bool
    var compact: Bool = false

    private let spacing: CGFloat = 6

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            header

            if compact {
                stripRow
            } else {
                grid
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 8 : 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.panel)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.6)
                )
        )
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("TONE × COLOR")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.muted)
                .tracking(1.2)

            Spacer(minLength: 0)

            Text(look.name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.paper)

            Button {
                locked.toggle()
                Haptics.selection()
            } label: {
                Image(systemName: locked ? "lock.fill" : "lock.open")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(locked ? Theme.amber : Theme.muted)
                    .padding(4)
            }
            .buttonStyle(.plain)
        }
    }

    /// 9 点横条：只展示当前色调行的 9 个色彩
    private var stripRow: some View {
        let row = selectedRow
        return HStack(spacing: 0) {
            ForEach(0..<ToneColorPalette.colCount, id: \.self) { col in
                dot(row: row, col: col, size: 18)
                    .frame(maxWidth: .infinity)
            }
        }
        .opacity(locked ? 0.55 : 1)
        .allowsHitTesting(!locked)
    }

    /// 完整 7×9 点阵
    private var grid: some View {
        VStack(spacing: spacing) {
            ForEach(0..<ToneColorPalette.rowCount, id: \.self) { row in
                HStack(spacing: spacing) {
                    Text(ToneColorPalette.rowNames[row])
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 16, alignment: .leading)

                    ForEach(0..<ToneColorPalette.colCount, id: \.self) { col in
                        dot(row: row, col: col, size: 22)
                            .frame(maxWidth: .infinity)
                    }
                }
            }

            HStack(spacing: spacing) {
                Spacer().frame(width: 16)
                ForEach(0..<ToneColorPalette.colCount, id: \.self) { col in
                    Text(ToneColorPalette.colNames[col])
                        .font(.system(size: 8))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 2)
        }
        .opacity(locked ? 0.55 : 1)
        .allowsHitTesting(!locked)
    }

    private func dot(row: Int, col: Int, size: CGFloat) -> some View {
        let candidate = ToneColorPalette.look(row: row, col: col)
        let isSelected = candidate.id == look.id

        return Button {
            look = candidate
            Haptics.selection()
        } label: {
            Circle()
                .fill(tint(row: row, col: col))
                .frame(width: isSelected ? size - 2 : size - 6,
                       height: isSelected ? size - 2 : size - 6)
                .overlay(
                    Circle()
                        .strokeBorder(isSelected ? Color.white : Color.white.opacity(0.10),
                                      lineWidth: isSelected ? 1.4 : 0.6)
                )
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
    }

    /// 用色相/明度近似表达每个格子的观感，避免 63 张缩略图的开销
    private func tint(row: Int, col: Int) -> Color {
        let warmth = Double(col) / Double(ToneColorPalette.colCount - 1)
        let hue = 0.55 - 0.50 * warmth
        let saturation = 0.30 + 0.28 * abs(warmth - 0.5) * 2
        let brightness = 0.26 + 0.085 * Double(row)
        return Color(hue: hue, saturation: min(saturation, 0.75), brightness: min(brightness, 0.95))
    }

    private var selectedRow: Int {
        let parts = look.id.split(separator: ".")
        if parts.count == 3, parts[0] == "palette", let row = Int(parts[1]) {
            return row
        }
        return 3
    }
}
