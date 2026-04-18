import SwiftUI
import SwiftData

/// AI分析画面：自分のポスト / 他人のポスト をタブで切替。
/// - 自分：インポート済みの Post から選択して送信
/// - 他人：テキストエリアに貼り付け
/// Gemini 無料枠を守るため、同一本文に対する既存結果があれば再利用確認する。
struct AnalysisView: View {
    @Environment(\.modelContext) private var context

    /// 詳細画面から「このポストを分析」と遷移してきた場合の初期選択。
    var preselectedPost: Post? = nil

    @State private var selectedKind: AnalysisKind = .own
    @State private var selectedPost: Post?
    @State private var pastedText: String = ""

    @State private var isAnalyzing: Bool = false
    @State private var latestResult: AnalysisResult?
    @State private var errorMessage: String?

    @Query(sort: [SortDescriptor(\AnalysisResult.createdAt, order: .reverse)])
    private var history: [AnalysisResult]

    @Query private var settingsList: [AppSettings]
    private var settings: AppSettings? { settingsList.first }

    var body: some View {
        Form {
            Section {
                Picker("種別", selection: $selectedKind) {
                    ForEach(AnalysisKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            }

            if selectedKind == .own {
                ownSection
            } else {
                otherSection
            }

            Section {
                Button {
                    Task { await analyze() }
                } label: {
                    HStack {
                        if isAnalyzing { ProgressView().controlSize(.small) }
                        Text("AIで分析する").bold()
                        Spacer()
                    }
                }
                .disabled(!canAnalyze || isAnalyzing)
            } footer: {
                footerStatus
            }

            if let result = latestResult {
                Section("バズった理由") {
                    Text(result.reasonAnalysis)
                        .textSelection(.enabled)
                }
                Section("改善案") {
                    Text(result.improvementSuggestion)
                        .textSelection(.enabled)
                }
            }

            if let error = errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }

            if !history.isEmpty {
                Section("過去の分析結果") {
                    ForEach(history.prefix(20)) { r in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(r.kind.displayName)
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.secondary.opacity(0.15), in: Capsule())
                                Spacer()
                                Text(r.createdAt, format: .dateTime.month().day().hour().minute())
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(r.postContent)
                                .lineLimit(2)
                                .font(.callout)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { latestResult = r }
                    }
                    .onDelete { indexSet in
                        for i in indexSet {
                            context.delete(history[i])
                        }
                        try? context.save()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if let pre = preselectedPost {
                selectedKind = .own
                selectedPost = pre
            }
        }
    }

    // MARK: - Sections

    @Query(sort: [SortDescriptor(\Post.createdAt, order: .reverse)])
    private var posts: [Post]

    @ViewBuilder
    private var ownSection: some View {
        Section("分析するポストを選択") {
            if posts.isEmpty {
                Text("インポート済みのポストがありません。「インポート」タブから追加してください。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker("対象", selection: $selectedPost) {
                    Text("選択してください").tag(Post?.none)
                    ForEach(posts.prefix(100)) { post in
                        Text(post.content.prefix(40) + (post.content.count > 40 ? "…" : ""))
                            .tag(Post?.some(post))
                    }
                }
                if let selected = selectedPost {
                    Text(selected.content)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    @ViewBuilder
    private var otherSection: some View {
        Section("分析したい他人のポストを貼り付け") {
            TextEditor(text: $pastedText)
                .frame(minHeight: 140)
                .overlay(alignment: .topLeading) {
                    if pastedText.isEmpty {
                        Text("ここに他人のポスト本文を貼り付けてください")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 4)
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    // MARK: - Logic

    private var canAnalyze: Bool {
        switch selectedKind {
        case .own:   return selectedPost != nil
        case .other: return !pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var footerStatus: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !KeychainService.exists(.geminiAPIKey) {
                Label("Gemini APIキーが未設定です。設定画面から登録してください。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if let s = settings {
                Text("本日のGemini呼び出し: \(s.geminiCountToday) / \(GeminiService.dailyLimit)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func analyze() async {
        errorMessage = nil
        let content: String
        let sourceID: UUID?

        switch selectedKind {
        case .own:
            guard let post = selectedPost else { return }
            content = post.content
            sourceID = post.id
        case .other:
            content = pastedText.trimmingCharacters(in: .whitespacesAndNewlines)
            sourceID = nil
        }

        // 同一内容 + 同一種別の既存結果があれば再利用して API 呼び出しを節約。
        if let cached = history.first(where: { $0.postContent == content && $0.kind == selectedKind }) {
            latestResult = cached
            errorMessage = "同じ内容の分析が過去に存在したため、API呼び出しを省略して再表示しました。"
            return
        }

        isAnalyzing = true
        defer { isAnalyzing = false }

        let settingsInstance = AppSettings.current(in: context)

        do {
            let result = try await GeminiService.shared.analyze(post: content, kind: selectedKind, settings: settingsInstance)
            let record = AnalysisResult(
                postContent: content,
                kind: selectedKind,
                reasonAnalysis: result.reason,
                improvementSuggestion: result.improvement,
                createdAt: Date(),
                sourcePostID: sourceID
            )
            context.insert(record)
            try? context.save()
            latestResult = record
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
