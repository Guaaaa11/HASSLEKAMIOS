//
//  CameraScreen.swift
//  HassleKam iOS
//
//  主拍摄界面：双机身甲板、取景器、镜头条、Tone×Color、滤镜、相框、手动面板、图库入口。
//  竖拍为主，横拍自动压缩甲板（与 Android 版的 portrait / landscape 双布局对应）。
//

import SwiftUI
import AVFoundation
import AudioToolbox

struct CameraScreen: View {

    @EnvironmentObject private var engine: CameraEngine
    @StateObject private var settings = AppSettings()
    @StateObject private var previewFeed = LookPreviewFeed()
    @StateObject private var lookStore = LookPreviewStore()
    @StateObject private var lutLibrary = LUTLibrary.shared

    @State private var cameraBody: CameraBody = .x2d
    @State private var ratio: FrameRatio = .fourThree
    @State private var look: Look = LookLibrary.standard
    @State private var frame: FrameStyle = .none
    @State private var hdr = false
    @State private var raw = false
    @State private var ev: Float = 0

    @State private var showPalette = false
    @State private var showLookSheet = false
    @State private var showFrameSheet = false
    @State private var showManual = false
    @State private var showSettings = false
    @State private var showGallery = false

    @State private var paletteLocked = false
    @State private var focusPoint: CGPoint?
    @State private var focusStamp = 0
    @State private var lastThumb: UIImage?
    @State private var toast: String?
    @State private var didBootstrap = false

    // MARK: - Body

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if engine.permissionDenied {
                permissionView
            } else {
                VStack(spacing: 0) {
                    topBar
                    viewfinder
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    GeometryReader { geo in
                        deck(isLandscape: geo.size.width > geo.size.height * 1.4)
                    }
                    .frame(height: deckHeight)
                }
            }

            toastLayer
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .onAppear(perform: bootstrap)
        .onDisappear { engine.stop() }
        .onChange(of: previewFeed.frameTick) { _, _ in
            lookStore.update(base: previewFeed.currentImage, ratio: ratio)
            lookStore.refresh(looks: previewLooks)
        }
        .onChange(of: cameraBody) { _, _ in
            settings.selectedBody = cameraBody
            if !cameraBody.ratios.contains(ratio) {
                ratio = cameraBody.defaultRatio
            }
        }
        .onChange(of: look.id) { _, newValue in
            settings.selectedLookID = newValue
        }
        .onChange(of: frame) { _, newValue in settings.selectedFrame = newValue }
        .onChange(of: settings.orientationLocked) { _, locked in
            OrientationLock.apply(locked: locked)
        }
        .sheet(isPresented: $showLookSheet) {
            LookSheet(look: $look,
                      ratio: ratio,
                      previewStore: lookStore,
                      lutLibrary: lutLibrary)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showFrameSheet) {
            FrameSheet(frame: $frame)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showManual) {
            ManualSheet(engine: engine)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(settings: settings, engine: engine, lutLibrary: lutLibrary)
        }
        .sheet(isPresented: $showGallery) {
            GalleryView()
        }
        .sheet(isPresented: $showPalette) {
            paletteSheet
                .presentationDetents([.height(370), .medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var deckHeight: CGFloat {
        cameraBody == .x2d ? 248 : 188
    }

    // MARK: - 启动

    private func bootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true

        cameraBody = settings.selectedBody
        ratio = cameraBody.defaultRatio
        frame = settings.selectedFrame
        hdr = settings.defaultHDR
        raw = settings.defaultRAW
        if let saved = LookLibrary.look(named: settings.selectedLookID)
            ?? lutLibrary.looks.first(where: { $0.id == settings.selectedLookID }) {
            look = saved
        }

        engine.start()
        OrientationLock.apply(locked: settings.orientationLocked)

        // 等会话配置完成后接入低分辨率预览流
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            previewFeed.attach(to: engine.session)
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                ForEach(CameraBody.allCases) { candidate in
                    bodyChip(candidate)
                }

                Spacer(minLength: 2)

                Chip(title: "HDR", isOn: hdr, accent: Theme.accent(for: cameraBody)) {
                    hdr.toggle()
                    Haptics.selection()
                }
                Chip(title: "RAW", isOn: raw, accent: Theme.accent(for: cameraBody)) {
                    raw.toggle()
                    Haptics.selection()
                }

                iconButton("photo.on.rectangle") { showGallery = true }
                iconButton("gearshape") { showSettings = true }
            }

            HStack(spacing: 6) {
                ForEach(cameraBody.ratios) { candidate in
                    Chip(title: candidate.label,
                         isOn: ratio == candidate,
                         accent: Theme.accent(for: cameraBody)) {
                        ratio = candidate
                        Haptics.selection()
                    }
                }

                Text(ratio.compositionHint)
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)

                Spacer(minLength: 0)

                Text(exposureSummary)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(engine.manual.enabled ? Theme.amber : Theme.muted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    private func bodyChip(_ candidate: CameraBody) -> some View {
        let isOn = cameraBody == candidate
        return Button {
            cameraBody = candidate
            Haptics.impact(.light)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(candidate.displayName)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                Text(candidate.specLine)
                    .font(.system(size: 8))
                    .opacity(0.75)
            }
            .foregroundStyle(isOn ? Color.black : Theme.paper.opacity(0.9))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isOn ? Theme.accent(for: candidate) : Theme.panel)
            )
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.paper.opacity(0.85))
                .frame(width: 30, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Theme.panel)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 取景器

    private var viewfinder: some View {
        GeometryReader { geo in
            let rect = fittedRect(in: geo.size, aspect: ratio.aspect)

            ZStack {
                Color.black

                ZStack {
                    CameraPreview(session: engine.session) { layerPoint, devicePoint in
                        handleTap(layerPoint: layerPoint, devicePoint: devicePoint)
                    }

                    GridOverlay(style: settings.gridStyle)
                        .allowsHitTesting(false)

                    if let point = focusPoint {
                        FocusReticle()
                            .position(x: point.x, y: point.y)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .overlay(alignment: .top) { frameLabels }
                .overlay(alignment: .bottom) {
                    evBar
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
                .overlay(alignment: .bottomTrailing) {
                    if engine.manual.enabled {
                        Text("M")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.black)
                            .frame(width: 18, height: 18)
                            .background(Theme.amber)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .padding(8)
                            .allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                        .allowsHitTesting(false)
                )
                .position(x: rect.midX, y: rect.midY)
            }
        }
    }

    private var frameLabels: some View {
        HStack {
            Text(cameraBody.displayName)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.72))
                .tracking(1.5)
            Spacer()
            Text(ratio.label)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .allowsHitTesting(false)
    }

    private var evBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "sun.max")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.6))

