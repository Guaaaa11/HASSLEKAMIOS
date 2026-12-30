//
//  GalleryView.swift
//  HassleKam iOS
//
//  本机图库：读取 App 沙盒内的出片，支持查看、分享、删除。
//  （系统「照片」里的副本由系统相册负责。）
//

import SwiftUI

struct GalleryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var items: [CaptureItem] = []
    @State private var selected: CaptureItem?
    @State private var isLoading = true

    private let columns = [
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                if isLoading {
                    ProgressView().tint(Theme.muted)
                } else if items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(Theme.muted)
                        Text("还没有照片")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 4) {
                            ForEach(items) { item in
                                Button {
                                    selected = item
                                } label: {
                                    cell(item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                    }
                }
            }
            .navigationTitle("图库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task { await load() }
            .sheet(item: $selected) { item in
                CaptureDetailView(item: item) {
                    Task { await load() }
                }
            }
        }
    }

    private func cell(_ item: CaptureItem) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Color.black
            if item.thumbnail.size.width > 1 {
                Image(uiImage: item.thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(Theme.muted)
            }

            if item.dngURL != nil {
                Text("RAW")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Theme.amber)
                    .cornerRadius(3)
                    .padding(4)
            }
        }
        .aspectRatio(1, contentMode: .fill)
        .clipped()
    }

    private func load() async {
        isLoading = true
        let loaded = await Task.detached(priority: .userInitiated) {
            CaptureStore.shared.items()
        }.value
        await MainActor.run {
            items = loaded
            isLoading = false
        }
    }
}

struct CaptureDetailView: View {
    let item: CaptureItem
    var onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var fullImage: UIImage?
    @State private var showDeleteConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if let fullImage {
                    Image(uiImage: fullImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    ShareLink(item: item.url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    Spacer()
                    Button {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red.opacity(0.9))
                    }
                }
            }
            .task {
                let url = item.url
                let image = await Task.detached(priority: .userInitiated) {
                    UIImage(contentsOfFile: url.path)
                }.value
                await MainActor.run { fullImage = image }
            }
            .confirmationDialog("删除这张照片？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    CaptureStore.shared.delete(item)
                    onDeleted()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }
}
