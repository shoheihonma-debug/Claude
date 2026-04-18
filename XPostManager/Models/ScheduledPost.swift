import Foundation
import SwiftData

enum ScheduledPostStatus: String, Codable, CaseIterable {
    case pending    // 投稿待機中
    case posting    // 送信処理中
    case posted     // 送信完了
    case failed     // 送信失敗

    var displayName: String {
        switch self {
        case .pending: return "待機中"
        case .posting: return "送信中"
        case .posted:  return "投稿済み"
        case .failed:  return "失敗"
        }
    }
}

/// 予約投稿（単発・スレッドの両方）。
/// CloudKit 同期のため各プロパティはデフォルト値を持つ。
///
/// スレッドの場合は `threadBody` に 2 番目以降のポスト本文を順番通りに格納する。
@Model
final class ScheduledPost {
    var id: UUID = UUID()

    /// 先頭ポストの本文。
    var content: String = ""

    /// スレッドの 2 番目以降の本文。空なら単発ポスト。
    var threadBody: [String] = []

    /// 送信予定時刻。
    var scheduledDate: Date = Date()

    /// ステータスを String で保持（SwiftData + CloudKit の enum 非対応回避）。
    var statusRaw: String = ScheduledPostStatus.pending.rawValue

    var status: ScheduledPostStatus {
        get { ScheduledPostStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    /// 失敗時のエラーメッセージ。
    var errorMessage: String?

    /// 実際に投稿が完了した日時。
    var postedAt: Date?

    /// 先頭ポストに添付する画像データ（最大4枚）。
    var mediaImages: [Data] = []

    var isThread: Bool { !threadBody.isEmpty }

    /// スレッド全体を配列として取得する。
    var allBodies: [String] {
        [content] + threadBody
    }

    init(
        id: UUID = UUID(),
        content: String = "",
        threadBody: [String] = [],
        scheduledDate: Date = Date(),
        status: ScheduledPostStatus = .pending,
        errorMessage: String? = nil,
        postedAt: Date? = nil,
        mediaImages: [Data] = []
    ) {
        self.id = id
        self.content = content
        self.threadBody = threadBody
        self.scheduledDate = scheduledDate
        self.statusRaw = status.rawValue
        self.errorMessage = errorMessage
        self.postedAt = postedAt
        self.mediaImages = mediaImages
    }
}
