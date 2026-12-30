//
//  SettingsView.swift
//  HassleKam iOS
//
//  设置：取景、拍摄、存储、LUT 管理、关于与能力自查。
//  对应 Android 版 Settings → DEVICE 的自检信息（这里是 iOS 版能力清单）。
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: CameraEngine
    @ObservedObject var lutLibrary: LUTLibrary
    @Environment(\.dismiss) private var dismiss

    @State private var showClearConfirm = false
    @State private var storageText = "计算中…"
    @State private var photoCount = 0

    var body: some View {
        NavigationStack {
            Form {
                Section("取景") {
                    Toggle("锁定竖拍界面", isOn: $settings.orientationLocked)
                    Picker("构图网格", selection: $settings.gridStyle) {
                        ForEach(GridStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    Toggle("水平参考线", isOn: $settings.levelIndicator)
                }

                Section("拍摄") {
                    Toggle("快门音效", isOn: $settings.shutterSound)
                    Toggle("默认多帧 HDR", isOn: $settings.defaultHDR)
                    Toggle("默认 RAW (DNG)", isOn: $settings.defaultRAW)
                }

                Section("存储") {
                    Toggle("同时存入系统照片", isOn: $settings.saveToSystemPhotos)
                    LabeledContent("本机图库", value: "\(photoCount) 张")
                    LabeledContent("占用空间", value: storageText)
                    Button("清空本机图库", role: .destructive) {
                        showClearConfirm = true
                    }
                }

                Section("自定义 LUT") {
                    if lutLibrary.looks.isEmpty {
                        Text("尚未导入").foregroundStyle(Theme.muted)
                    } else {
                        ForEach(lutLibrary.looks) { look in
                            HStack {
                                Text(look.name)
                                Spacer()
                                Button {
                                    lutLibrary.remove(look)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.red.opacity(0.8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Section("设备能力") {
                    LabeledContent("机型", value: DeviceNaming.marketName())
                    LabeledContent("后置镜头", value: engine.lenses.isEmpty
                                   ? "未检测"
                                   : engine.lenses.map(\.displayName).joined(separator: " / "))
                    LabeledContent("多帧包围 HDR", value: engine.supportsBracket ? "支持" : "不支持")
                    LabeledContent("RAW / DNG", value: engine.supportsRaw ? "支持" : "不支持")
                    LabeledContent("ISO 范围", value: "\(Int(engine.isoRange.lowerBound)) – \(Int(engine.isoRange.upperBound))")
                }

                Section("关于") {
                    LabeledContent("应用", value: "Hassle Kam iOS")
                    LabeledContent("版本", value: appVersion)
                    Text("这是依据 Hassle Kam（Android / Kotlin / Camera2）的功能集重写的 iOS 原生实现，不包含原项目的任何代码。Camera2 的隐藏 camera ID、vendor RAW 管线与 AGC 逐镜头校准在 iOS 上不存在，因此只保留用户可感知的能力。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear(perform: refreshStorage)
            .confirmationDialog("清空本机图库？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("全部删除", role: .destructive) {
                    for item in CaptureStore.shared.items() {
                        CaptureStore.shared.delete(item)
                    }
                    refreshStorage()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("只会删除 App 沙盒里的副本，系统「照片」里已保存的不受影响。")
            }
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func refreshStorage() {
        let store = CaptureStore.shared
        photoCount = store.count
        let bytes = store.storageBytes
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        storageText = formatter.string(fromByteCount: bytes)
    }
}
