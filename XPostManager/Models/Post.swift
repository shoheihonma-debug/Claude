import Foundation
import SwiftData

/// X上で公開済みの（または過去に公開されていた）ポストを表すモデル。
/// CSVインポート経由のデータと、アプリから直接投稿したデータの両方を保持する。
///
/// CloudKit同期のため、すべてのプロパティはデフォルト値を持つか Optional とする。
@Model
final class Post {
    // CloudKit 同期では `.unique` 属性が使えないため、UUID 自体の衝突回避に頼る。
    var id: UUID = UUID()

    var content: String = ""
    var createdAt: Date = Date()

    var likes: Int = 0
    var reposts: Int = 0
    var replies: Int = 0
    var bookmarks: Int = 0
    var impressions: Int = 0

    /// CSVインポート由来のデータか、アプリからの新規投稿か。
    var isFromArchive: Bool = false

    /// ユーザーがスターを付けたなどのお気に入りフラグ。
    var isFavorite: Bool = false

    /// X上のツイートURL（分かれば）。
    var externalURL: String?

    /// 添付画像のバイナリ（最大4枚、各5MB想定）。
    var mediaImages: [Data] = []

    init(
        id: UUID = UUID(),
        content: String = "",
        createdAt: Date = Date(),
        likes: Int = 0,
        reposts: Int = 0,
        replies: Int = 0,
        bookmarks: Int = 0,
        impressions: Int = 0,
        isFromArchive: Bool = false,
        isFavorite: Bool = false,
        externalURL: String? = nil,
        mediaImages: [Data] = []
    ) {
        self.id = id
        self.content = content
        self.createdAt = createdAt
        self.likes = likes
        self.reposts = reposts
        self.replies = replies
        self.bookmarks = bookmarks
        self.impressions = impressions
        self.isFromArchive = isFromArchive
        self.isFavorite = isFavorite
        self.externalURL = externalURL
        self.mediaImages = mediaImages
    }
}
