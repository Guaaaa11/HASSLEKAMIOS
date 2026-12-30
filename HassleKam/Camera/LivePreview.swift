//
//  LivePreview.swift
//  HassleKam iOS
//
//  1) CameraPreview：AVCaptureVideoPreviewLayer 的低延迟取景（对焦坐标可直接换算）
//  2) LookPreviewFeed：一路低分辨率视频帧，用于「实时调色缩略图」
//  3) LookPreviewStore：把当前画面按每个 Look 渲染成小图，供滤镜条/色板展示
//

import SwiftUI
import AVFoundation
import CoreImage
import ImageIO
import QuartzCore
import UIKit

// MARK: - 取景

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// (取景层内坐标, 设备归一化坐标)
    var onTap: ((CGPoint, CGPoint) -> Void)? = nil

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill

        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)

        context.coordinator.onTap = onTap
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        context.coordinator.onTap = onTap
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        var onTap: ((CGPoint, CGPoint) -> Void)?

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? PreviewContainerView else { return }
            let point = gesture.location(in: view)
            let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: point)
            onTap?(point, devicePoint)
        }
    }
}

final class PreviewContainerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

// MARK: - 低分辨率帧源

final class LookPreviewFeed: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {

    /// 每拿到一帧可用小图就 +1，UI 可据此刷新
    @Published private(set) var frameTick = 0

    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "com.hasslekan.lookpreview")
    private let lock = NSLock()
    private var latestImage: CGImage?
    private var lastTime: CFTimeInterval = 0
    private var attached = false

    func attach(to session: AVCaptureSession) {
        guard !attached else { return }
        attached = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        if session.canAddOutput(output) {
            session.addOutput(output)
        }
        session.commitConfiguration()
    }

    var currentImage: CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return latestImage
    }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let now = CACurrentMediaTime()
        guard now - lastTime > 0.22 else { return }   // ~4.5 fps 足够做缩略预览
        lastTime = now

        // 视频帧是传感器横向，旋转到竖拍再缩放
        let oriented = CIImage(cvPixelBuffer: buffer).oriented(.right)
        let small = LookRenderer.resize(oriented, longEdge: 720)
        guard let cg = LookRenderer.makeCGImage(from: small) else { return }

        lock.lock()
        latestImage = cg
        lock.unlock()

        DispatchQueue.main.async {
            self.frameTick &+= 1
        }
    }
}

// MARK: - 调色缩略图缓存

final class LookPreviewStore: ObservableObject {

    @Published private(set) var thumbnails: [String: UIImage] = [:]

    private let workQueue = DispatchQueue(label: "com.hasslekan.lookthumbs", qos: .userInitiated)
    private var baseImage: CGImage?
    private var ratio: FrameRatio = .fourThree
    private var lastRefresh: CFTimeInterval = 0
    private var isRendering = false

    func update(base: CGImage?, ratio: FrameRatio) {
        self.baseImage = base
        self.ratio = ratio
    }

    /// 生成/刷新一组 Look 的缩略图；节流，避免拖动色板时把 GPU 打满
    func refresh(looks: [Look], force: Bool = false) {
        guard let base = baseImage, !isRendering else { return }
        let now = CACurrentMediaTime()
        if !force && now - lastRefresh < 0.9 { return }
        lastRefresh = now
        isRendering = true

        let targetRatio = ratio
        workQueue.async { [weak self] in
            guard let self else { return }
            let source = CIImage(cgImage: base)
            var rendered: [String: UIImage] = [:]
            for look in looks {
                if let image = CapturePipeline.preview(from: source, look: look, ratio: targetRatio, longEdge: 360) {
                    rendered[look.id] = image
                }
            }
            DispatchQueue.main.async {
                self.thumbnails.merge(rendered) { _, new in new }
                self.isRendering = false
            }
        }
    }

    func thumbnail(for look: Look) -> UIImage? {
        thumbnails[look.id]
    }

    /// 按需渲染单张预览（滤镜面板的大图用它，避免缓存一堆大图）
    func render(_ look: Look, longEdge: CGFloat = 720, completion: @escaping (UIImage?) -> Void) {
        guard let base = baseImage else {
            completion(nil)
            return
        }
        let targetRatio = ratio
        workQueue.async {
            let source = CIImage(cgImage: base)
            let image = CapturePipeline.preview(from: source, look: look, ratio: targetRatio, longEdge: longEdge)
            DispatchQueue.main.async { completion(image) }
        }
    }
}
