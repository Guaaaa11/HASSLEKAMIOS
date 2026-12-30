//
//  CameraEngine.swift
//  HassleKam iOS
//
//  AVFoundation 相机引擎：会话配置、镜头发现与切换、手动曝光/白平衡/对焦、
//  多帧包围 HDR、RAW/DNG、拍摄与出片。
//
//  对应 Android 版里 Camera2 + CameraRouting + LensCalibration 的位置：
//  iOS 没有隐藏 camera ID、没有 vendor raw 管线，只能拿到 AVCaptureDevice。
//

import Foundation
import AVFoundation
import UIKit
import Combine

struct CapturedResult: Identifiable, Equatable {
    let id: UUID
    let thumbnail: UIImage
    let jpegURL: URL
    let dngURL: URL?
    let exif: PhotoExifInfo
    let createdAt: Date

    static func == (lhs: CapturedResult, rhs: CapturedResult) -> Bool {
        lhs.id == rhs.id
    }
}

final class CameraEngine: NSObject, ObservableObject {

    // MARK: 输出给 UI 的状态

    let session = AVCaptureSession()

    @Published private(set) var isRunning = false
    @Published private(set) var permissionDenied = false
    @Published var errorText: String?
    @Published var lenses: [LensOption] = []
    @Published var activeLensID: String = ""
    @Published var manual: ManualState = .default
    @Published var zoom: CGFloat = 1
    @Published var maxZoom: CGFloat = 1
    @Published var isoRange: ClosedRange<Float> = 25...3200
    @Published var shutterRange: ClosedRange<Double> = 1.0 / 8000.0 ... 1.0
    @Published var supportsRaw = false
    @Published var supportsBracket = false
    @Published var isCapturing = false
    @Published var lastCaptured: CapturedResult?
    @Published var captureTick = 0

    // MARK: 内部

    private let sessionQueue = DispatchQueue(label: "com.hasslekan.session")
    private let photoOutput = AVCapturePhotoOutput()
    private var deviceInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?
    private var activeDelegates: [AVCapturePhotoCaptureDelegate] = []

