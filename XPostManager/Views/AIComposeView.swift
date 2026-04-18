import SwiftUI
import SwiftData

/// AIによるポスト作成支援。
/// 3ステップ:
///   1. 方向性を入力 or 分析結果から自動提案 → テーマ候補を取得
///   2. テーマを選択 → 投稿文を生成
///   3. そのまま ComposeView に引き渡して投稿
struct AIComposeView: View {
    @Environment(\.modelContext) private var context

    @State private var direction: String = ""
    @State private var themeCandidates: [String] = []
    @State private var selectedTheme: String?
    @State private var draft: String = ""
    @State private var isBusy: Bool = false
    @State private var errorMessage: String?
    @State private var navigateToCompose: Bool = false

    @Query(sort: [SortDescriptor(\AnalysisResult.createdAt, order: .reverse)])
    private var analyses: [AnalysisResult]

    @Query private var settingsList: [AppSettings]
    private var settings: AppSettings? { settingsList.first }

    var body: some View {
        Form {
            Section("Step 1: テーマ候補を取得") {
                TextField("方向性・キーワード（例: プロダクト開発、SwiftUIのTips）", text: $direction, axis: .vertical)
                    .lineLimit(2...5)

                HStack {
                    Button {
                        Task { await proposeFromDirection() }
                    } label: {
                        Label("この方向性で提案", systemImage: "lightbulb")
                    }
                    .disabled(direction.trimmingCharacters(in: .whitespaces).isEmpty || isBusy)

                    Button {
                        Task { await proposeFromAnalyses() }
                    } label: {
                        Label("分析結果から自動提案", systemImage: "sparkles")
                    }
                    .disabled(isBusy)
                }
                .buttonStyle(.bordered)
            }

            if !themeCandidates.isEmpty {
                Section("Step 2: テーマを選ぶ") {
                    ForEach(themeCandidates, id: \.self) { theme in
                        Button {
                            selectedTheme = theme
                            Task { await generateDraft(for: theme) }
                        } label: {
                            HStack {
                                Image(systemName: selectedTheme == theme ? "largecircle.fill.circle" : "circle")
                                Text(theme)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                    }
                }
            }

            if !draft.isEmpty || isBusy && selectedTheme != nil {
                Section("Step 3: 生成された投稿文") {
                    if isBusy && draft.isEmpty {
                        HStack { ProgressView(); Text("生成中…") }
                    } else {
                        TextEditor(text: $draft)
                            .frame(minHeight: 120)
                        HStack {
                            Text("\(draft.count) / 280")
                                .font(.caption)
                                .foregroundStyle(draft.count > 280 ? .red : .secondary)
                            Spacer()
                            Button {
                                if let theme = selectedTheme {
                                    Task { await generateDraft(for: theme) }
                                }
                            } label: {
                                Label("作り直す", systemImage: "arrow.clockwise")
                            }
                            .disabled(isBusy || selectedTheme == nil)

                            Button {
                                stageForCompose()
                            } label: {
                                Label("この内容を投稿画面で開く", systemImage: "square.and.pencil")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
            }

            if let error = errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }

            Section {
                EmptyView()
            } footer: {
                if let s = settings {
                    Text("本日のGemini呼び出し: \(s.geminiCountToday) / \(GeminiService.dailyLimit)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationDestination(isPresented: $navigateToCompose) {
            ComposePrefilledView(initialText: draft)
        }
    }

    // MARK: - Actions

    private func proposeFromDirection() async {
        guard !direction.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isBusy = true; defer { isBusy = false }
        errorMessage = nil
        let s = AppSettings.current(in: context)
        do {
            themeCandidates = try await GeminiService.shared.proposeThemes(direction: direction, settings: s)
            selectedTheme = nil
            draft = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func proposeFromAnalyses() async {
        isBusy = true; defer { isBusy = false }
        errorMessage = nil
        let s = AppSettings.current(in: context)
        do {
            themeCandidates = try await GeminiService.shared.suggestThemes(from: Array(analyses), settings: s)
            selectedTheme = nil
            draft = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func generateDraft(for theme: String) async {
        isBusy = true; defer { isBusy = false }
        errorMessage = nil
        let s = AppSettings.current(in: context)
        do {
            draft = try await GeminiService.shared.draftPost(
                theme: theme,
                extraContext: direction.isEmpty ? nil : direction,
                settings: s
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func stageForCompose() {
        navigateToCompose = true
    }
}

/// `AIComposeView` から遷移してきたときに、本文をプレフィルした状態で
/// ComposeView を開くためのラッパー。
struct ComposePrefilledView: View {
    let initialText: String
    var body: some View {
        PrefilledComposeFormView(initialText: initialText)
            .navigationTitle("生成文を投稿")
    }
}

private struct PrefilledComposeFormView: View {
    @Environment(\.modelContext) private var context
    @State private var body_: String
    @State private var images: [Data] = []
    @State private var scheduleEnabled = false
    @State private var scheduledDate = Date().addingTimeInterval(3600)
    @State private var isSending = false
    @State private var alertText: String?

    init(initialText: String) {
        _body_ = State(initialValue: initialText)
    }

    var body: some View {
        Form {
            Section("本文") {
                TextEditor(text: $body_)
                    .frame(minHeight: 180)
                Text("\(body_.count) / 280")
                    .font(.caption)
                    .foregroundStyle(body_.count > 280 ? .red : .secondary)
            }

            Section("画像") {
                ImageAttachmentPicker(imageDatas: $images)
            }

            Section("送信タイミング") {
                Toggle("予約投稿にする", isOn: $scheduleEnabled)
                if scheduleEnabled {
                    DatePicker("送信日時", selection: $scheduledDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                }
            }

            Section {
                Button {
                    Task { await submit() }
                } label: {
                    HStack {
                        if isSending { ProgressView().controlSize(.small) }
                        Text(scheduleEnabled ? "予約する" : "いますぐ投稿").bold()
                        Spacer()
                    }
                }
                .disabled(body_.trimmingCharacters(in: .whitespaces).isEmpty || body_.count > 280 || isSending)
            }

            if let text = alertText {
                Section {
                    Text(text)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func submit() async {
        isSending = true; defer { isSending = false }
        let text = body_.trimmingCharacters(in: .whitespacesAndNewlines)

        if scheduleEnabled {
            let sp = ScheduledPost(content: text, scheduledDate: scheduledDate, mediaImages: images)
            context.insert(sp)
            try? context.save()
            alertText = "予約しました。"
            return
        }

        do {
            var mediaIDs: [String] = []
            for image in images.prefix(4) {
                let id = try await XAPIService.shared.uploadImage(image)
                mediaIDs.append(id)
            }
            _ = try await XAPIService.shared.postTweet(text: text, mediaIDs: mediaIDs)

            let post = Post(content: text, createdAt: Date(), isFromArchive: false, mediaImages: images)
            context.insert(post)
            try? context.save()
            alertText = "投稿しました。"
        } catch {
            alertText = "失敗: \(error.localizedDescription)"
        }
    }
}
