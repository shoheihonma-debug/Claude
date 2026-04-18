import SwiftUI
import SwiftData

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case compose
    case scheduled
    case archive
    case analyze
    case aiCompose
    case importCSV
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compose:    return "投稿を作成"
        case .scheduled:  return "予約投稿"
        case .archive:    return "ポスト一覧"
        case .analyze:    return "AI分析"
        case .aiCompose:  return "AI作成支援"
        case .importCSV:  return "インポート"
        case .settings:   return "設定"
        }
    }

    var systemImage: String {
        switch self {
        case .compose:    return "square.and.pencil"
        case .scheduled:  return "clock"
        case .archive:    return "tray.full"
        case .analyze:    return "sparkles.rectangle.stack"
        case .aiCompose:  return "wand.and.stars"
        case .importCSV:  return "square.and.arrow.down"
        case .settings:   return "gearshape"
        }
    }
}

struct ContentView: View {
    @State private var selection: AppSection? = .compose

    var body: some View {
        #if os(macOS)
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            detail
                .frame(minWidth: 520, minHeight: 480)
        }
        #else
        // iPhone / iPad はタブ（iPad はサイドバー風のタブになる）。
        TabView(selection: Binding(
            get: { selection ?? .compose },
            set: { selection = $0 }
        )) {
            ForEach(AppSection.allCases) { section in
                NavigationStack {
                    destinationView(for: section)
                        .navigationTitle(section.title)
                }
                .tabItem { Label(section.title, systemImage: section.systemImage) }
                .tag(section)
            }
        }
        #endif
    }

    private var sidebar: some View {
        List(AppSection.allCases, selection: $selection) { section in
            NavigationLink(value: section) {
                Label(section.title, systemImage: section.systemImage)
            }
        }
        .navigationTitle("X投稿マネージャー")
    }

    @ViewBuilder
    private var detail: some View {
        if let selection {
            destinationView(for: selection)
                .navigationTitle(selection.title)
        } else {
            ContentUnavailableView("メニューを選択してください", systemImage: "sidebar.left")
        }
    }

    @ViewBuilder
    private func destinationView(for section: AppSection) -> some View {
        switch section {
        case .compose:   ComposeView()
        case .scheduled: ScheduledPostsView()
        case .archive:   PostListView()
        case .analyze:   AnalysisView()
        case .aiCompose: AIComposeView()
        case .importCSV: ImportView()
        case .settings:  SettingsView()
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Post.self, ScheduledPost.self, AnalysisResult.self, AppSettings.self], inMemory: true)
}
