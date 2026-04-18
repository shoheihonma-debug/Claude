import Foundation
import SwiftData

/// ユーザー設定（フィルター閾値など）を CloudKit で同期するためのモデル。
/// APIキーはここではなく Keychain に保存する。
///
/// シングルトンとして運用するため `AppSettings.current(in:)` で取得する。
@Model
final class AppSettings {
    var id: UUID = UUID()

    /// バズ判定：いいね数の下限。
    var likesThreshold: Int = 100

    /// バズ判定：ブックマーク数の下限。
    var bookmarksThreshold: Int = 10

    /// バズ判定：インプレッション数の下限。
    var impressionsThreshold: Int = 10_000

    /// Gemini への連続呼び出しを抑制するための最終リクエスト時刻。
    var lastGeminiRequestAt: Date?

    /// その日の Gemini 呼び出し回数（シンプルなカウンタ、日付跨ぎでリセット）。
    var geminiCountToday: Int = 0

    /// 上記カウンタの基準日（YYYY-MM-DD を Date で保持）。
    var geminiCountDate: Date = Date.distantPast

    init(
        id: UUID = UUID(),
        likesThreshold: Int = 100,
        bookmarksThreshold: Int = 10,
        impressionsThreshold: Int = 10_000
    ) {
        self.id = id
        self.likesThreshold = likesThreshold
        self.bookmarksThreshold = bookmarksThreshold
        self.impressionsThreshold = impressionsThreshold
    }

    /// アプリ内唯一の AppSettings を取得する。存在しなければ生成する。
    @MainActor
    static func current(in context: ModelContext) -> AppSettings {
        let descriptor = FetchDescriptor<AppSettings>()
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let new = AppSettings()
        context.insert(new)
        try? context.save()
        return new
    }
}
