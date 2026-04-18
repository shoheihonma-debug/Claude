import SwiftUI
import SwiftData

/// 投稿作成画面。
/// - 単発 / スレッド の切り替え
/// - 画像添付（最大4枚、先頭ポストのみ）
/// - 今すぐ投稿 / 予約投稿
struct ComposeView: View {
    @Environment(\.modelContext) private var context

    @State private var bodies: [String] = [""]
    @State private var images: [Data] = []
    @State private var isThread: Bool = false
    @State private var scheduleEnabled: Bool = false
    @State private var scheduledDate: Date = Date().addingTimeInterval(60 * 60) // 1時間後
    @State private var isSending: Bool = false
    @State private var alert: AlertContent?

    private struct AlertContent: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    var body: some View {
        Form {
            Section("内容") {
                Toggle("スレッドとして投稿", isOn: $isThread)
                    .onChange(of: isThread) { _, newValue in
                        if !newValue {
                            // スレッド OFF にしたら 2 番目以降を破棄。
                            if bodies.count > 1 {
                                bodies = [bodies.first ?? ""]
                            }
                        } else if bodies.count == 1 {
                            bodies.append("")
                        }
                    }

                ForEach(bodies.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(bodies.count > 1 ? "ポスト \(index + 1)" : "本文")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(bodies[index].count) / 280")
                                .font(.caption2)
                                .foregroundStyle(bodies[index].count > 280 ? .red : .secondary)
                        }
                        TextEditor(text: $bodies[index])
                            .frame(minHeight: 110)
                            .overlay(alignment: .topLeading) {
                                if bodies[index].isEmpty {
                                    Text(index == 0 ? "いまどうしてる？" : "続きを書く…")
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                        .allowsHitTesting(false)
                                }
                            }
                        if bodies.count > 1 {
                            HStack {
                                Spacer()
                                if index == bodies.count - 1 {
                                    Button {
                                        bodies.append("")
                                    } label: {
                                        Label("ポストを追加", systemImage: "plus.circle")
                                    }
                                }
                                if bodies.count > 2 {
                                    Button(role: .destructive) {
                                        bodies.remove(at: index)
                                    } label: {
                                        Label("削除", systemImage: "minus.circle")
                                    }
                                }
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                    }
                }
            }

            Section("画像（先頭ポストのみ）") {
                ImageAttachmentPicker(imageDatas: $images)
            }

            Section("送信タイミング") {
                Toggle("予約投稿にする", isOn: $scheduleEnabled)
                if scheduleEnabled {
                    DatePicker(
                        "送信日時",
                        selection: $scheduledDate,
                        in: Date()...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    Text("アプリが起動している間に指定時刻を迎えると自動送信されます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    Task { await submit() }
                } label: {
                    HStack {
                        if isSending { ProgressView().controlSize(.small) }
                        Text(scheduleEnabled ? "予約する" : "いますぐ投稿")
                            .bold()
                        Spacer()
                    }
                }
                .disabled(!canSubmit || isSending)
            } footer: {
                if !KeychainService.exists(.xBearerToken) {
                    Label("X APIのトークンが未設定です。設定画面から登録してください。", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .alert(item: $alert) { a in
            Alert(title: Text(a.title), message: Text(a.message), dismissButton: .default(Text("OK")))
        }
    }

    private var canSubmit: Bool {
        guard bodies.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return false }
        return !bodies.contains(where: { $0.count > 280 })
    }

    private func submit() async {
        isSending = true
        defer { isSending = false }

        let trimmed = bodies.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let first = trimmed.first else { return }

        if scheduleEnabled {
            let sp = ScheduledPost(
                content: first,
                threadBody: isThread ? Array(trimmed.dropFirst()) : [],
                scheduledDate: scheduledDate,
                status: .pending,
                mediaImages: images
            )
            context.insert(sp)
            try? context.save()
            reset()
            alert = .init(title: "予約しました", message: "送信日時までアプリを起動したままにしてください。")
            return
        }

        // 即時投稿
        do {
            var mediaIDs: [String] = []
            for image in images.prefix(4) {
                let id = try await XAPIService.shared.uploadImage(image)
                mediaIDs.append(id)
            }

            if isThread && trimmed.count > 1 {
                _ = try await XAPIService.shared.postThread(
                    bodies: trimmed,
                    mediaIDsForFirst: mediaIDs
                )
            } else {
                _ = try await XAPIService.shared.postTweet(text: first, mediaIDs: mediaIDs)
            }

            // 投稿履歴としてローカルにも保存。
            let post = Post(
                content: first,
                createdAt: Date(),
                isFromArchive: false,
                mediaImages: images
            )
            context.insert(post)
            try? context.save()

            reset()
            alert = .init(title: "投稿しました", message: "Xへの送信が完了しました。")
        } catch {
            alert = .init(title: "投稿に失敗しました", message: error.localizedDescription)
        }
    }

    private func reset() {
        bodies = [""]
        images = []
        isThread = false
        scheduleEnabled = false
        scheduledDate = Date().addingTimeInterval(60 * 60)
    }
}

#Preview {
    ComposeView()
        .modelContainer(for: [Post.self, ScheduledPost.self, AnalysisResult.self, AppSettings.self], inMemory: true)
}
