import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// X 公式アーカイブ（または互換 CSV）のインポート画面。
struct ImportView: View {
    @Environment(\.modelContext) private var context

    @State private var isPicking: Bool = false
    @State private var previewRows: [CSVImporter.ParsedRow] = []
    @State private var statusMessage: String?
    @State private var isSaving: Bool = false
    @State private var importedCount: Int = 0
    @State private var skippedCount: Int = 0

    @Query(sort: [SortDescriptor(\Post.createdAt, order: .reverse)])
    private var existingPosts: [Post]

    var body: some View {
        Form {
            Section("CSVファイルを選択") {
                Button {
                    isPicking = true
                } label: {
                    Label("CSVを開く", systemImage: "doc.badge.plus")
                }

                Text("X のアーカイブ（tweets.csv）または、以下の列を含む互換CSVに対応しています。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("対応列: id / text / created_at / favorite_count / retweet_count / reply_count / bookmark_count / impression_count / url")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if !previewRows.isEmpty {
                Section("プレビュー（先頭5件）") {
                    ForEach(previewRows.prefix(5).indices, id: \.self) { idx in
                        let row = previewRows[idx]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.text).lineLimit(3)
                            HStack(spacing: 10) {
                                Label("\(row.likes)", systemImage: "heart")
                                Label("\(row.bookmarks)", systemImage: "bookmark")
                                Label("\(row.impressions)", systemImage: "chart.bar")
                                Spacer()
                                Text(row.createdAt, format: .dateTime.year().month().day())
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                    Text("全 \(previewRows.count) 件")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button {
                        Task { await saveAll() }
                    } label: {
                        HStack {
                            if isSaving { ProgressView().controlSize(.small) }
                            Text("\(previewRows.count) 件をインポート").bold()
                            Spacer()
                        }
                    }
                    .disabled(isSaving)
                    Button(role: .destructive) {
                        previewRows = []
                        statusMessage = nil
                    } label: { Text("プレビューをクリア") }
                }
            }

            if importedCount > 0 || skippedCount > 0 {
                Section("結果") {
                    HStack { Text("新規追加"); Spacer(); Text("\(importedCount)") }
                    HStack { Text("スキップ（重複）"); Spacer(); Text("\(skippedCount)") }
                }
            }

            if let statusMessage {
                Section { Text(statusMessage) }
            }
        }
        .formStyle(.grouped)
        .fileImporter(
            isPresented: $isPicking,
            allowedContentTypes: [UTType.commaSeparatedText, UTType(filenameExtension: "csv") ?? .plainText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    loadFile(url)
                }
            case .failure(let error):
                statusMessage = "選択に失敗しました: \(error.localizedDescription)"
            }
        }
    }

    private func loadFile(_ url: URL) {
        do {
            let rows = try CSVImporter.parse(fileURL: url)
            previewRows = rows
            statusMessage = "\(rows.count) 件を読み込みました。下部のボタンからインポートしてください。"
            importedCount = 0
            skippedCount = 0
        } catch {
            statusMessage = "読み込み失敗: \(error.localizedDescription)"
            previewRows = []
        }
    }

    private func saveAll() async {
        isSaving = true
        defer { isSaving = false }

        // 重複判定用に既存の (createdAt, content先頭) セットを構築。
        let existingKeys = Set(existingPosts.map { key(content: $0.content, date: $0.createdAt) })

        var added = 0
        var skipped = 0
        for row in previewRows {
            let k = key(content: row.text, date: row.createdAt)
            if existingKeys.contains(k) {
                skipped += 1
                continue
            }
            let post = Post(
                content: row.text,
                createdAt: row.createdAt,
                likes: row.likes,
                reposts: row.reposts,
                replies: row.replies,
                bookmarks: row.bookmarks,
                impressions: row.impressions,
                isFromArchive: true,
                externalURL: row.url
            )
            context.insert(post)
            added += 1

            // 大量データ対応: 定期的に保存してメモリ消費を抑える。
            if added % 200 == 0 {
                try? context.save()
            }
        }
        try? context.save()

        importedCount = added
        skippedCount = skipped
        statusMessage = "インポート完了: \(added) 件追加 / \(skipped) 件スキップ"
        previewRows = []
    }

    private func key(content: String, date: Date) -> String {
        let prefix = content.prefix(40)
        let ts = Int(date.timeIntervalSince1970)
        return "\(ts)|\(prefix)"
    }
}
