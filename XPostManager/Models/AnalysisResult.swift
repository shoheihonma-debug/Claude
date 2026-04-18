import Foundation
import SwiftData

enum AnalysisKind: String, Codable, CaseIterable {
    case own      // 自分のインポート済みポスト
    case other    // 他人のポスト（貼り付け）

    var displayName: String {
        switch self {
        case .own:   return "自分のポスト"
        case .other: return "他人のポスト"
        }
    }
}

/// Gemini による分析結果を永続化するモデル。
/// 同じポストを再分析する API 呼び出しを避けるため、SwiftData に保存する。
@Model
final class AnalysisResult {
    var id: UUID = UUID()

    /// 分析対象のポスト本文（スナップショット）。
    var postContent: String = ""

    /// 種別（自分 / 他人）。
    var kindRaw: String = AnalysisKind.own.rawValue

    var kind: AnalysisKind {
        get { AnalysisKind(rawValue: kindRaw) ?? .own }
        set { kindRaw = newValue.rawValue }
    }

    /// バズった理由の解析。
    var reasonAnalysis: String = ""

    /// 改善案。
    var improvementSuggestion: String = ""

    /// 生成日時。
    var createdAt: Date = Date()

    /// 紐付く `Post` の id（分析対象が自分のインポートポストの場合）。
    var sourcePostID: UUID?

    init(
        id: UUID = UUID(),
        postContent: String = "",
        kind: AnalysisKind = .own,
        reasonAnalysis: String = "",
        improvementSuggestion: String = "",
        createdAt: Date = Date(),
        sourcePostID: UUID? = nil
    ) {
        self.id = id
        self.postContent = postContent
        self.kindRaw = kind.rawValue
        self.reasonAnalysis = reasonAnalysis
        self.improvementSuggestion = improvementSuggestion
        self.createdAt = createdAt
        self.sourcePostID = sourcePostID
    }
}
