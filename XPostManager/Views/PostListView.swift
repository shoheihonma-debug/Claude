import SwiftUI
import SwiftData

/// インポート済み（＋投稿履歴）のポスト一覧。
/// - キーワード検索
/// - いいね/保存/インプレッションの閾値フィルター
/// - 閾値設定シート
struct PostListView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: [SortDescriptor(\Post.createdAt, order: .reverse)])
    private var posts: [Post]

    @Query private var settingsList: [AppSettings]

    @State private var searchText: String = ""
    @State private var filterOn: Bool = false
    @State private var showingFilterSheet: Bool = false
    @State private var selectedPost: Post?

    private var settings: AppSettings? { settingsList.first }

    var body: some View {
        Group {
            if posts.isEmpty {
                ContentUnavailableView(
                    "ポストはまだありません",
                    systemImage: "tray",
                    description: Text("「インポート」タブから X のアーカイブCSVを読み込んでください。")
                )
            } else {
                List(selection: $selectedPost) {
                    ForEach(filteredPosts) { post in
                        NavigationLink(value: post) {
                            row(for: post)
                        }
                    }
                }
                .overlay {
                    if filteredPosts.isEmpty {
                        ContentUnavailableView.search
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "本文を検索")
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $filterOn) {
                    Label("バズのみ", systemImage: filterOn ? "flame.fill" : "flame")
                }
                .toggleStyle(.button)
            }
            ToolbarItem {
                Button {
                    showingFilterSheet = true
                } label: {
                    Label("閾値設定", systemImage: "slider.horizontal.3")
                }
            }
        }
        .sheet(isPresented: $showingFilterSheet) {
            FilterSettingsView()
                .frame(minWidth: 360, minHeight: 360)
        }
        .navigationDestination(for: Post.self) { post in
            PostDetailView(post: post)
        }
    }

    private var filteredPosts: [Post] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return posts.filter { post in
            if !keyword.isEmpty && !post.content.localizedCaseInsensitiveContains(keyword) {
                return false
            }
            if filterOn, let s = settings {
                let okLikes = post.likes >= s.likesThreshold
                let okBookmarks = post.bookmarks >= s.bookmarksThreshold
                let okImp = post.impressions >= s.impressionsThreshold
                // いずれかの閾値を超えればバズ扱い（OR）にする。
                // 仕様「それぞれの閾値を自由に設定」をどう取るかは解釈が分かれるが、
                // 「どれかがバズっていれば表示」のほうが実用的。
                if !(okLikes || okBookmarks || okImp) { return false }
            }
            return true
        }
    }

    @ViewBuilder
    private func row(for post: Post) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(post.content)
                .lineLimit(3)
            HStack(spacing: 12) {
                metric(icon: "heart", value: post.likes)
                metric(icon: "bookmark", value: post.bookmarks)
                metric(icon: "chart.bar", value: post.impressions)
                metric(icon: "arrow.2.squarepath", value: post.reposts)
                Spacer()
                Text(post.createdAt, format: .dateTime.year().month().day())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func metric(icon: String, value: Int) -> some View {
        Label(value.formatted(), systemImage: icon)
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

struct PostDetailView: View {
    let post: Post
    @Environment(\.modelContext) private var context

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(post.content)
                    .font(.body)
                    .textSelection(.enabled)

                if !post.mediaImages.isEmpty {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(Array(post.mediaImages.enumerated()), id: \.offset) { _, data in
                                if let image = ImageDataHelper.image(from: data) {
                                    image
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxHeight: 240)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }

                GroupBox("指標") {
                    VStack(alignment: .leading, spacing: 6) {
                        metricRow("いいね", post.likes)
                        metricRow("リポスト", post.reposts)
                        metricRow("返信", post.replies)
                        metricRow("ブックマーク", post.bookmarks)
                        metricRow("インプレッション", post.impressions)
                    }
                }

                GroupBox("情報") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("投稿日時: \(post.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        Text("種別: \(post.isFromArchive ? "アーカイブからインポート" : "アプリから投稿")")
                        if let url = post.externalURL, !url.isEmpty {
                            Text("URL: \(url)")
                                .textSelection(.enabled)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                HStack {
                    NavigationLink {
                        AnalysisView(preselectedPost: post)
                    } label: {
                        Label("このポストをAI分析", systemImage: "sparkles")
                    }
                    Spacer()
                    Button(role: .destructive) {
                        context.delete(post)
                        try? context.save()
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
                }
            }
            .padding()
        }
        .navigationTitle("ポスト詳細")
    }

    private func metricRow(_ name: String, _ value: Int) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value.formatted())
                .monospacedDigit()
        }
    }
}

struct FilterSettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsList: [AppSettings]

    @State private var likes: Int = 100
    @State private var bookmarks: Int = 10
    @State private var impressions: Int = 10_000

    var body: some View {
        Form {
            Section("バズ判定の閾値") {
                Stepper(value: $likes, in: 0...1_000_000, step: 10) {
                    HStack {
                        Label("いいね数", systemImage: "heart")
                        Spacer()
                        Text(likes.formatted()).monospacedDigit()
                    }
                }
                Stepper(value: $bookmarks, in: 0...1_000_000, step: 5) {
                    HStack {
                        Label("ブックマーク数", systemImage: "bookmark")
                        Spacer()
                        Text(bookmarks.formatted()).monospacedDigit()
                    }
                }
                Stepper(value: $impressions, in: 0...100_000_000, step: 1_000) {
                    HStack {
                        Label("インプレッション数", systemImage: "chart.bar")
                        Spacer()
                        Text(impressions.formatted()).monospacedDigit()
                    }
                }
            } footer: {
                Text("いずれか1つでも閾値以上ならバズ扱いとして表示します。")
                    .font(.caption)
            }

            Section {
                Button("保存") {
                    save()
                    dismiss()
                }
                .bold()
            }
        }
        .formStyle(.grouped)
        .navigationTitle("閾値設定")
        .onAppear(perform: load)
    }

    private func load() {
        let s = AppSettings.current(in: context)
        likes = s.likesThreshold
        bookmarks = s.bookmarksThreshold
        impressions = s.impressionsThreshold
    }

    private func save() {
        let s = AppSettings.current(in: context)
        s.likesThreshold = likes
        s.bookmarksThreshold = bookmarks
        s.impressionsThreshold = impressions
        try? context.save()
    }
}