            EVScale(value: $ev) { newValue in
                engine.manual.ev = newValue
                engine.applyManualState()
            }

            Text(evText)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 42, alignment: .trailing)
        }
    }

    private func fittedRect(in size: CGSize, aspect: CGFloat) -> CGRect {
        guard size.width > 1, size.height > 1, aspect > 0 else { return .zero }
        var width = size.width
        var height = width / aspect
        if height > size.height {
            height = size.height
            width = height * aspect
        }
        return CGRect(x: (size.width - width) / 2,
                      y: (size.height - height) / 2,
                      width: width,
                      height: height)
    }

    private func handleTap(layerPoint: CGPoint, devicePoint: CGPoint) {
        engine.focus(atDevicePoint: devicePoint)
        Haptics.impact(.light)

        focusStamp += 1
        let stamp = focusStamp
        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
            focusPoint = layerPoint
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            guard stamp == focusStamp else { return }
            withAnimation(.easeOut(duration: 0.2)) { focusPoint = nil }
        }
    }

    // MARK: - 甲板

    private func deck(isLandscape: Bool) -> some View {
        VStack(spacing: 7) {
            lensRow

            if cameraBody == .x2d {
                ToneColorPaletteView(look: $look, locked: $paletteLocked, compact: true)
            }

            actionRow

            shutterRow

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, isLandscape ? 6 : 10)
        .background(
            Theme.panel.opacity(0.96)
                .overlay(alignment: .top) { Hairline() }
        )
    }

    private var lensRow: some View {
        HStack(spacing: 8) {
            if engine.lenses.isEmpty {
                Text("正在识别镜头…")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
            } else {
                ForEach(engine.lenses) { lens in
                    Chip(title: lens.displayName,
                         isOn: lens.id == engine.activeLensID,
                         accent: Theme.accent(for: cameraBody)) {
                        engine.selectLens(id: lens.id)
                        Haptics.selection()
                    }
                }
            }

            Spacer(minLength: 0)

            if engine.maxZoom > 1.05 {
                Slider(value: Binding(
                    get: { Double(engine.zoom) },
                    set: { engine.setZoom(CGFloat($0)) }
                ), in: 1.0...max(Double(engine.maxZoom), 1.01))
                .frame(width: 84)
                .tint(Theme.accent(for: cameraBody))

                Text(String(format: "%.1f×", Double(engine.zoom)))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 32, alignment: .trailing)
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 6) {
            accessory(icon: "camera.filters", title: look.name) { showLookSheet = true }
            accessory(icon: "square.on.square", title: frame == .none ? "相框" : frame.title) { showFrameSheet = true }
            accessory(icon: "slider.horizontal.3", title: engine.manual.enabled ? "手动" : "自动") { showManual = true }
            if cameraBody == .x2d {
                accessory(icon: "circle.grid.3x3.fill", title: "色板") { showPalette = true }
            }
            Spacer(minLength: 0)
        }
    }

    private func accessory(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .medium))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.paper.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.panelElevated)
            )
        }
        .buttonStyle(.plain)
    }

    private var shutterRow: some View {
        HStack(alignment: .center) {
            albumButton
                .frame(width: 64, alignment: .leading)

            Spacer(minLength: 0)

            ShutterButton(isBusy: engine.isCapturing,
                          accent: Theme.accent(for: cameraBody),
                          action: takePhoto)

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 2) {
                Text(raw ? "DNG" : "JPEG")
                Text(hdr ? "HDR ×3" : "SINGLE")
                Text("ISO ≤ \(Int(engine.isoRange.upperBound))")
                    .opacity(0.55)
            }
            .font(.system(size: 9, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.muted)
            .frame(width: 64, alignment: .trailing)
        }
    }

    private var albumButton: some View {
        Button {
            showGallery = true
        } label: {
            Group {
                if let lastThumb {
                    Image(uiImage: lastThumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Theme.panelElevated)
                        Image(systemName: "photo")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            .frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.6)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 色板面板

    private var paletteSheet: some View {
        VStack(spacing: 10) {
            HStack {
                Text("TONE × COLOR")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .tracking(1.4)
                Spacer()
                Text(look.name)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.paper)
                Button("完成") { showPalette = false }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.amber)
                    .padding(.leading, 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            ToneColorPaletteView(look: $look, locked: $paletteLocked)
                .padding(.horizontal, 12)

            if let thumb = lookStore.thumbnail(for: look) {
                Image(uiImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.horizontal, 16)
            }

            Spacer(minLength: 0)
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            lookStore.update(base: previewFeed.currentImage, ratio: ratio)
            lookStore.refresh(looks: [look], force: true)
        }
    }

    // MARK: - 拍摄

    private func takePhoto() {
        if settings.shutterSound {
            AudioServicesPlaySystemSound(1108)
        }

        var request = CaptureRequest.default
        request.body = cameraBody
        request.ratio = ratio
        request.look = look
        request.frame = frame
        request.hdr = hdr
        request.raw = raw
        request.ev = ev
        request.manual = engine.manual.enabled
        request.gridEnabled = settings.gridStyle != .none

        engine.capture(request: request) { result in
            guard let result else {
                showToast("拍摄失败")
                return
            }
            lastThumb = result.thumbnail
            Haptics.success()
            showToast("已保存 · \(result.exif.shutterText) · ISO \(result.exif.iso)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.18)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation(.easeIn(duration: 0.25)) {
                if toast == text { toast = nil }
            }
        }
    }

    private var toastLayer: some View {
        VStack {
            Spacer()
            if let toast {
                Text(toast)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.paper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.72))
                            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.6))
                    )
                    .padding(.bottom, 120)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - 权限

    private var permissionView: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.fill")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(Theme.muted)
            Text("需要相机权限")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.paper)
            Text("Hassle Kam 只在拍摄时使用相机，不联网、不上传任何照片。\n请到「设置 → 隐私与安全性 → 相机」里允许访问。")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button("打开系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Capsule().fill(Theme.amber))
        }
    }

    // MARK: - 小工具

    private var evText: String {
        if abs(ev) < 0.01 { return "0 EV" }
        return String(format: "%+.1f EV", ev)
    }

    private var exposureSummary: String {
        if engine.manual.enabled {
            var parts: [String] = []
            parts.append(engine.manual.isIsoManual ? "ISO \(Int(engine.manual.iso))" : "ISO A")
            parts.append(engine.manual.isShutterManual
                         ? CameraEngine.shutterText(seconds: engine.manual.shutterSeconds)
                         : "S A")
            if engine.manual.isWbManual { parts.append("\(Int(engine.manual.kelvin))K") }
            return parts.joined(separator: "  ")
        }
        return "AUTO · \(cameraBody.displayName)"
    }

    private var previewLooks: [Look] {
        var result: [Look] = [look]
        for candidate in LookLibrary.all where candidate.group == look.group && candidate.id != look.id {
            result.append(candidate)
            if result.count >= 7 { break }
        }
        return result
    }
}

// MARK: - 对焦框

struct FocusReticle: View {
    @State private var scale: CGFloat = 1.5

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .strokeBorder(Theme.amber.opacity(0.95), lineWidth: 1.2)
            .frame(width: 58, height: 58)
            .scaleEffect(scale)
            .onAppear {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.6)) { scale = 1 }
            }
    }
}
