import SwiftUI
import SwiftData

@main
struct XPostManagerApp: App {

    /// CloudKit 同期を有効にした ModelContainer。
    /// スキーマは手動列挙（SwiftData + CloudKit は全モデル明示が安全）。
    let container: ModelContainer = {
        let schema = Schema([
            Post.self,
            ScheduledPost.self,
            AnalysisResult.self,
            AppSettings.self
        ])
        let config = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .private("iCloud.com.example.XPostManager")
        )
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // CloudKit が有効でない（開発中の署名未設定など）場合はローカルのみで継続。
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
            do {
                return try ModelContainer(for: schema, configurations: [fallback])
            } catch {
                fatalError("ModelContainer の初期化に失敗しました: \(error)")
            }
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .task {
                    // 予約投稿ランナーを起動。
                    ScheduledPostRunner.shared.start(container: container)
                }
        }
        .modelContainer(container)

        #if os(macOS)
        Settings {
            SettingsView()
                .modelContainer(container)
                .frame(minWidth: 520, minHeight: 420)
        }
        #endif
    }
}
