import SwiftUI
import PhotosUI

/// 複数プラットフォームで画像を最大4枚まで追加するためのボタン＋プレビュー。
/// iOS / macOS は `PhotosPicker`（macOS 13+ / iOS 16+）に統一。
struct ImageAttachmentPicker: View {
    @Binding var imageDatas: [Data]
    var maxCount: Int = 4

    @State private var selected: [PhotosPickerItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                PhotosPicker(
                    selection: $selected,
                    maxSelectionCount: maxCount,
                    matching: .images
                ) {
                    Label("画像を追加", systemImage: "photo.on.rectangle.angled")
                }

                if !imageDatas.isEmpty {
                    Button(role: .destructive) {
                        imageDatas.removeAll()
                        selected = []
                    } label: {
                        Label("すべて削除", systemImage: "trash")
                    }
                    .buttonStyle(.borderless)
                }

                Spacer()
                Text("\(imageDatas.count) / \(maxCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !imageDatas.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(imageDatas.enumerated()), id: \.offset) { index, data in
                            if let image = ImageDataHelper.image(from: data) {
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 88, height: 88)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(alignment: .topTrailing) {
                                        Button {
                                            imageDatas.remove(at: index)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .symbolRenderingMode(.palette)
                                                .foregroundStyle(.white, .black.opacity(0.6))
                                                .padding(4)
                                        }
                                        .buttonStyle(.plain)
                                    }
                            }
                        }
                    }
                }
            }
        }
        .onChange(of: selected) { _, items in
            Task {
                var loaded: [Data] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        loaded.append(data)
                    }
                }
                if !loaded.isEmpty {
                    let combined = (imageDatas + loaded)
                    imageDatas = Array(combined.prefix(maxCount))
                }
                selected = []
            }
        }
    }
}
