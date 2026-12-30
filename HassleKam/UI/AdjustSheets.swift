//
//  AdjustSheets.swift
//  HassleKam iOS
//
//  滤镜面板（19 款 + 自定义 LUT）与相框面板。
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - 滤镜面板

struct LookSheet: View {
    @Binding var look: Look
    var ratio: FrameRatio
    @ObservedObject var previewStore: LookPreviewStore
    @ObservedObject var lutLibrary: LUTLibrary
    @Environment(\.dismiss) private var dismiss

    @State private var activeGroup: LookGroup = .hasselblad
    @State private var preview: UIImage?
    @State private var importing = false
    @State private var importError: String?

    private var currentLooks: [Look] {
        if activeGroup == .custom { return lutLibrary.looks }
        return LookLibrary.all.filter { $0.group == activeGroup }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()

            ScrollView {
                VStack(spacing: 16) {
                    previewCard
                    groupChips
                    lookStrip

                    if activeGroup == .custom {
                        lutSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            activeGroup = look.group
            refreshPreview()
        }
        .onChange(of: look.id) { _, _ in
            refreshPreview()
        }
        .onChange(of: activeGroup) { _, _ in
            importError = nil
        }
    }

    private var header: some View {
        HStack {
            Text("滤镜")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.paper)
            Spacer()
            Text(look.name)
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

    private var previewCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.panel)
            if let preview {
                Image(uiImage: preview)
                    .resizable()
                    .aspectRatio(ratio.aspect, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(6)
            } else {
                ProgressView().tint(Theme.muted)
            }
        }
        .aspectRatio(max(ratio.aspect, 1.0) > 2 ? 2.4 : ratio.aspect, contentMode: .fit)
        .frame(maxWidth: .infinity)
    }

    private var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LookGroup.allCases) { group in
                    Chip(title: group.title,
                         isOn: activeGroup == group,
                         accent: Theme.accent(for: .x2d)) {
                        activeGroup = group
                        Haptics.selection()
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var lookStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(currentLooks) { candidate in
                    Button {
                        look = candidate
                        Haptics.selection()
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Theme.panelElevated)
                                if let thumb = previewStore.thumbnail(for: candidate) {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                } else {
                                    Image(systemName: "camera.filters")
                                        .foregroundStyle(Theme.muted)
                                }
                            }
                            .frame(width: 82, height: 58)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(candidate.id == look.id ? Theme.amber : Color.clear,
                                                  lineWidth: 1.6)
                            )

                            Text(candidate.name)
                                .font(.system(size: 10))
                                .foregroundStyle(candidate.id == look.id ? Theme.paper : Theme.muted)
                                .lineLimit(1)
                                .frame(width: 82)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var lutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if lutLibrary.looks.isEmpty {
                Text("还没有导入 LUT。\n支持 .cube（3D LUT，2–64 阶）。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }

            HStack(spacing: 10) {
                Button {
                    importing = true
                } label: {
                    Label("导入 .cube", systemImage: "square.and.arrow.down")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Theme.amber))
                }
                .buttonStyle(.plain)

                if let error = importError ?? lutLibrary.lastError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.red.opacity(0.85))
                        .lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                if let imported = lutLibrary.importCube(from: url) {
                    importError = nil
                    activeGroup = .custom
                    look = imported
                } else {
                    importError = "导入失败：\(lutLibrary.lastError ?? "未知错误")"
                }
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
    }

    private func refreshPreview() {
        previewStore.refresh(looks: currentLooks, force: true)
        previewStore.render(look) { image in
            preview = image
        }
    }
}

// MARK: - 相框面板

struct FrameSheet: View {
    @Binding var frame: FrameStyle
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("相框 / 水印")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.paper)
                Spacer()
                Button("完成") { dismiss() }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.amber)
            }
            .padding(16)

            Hairline()

            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(FrameStyle.allCases) { style in
                        Button {
                            frame = style
                            Haptics.selection()
                        } label: {
                            FramePreviewCell(style: style, isSelected: frame == style)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

private struct FramePreviewCell: View {
    let style: FrameStyle
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(background)
                photoMock
            }
            .frame(height: 96)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? Theme.amber : Theme.hairline,
                                  lineWidth: isSelected ? 1.6 : 0.6)
            )

            Text(style.title)
                .font(.system(size: 11))
                .foregroundStyle(isSelected ? Theme.paper : Theme.muted)
                .lineLimit(1)
        }
    }

    private var background: Color {
        switch style {
        case .none:            return Theme.panelElevated
        case .xpanBlack, .filmStrip, .exifBlock: return Color(white: 0.04)
        case .xpanWhite, .galleryMat, .hasselbladSlate: return Color(hex: "#EDE8DE")
        case .minimal, .dateStamp, .signature: return Theme.panelElevated
        }
    }

    @ViewBuilder
    private var photoMock: some View {
        let inset: CGFloat = {
            switch style {
            case .galleryMat: return 12
            case .hasselbladSlate: return 9
            case .xpanBlack, .xpanWhite: return 7
            case .none, .minimal, .dateStamp, .signature: return 0
            case .exifBlock: return 6
            case .filmStrip: return 10
            }
        }()

        if style == .none {
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [Color(hex: "#5B6A72"), Color(hex: "#2B3338")],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        } else {
            RoundedRectangle(cornerRadius: 2)
                .fill(LinearGradient(colors: [Color(hex: "#5B6A72"), Color(hex: "#2B3338")],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(inset)
                .padding(.bottom, style == .minimal || style == .dateStamp || style == .signature ? 0 : 12)
        }
    }
}