    // MARK: - 生命周期

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                if granted {
                    self.configureSession()
                } else {
                    DispatchQueue.main.async { self.permissionDenied = true }
                }
            }
        default:
            permissionDenied = true
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    // MARK: - 配置

    private func configureSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .inputPriority

            if !self.session.outputs.contains(self.photoOutput) {
                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                }
            }
            self.photoOutput.maxPhotoQualityPrioritization = .quality
            let bracketMax = self.photoOutput.maxBracketedCapturePhotoCount
            let rawAvailable = self.photoOutput.availableRawPhotoPixelFormatTypes.contains {
                AVCapturePhotoOutput.isBayerRAWPixelFormat($0)
            }

            let discovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
                mediaType: .video,
                position: .back
            )

            var options: [LensOption] = discovery.devices.map { device in
                let equiv = Self.equivalentFocalLength(device)
                return LensOption(id: device.uniqueID,
                                  displayName: String(format: "%.0fmm", equiv),
                                  focalLengthMM: equiv,
                                  rawFocalLength: device.focalLength,
                                  minZoom: device.minAvailableVideoZoomFactor,
                                  maxZoom: device.maxAvailableVideoZoomFactor,
                                  isVirtual: device.isVirtualDevice)
            }
            options.sort { $0.focalLengthMM < $1.focalLengthMM }

            // 默认选最接近 26mm 的主摄
            let preferred = options.min {
                abs($0.focalLengthMM - 26) < abs($1.focalLengthMM - 26)
            }

            var activated = false
            if let target = preferred,
               let device = discovery.devices.first(where: { $0.uniqueID == target.id }) {
                activated = self.activate(device: device)
            }
            if !activated, let device = discovery.devices.first {
                activated = self.activate(device: device)
            }

            self.session.commitConfiguration()

            DispatchQueue.main.async {
                self.lenses = options
                self.supportsRaw = rawAvailable
                self.supportsBracket = bracketMax >= 3
                if !activated {
                    self.errorText = "没有找到可用的后置摄像头"
                }
            }

            if self.session.canAddOutput(self.photoOutput), !self.session.isRunning {
                self.session.startRunning()
                DispatchQueue.main.async { self.isRunning = true }
            }
        }
    }

    /// 在当前 session（已 beginConfiguration）内切换设备
    @discardableResult
    private func activate(device: AVCaptureDevice) -> Bool {
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if let old = deviceInput {
                session.removeInput(old)
                deviceInput = nil
            }
            guard session.canAddInput(input) else {
                DispatchQueue.main.async { self.errorText = "无法接入 \(device.localizedName)" }
                return false
            }
            session.addInput(input)
            deviceInput = input
            currentDevice = device

            if let format = Self.bestFormat(for: device) {
                try device.lockForConfiguration()
                device.activeFormat = format
                device.unlockForConfiguration()
            }

            // 让照片输出按当前格式的最高静态分辨率出图
            let dims = device.activeFormat.supportedMaxPhotoDimensions
            if let maxDim = dims.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) {
                photoOutput.maxPhotoDimensions = maxDim
            }

            let format = device.activeFormat
            let isoMin = max(1, format.minISO)
            let isoMax = max(isoMin, format.maxISO)
            let shutterMin = max(CMTimeGetSeconds(format.minExposureDuration), 1.0 / 16000.0)
            let shutterMax = max(CMTimeGetSeconds(format.maxExposureDuration), shutterMin)
            let maxZ = min(max(device.maxAvailableVideoZoomFactor, 1), 12)

            DispatchQueue.main.async {
                self.activeLensID = device.uniqueID
                self.isoRange = isoMin...isoMax
                self.shutterRange = shutterMin...shutterMax
                self.maxZoom = maxZ
                self.zoom = 1
            }
            // 新镜头沿用当前手动参数
            applyManualStateOnQueue()
            return true
        } catch {
            DispatchQueue.main.async { self.errorText = "镜头切换失败：\(error.localizedDescription)" }
            return false
        }
    }

    private static func equivalentFocalLength(_ device: AVCaptureDevice) -> Double {
        let fov = Double(device.activeFormat.videoFieldOfView)
        guard fov > 1, fov < 179 else {
            // 兜底：按物理焦距与主摄比例估
            return Double(device.focalLength) * (26.0 / 5.7)
        }
        // 35mm 全画幅水平 36mm：f = 18 / tan(hFOV/2)
        return 18.0 / tan(fov * .pi / 180.0 / 2.0)
    }

    private static func bestFormat(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        var best: AVCaptureDevice.Format?
        var bestPixels = 0
        for format in device.formats {
            let dims = format.supportedMaxPhotoDimensions
            guard let maxDim = dims.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) else {
                continue
            }
            let pixels = Int(maxDim.width) * Int(maxDim.height)
            if pixels > bestPixels {
                bestPixels = pixels
                best = format
            }
        }
        return best ?? device.formats.first
    }

    // MARK: - 镜头 / 变焦

    func selectLens(id: String) {
        sessionQueue.async { [weak self] in
            guard let self, id != self.currentDevice?.uniqueID else { return }
            let discovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
                mediaType: .video,
                position: .back
            )
            guard let device = discovery.devices.first(where: { $0.uniqueID == id }) else { return }
            self.session.beginConfiguration()
            _ = self.activate(device: device)
            self.session.commitConfiguration()
        }
    }

    func setZoom(_ factor: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                let clamped = max(device.minAvailableVideoZoomFactor,
                                  min(factor, device.maxAvailableVideoZoomFactor))
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.zoom = clamped }
            } catch {
                print("zoom failed: \(error)")
            }
        }
    }

    // MARK: - 手动控制

    func applyManualState() {
        sessionQueue.async { [weak self] in
            self?.applyManualStateOnQueue()
        }
    }

    private func applyManualStateOnQueue() {
        guard let device = currentDevice else { return }
        let state = manual
        do {
            try device.lockForConfiguration()

            // 对焦
            if state.enabled, state.isFocusManual, device.isFocusModeSupported(.locked) {
                device.setFocusModeLocked(lensPosition: max(0, min(state.focusPosition, 1)), completionHandler: nil)
            } else if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
                device.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5)
            }

            // 曝光
            if state.enabled, device.isExposureModeSupported(.custom) {
                let format = device.activeFormat
                var iso = state.isIsoManual ? state.iso : device.iso
                iso = max(format.minISO, min(iso, format.maxISO))
                let seconds = state.isShutterManual
                    ? state.shutterSeconds
                    : CMTimeGetSeconds(device.exposureDuration)
                let clampedSeconds = max(CMTimeGetSeconds(format.minExposureDuration),
                                         min(seconds, CMTimeGetSeconds(format.maxExposureDuration)))
                let duration = CMTime(seconds: clampedSeconds, preferredTimescale: 1_000_000)
                device.setExposureModeCustom(duration: duration, iso: iso, completionHandler: nil)
            } else if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
                device.setExposureTargetBias(clampedBias(state.ev), completionHandler: nil)
            }

            // 白平衡
            if state.enabled, state.isWbManual, device.isWhiteBalanceModeSupported(.locked) {
                let temp = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                    temperature: max(2000, min(state.kelvin, 10000)),
                    tint: 0
                )
                var gains = device.deviceWhiteBalanceGains(for: temp)
                let cap = device.maxWhiteBalanceGain
                gains.redGain = min(max(gains.redGain, 1), cap)
                gains.greenGain = min(max(gains.greenGain, 1), cap)
                gains.blueGain = min(max(gains.blueGain, 1), cap)
                device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
            } else if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }

            device.unlockForConfiguration()
        } catch {
            print("apply manual failed: \(error)")
        }
    }

    private func clampedBias(_ value: Float) -> Float {
        max(-2, min(value, 2))
    }

    /// 点击对焦（devicePoint 为左上原点的 0–1 坐标）
    func focus(atDevicePoint point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                let clamped = CGPoint(x: max(0, min(point.x, 1)), y: max(0, min(point.y, 1)))
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus),
                   !self.manual.isFocusManual {
                    device.focusPointOfInterest = clamped
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose),
                   !self.manual.enabled {
                    device.exposurePointOfInterest = clamped
                    device.exposureMode = .autoExpose
                    device.setExposureTargetBias(self.clampedBias(self.manual.ev), completionHandler: nil)
                }
                device.unlockForConfiguration()
            } catch {
                print("focus failed: \(error)")
            }
        }
    }

    /// 锁定当前曝光 / 白平衡（相当于 AE/AF Lock）
    func lockExposure() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isExposureModeSupported(.locked) {
                    device.exposureMode = .locked
                }
                if device.isWhiteBalanceModeSupported(.locked) {
                    device.whiteBalanceMode = .locked
                }
                device.unlockForConfiguration()
            } catch {
                print("lock failed: \(error)")
            }
        }
    }

    // MARK: - 拍摄

    func capture(request: CaptureRequest, completion: ((CapturedResult?) -> Void)? = nil) {
        guard !isCapturing else { return }
        isCapturing = true
        Haptics.impact()

        let exif = makeExifInfo(request: request)
        let wantsBracket = request.hdr && supportsBracket && !manual.enabled

        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else {
                DispatchQueue.main.async {
                    self?.isCapturing = false
                    self?.errorText = "相机尚未就绪"
                }
                return
            }

            let rawFormat = self.photoOutput.availableRawPhotoPixelFormatTypes.first {
                AVCapturePhotoOutput.isBayerRAWPixelFormat($0)
            }
            let processedFormat: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.jpeg]

            let settings: AVCapturePhotoSettings
            if request.raw, let rawFormat {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawFormat,
                                                  processedFormat: processedFormat)
            } else {
                settings = AVCapturePhotoSettings(format: processedFormat)
            }
            settings.photoQualityPrioritization = .quality
            let dims = device.activeFormat.supportedMaxPhotoDimensions
            if let maxDim = dims.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) {
                settings.maxPhotoDimensions = maxDim
            }

            if wantsBracket {
                let bracket = AVCapturePhotoBracketSettings(
                    rawPixelFormatType: 0,
                    processedFormat: processedFormat,
                    bracketedSettings: [
                        AVCaptureAutoExposureBracketedStillImageSettings.exposureTargetBiasSettings(withBias: -2),
                        AVCaptureAutoExposureBracketedStillImageSettings.exposureTargetBiasSettings(withBias: 0),
                        AVCaptureAutoExposureBracketedStillImageSettings.exposureTargetBiasSettings(withBias: 2)
                    ]
                )
                bracket.photoQualityPrioritization = .balanced
                if let maxDim = dims.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) {
                    bracket.maxPhotoDimensions = maxDim
                }
                let delegate = BracketCaptureDelegate(expectedCount: 3) { [weak self] datas in
                    self?.handleCaptured(jpegFrames: datas, dng: nil, request: request, exif: exif, completion: completion)
                }
                self.retain(delegate)
                self.photoOutput.capturePhoto(with: bracket, delegate: delegate)
            } else {
                let delegate = SingleCaptureDelegate { [weak self] jpeg, dng in
                    self?.handleCaptured(jpegFrames: jpeg.map { [$0] } ?? [],
                                         dng: dng,
                                         request: request,
                                         exif: exif,
                                         completion: completion)
                }
                self.retain(delegate)
                self.photoOutput.capturePhoto(with: settings, delegate: delegate)
            }
        }
    }

    private func retain(_ delegate: AVCapturePhotoCaptureDelegate) {
        activeDelegates.append(delegate)
        if activeDelegates.count > 12 {
            activeDelegates.removeFirst(activeDelegates.count - 12)
        }
    }

    private func handleCaptured(jpegFrames: [Data],
                                dng: Data?,
                                request: CaptureRequest,
                                exif: PhotoExifInfo,
                                completion: ((CapturedResult?) -> Void)?) {
        if jpegFrames.isEmpty {
            DispatchQueue.main.async { [weak self] in
                self?.isCapturing = false
                self?.errorText = "拍摄失败：没有拿到图像数据"
                completion?(nil)
            }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let image = CapturePipeline.process(frames: jpegFrames, request: request, exif: exif)
            guard let image else {
                DispatchQueue.main.async {
                    self.isCapturing = false
                    self.errorText = "出片失败：图像处理错误"
                    completion?(nil)
                }
                return
            }
            let result = CaptureStore.shared.save(image: image, dng: dng, exif: exif)
            DispatchQueue.main.async {
                self.isCapturing = false
                if let result {
                    self.lastCaptured = result
                    self.captureTick += 1
                } else {
                    self.errorText = "保存失败"
                }
                completion?(result)
            }
        }
    }

    // MARK: - EXIF

    private func makeExifInfo(request: CaptureRequest) -> PhotoExifInfo {
        let device = currentDevice
        let focal = device.map { Self.equivalentFocalLength($0) } ?? 0
        let aperture = device.map { Double($0.lensAperture) } ?? 0
        var shutterSeconds = 0.0
        if manual.isShutterManual, manual.enabled {
            shutterSeconds = manual.shutterSeconds
        } else if let device {
            shutterSeconds = CMTimeGetSeconds(device.exposureDuration)
        }
        var iso = 0.0
        if manual.isIsoManual, manual.enabled {
            iso = Double(manual.iso)
        } else if let device {
            iso = Double(device.iso)
        }
        let lensName = lenses.first(where: { $0.id == activeLensID })?.displayName ?? "—"
        return PhotoExifInfo(
            cameraBody: "Hassle Kam · \(request.body.displayName)",
            deviceName: DeviceNaming.marketName(),
            lensName: lensName,
            focalLengthMM: focal,
            aperture: aperture,
            shutterText: Self.shutterText(seconds: shutterSeconds),
            iso: Int(iso.rounded()),
            dateText: Self.dateText(Date())
        )
    }

    static func shutterText(seconds: Double) -> String {
        guard seconds > 0 else { return "—" }
        if seconds >= 1 {
            return String(format: "%.1fs", seconds)
        }
        let denominator = Int((1.0 / seconds).rounded())
        return "1/\(denominator)s"
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy.MM.dd  HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 拍照代理

private final class SingleCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (Data?, Data?) -> Void
    private var finished = false

    init(completion: @escaping (Data?, Data?) -> Void) {
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        guard !finished else { return }
        finished = true
        if let error {
            print("capture error: \(error)")
            completion(nil, nil)
            return
        }
        // 双流拍摄时：fileDataRepresentation 是处理后的 JPEG，rawFileDataRepresentation 是 DNG
        // 只拍 RAW 时前者本身也是 DNG 数据，交给上层兜底
        let processed = photo.fileDataRepresentation()
        let raw = photo.rawFileDataRepresentation()
        completion(processed, raw)
    }
}

private final class BracketCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let expectedCount: Int
    private let completion: ([Data]) -> Void
    private var frames: [Data] = []

    init(expectedCount: Int, completion: @escaping ([Data]) -> Void) {
        self.expectedCount = expectedCount
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        if error == nil, let data = photo.fileDataRepresentation() {
            frames.append(data)
        }
        if frames.count >= expectedCount {
            let captured = frames
            frames = []
            completion(captured)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        // 少于预期（例如中途出错）也要交付，避免 UI 卡在「拍摄中」
        if !frames.isEmpty {
            let captured = frames
            frames = []
            completion(captured)
        }
    }
}
