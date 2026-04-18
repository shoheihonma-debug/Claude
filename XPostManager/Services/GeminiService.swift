import Foundation
import SwiftData

enum GeminiError: LocalizedError {
    case missingAPIKey
    case rateLimitReached
    case invalidResponse
    case http(Int, String)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Gemini APIキーが設定されていません。設定画面から登録してください。"
        case .rateLimitReached:
            return "本日の呼び出し上限に達しました（無料枠の目安は1日20回）。"
        case .invalidResponse:
            return "Gemini からの応答を解釈できませんでした。"
        case .http(let code, let body):
            return "Gemini API エラー (HTTP \(code)): \(body)"
        case .transport(let err):
            return "通信エラー: \(err.localizedDescription)"
        }
    }
}

/// Gemini 2.5 Flash を呼ぶ最小限のクライアント。
/// 無料枠（1日20回程度）を前提に、連打防止と日次カウンタで保護する。
@MainActor
final class GeminiService {
    static let shared = GeminiService()
    private init() {}

    /// 無料枠保護のための1日あたりソフトリミット。
    static let dailyLimit = 20

    /// 同一の呼び出しを短時間に連続送信しないためのクールダウン秒数。
    static let cooldownSeconds: TimeInterval = 2

    private let model = "gemini-2.5-flash"

    // MARK: - Public helpers

    /// 自分のポスト / 他人のポスト のどちらにも使える分析。
    func analyze(post content: String, kind: AnalysisKind, settings: AppSettings) async throws -> (reason: String, improvement: String) {
        let prompt = Self.analysisPrompt(for: content, kind: kind)
        let raw = try await send(prompt: prompt, settings: settings)
        return Self.splitAnalysis(raw)
    }

    /// 既存の分析結果から「バズりそうなテーマ」を複数提案する。
    func suggestThemes(from analyses: [AnalysisResult], settings: AppSettings) async throws -> [String] {
        let joined = analyses.prefix(10).map {
            "・" + $0.postContent.prefix(140) + "\n  → " + $0.reasonAnalysis.prefix(200)
        }.joined(separator: "\n")

        let prompt = """
        以下は過去に反響のあったポストと、その分析結果の一部です。
        \(joined.isEmpty ? "（まだ分析結果はありません。一般的にバズりやすい題材を提案してください）" : joined)

        これらの傾向を踏まえ、これから投稿するとバズる可能性が高いテーマを5つ、日本語で簡潔に提案してください。
        出力はテーマのみを改行区切りで返してください。番号や記号は不要です。
        """

        let raw = try await send(prompt: prompt, settings: settings)
        return raw
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// ユーザー入力（方向性・キーワード）から具体的なテーマ案を複数生成する。
    func proposeThemes(direction: String, settings: AppSettings) async throws -> [String] {
        let prompt = """
        次の方向性・キーワードに合う、Xでバズりそうな具体的なポストテーマを5つ提案してください。
        方向性: \(direction)

        出力は日本語で、テーマのみを改行区切りで返してください。番号や記号は不要です。
        """
        let raw = try await send(prompt: prompt, settings: settings)
        return raw
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// 選ばれたテーマから実際の投稿文を生成する。
    func draftPost(theme: String, extraContext: String?, settings: AppSettings) async throws -> String {
        let prompt = """
        以下のテーマでXに投稿する文章を1つ作成してください。
        テーマ: \(theme)
        \(extraContext.map { "補足: \($0)" } ?? "")

        制約:
        - 280文字以内
        - 日本語で、親しみやすく具体的に
        - ハッシュタグは最大2個まで（不要なら付けない）
        - 絵文字は内容に合えば使用可
        - 出力は投稿本文のみ。前置きや説明は不要
        """
        return try await send(prompt: prompt, settings: settings).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Core request

    private func send(prompt: String, settings: AppSettings) async throws -> String {
        guard let apiKey = KeychainService.load(.geminiAPIKey), !apiKey.isEmpty else {
            throw GeminiError.missingAPIKey
        }

        try checkRateLimit(settings: settings)

        var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "temperature": 0.8,
                "maxOutputTokens": 1024
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw GeminiError.transport(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GeminiError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let snippet = String(data: data, encoding: .utf8) ?? ""
            throw GeminiError.http(http.statusCode, snippet)
        }

        settings.lastGeminiRequestAt = Date()
        bumpDailyCount(settings: settings)

        return try Self.extractText(from: data)
    }

    // MARK: - Rate limit / daily counter

    private func checkRateLimit(settings: AppSettings) throws {
        if let last = settings.lastGeminiRequestAt,
           Date().timeIntervalSince(last) < Self.cooldownSeconds {
            // 連打防止。アプリ側でも UI ロックするが念のため。
            throw GeminiError.transport(NSError(
                domain: "Gemini",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "短時間に連続して呼び出されました。少し待ってから再度実行してください。"]
            ))
        }

        resetDailyCountIfNeeded(settings: settings)

        if settings.geminiCountToday >= Self.dailyLimit {
            throw GeminiError.rateLimitReached
        }
    }

    private func resetDailyCountIfNeeded(settings: AppSettings) {
        let today = Calendar.current.startOfDay(for: Date())
        let stored = Calendar.current.startOfDay(for: settings.geminiCountDate)
        if stored < today {
            settings.geminiCountDate = today
            settings.geminiCountToday = 0
        }
    }

    private func bumpDailyCount(settings: AppSettings) {
        resetDailyCountIfNeeded(settings: settings)
        settings.geminiCountToday += 1
    }

    // MARK: - Parsing

    private static func extractText(from data: Data) throws -> String {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw GeminiError.invalidResponse
        }
        let text = parts.compactMap { $0["text"] as? String }.joined()
        return text
    }

    private static func analysisPrompt(for content: String, kind: AnalysisKind) -> String {
        let who = (kind == .own) ? "自分のポスト" : "他ユーザーのポスト"
        return """
        次は\(who)です。内容を日本語で分析してください。

        ポスト:
        \"\"\"
        \(content)
        \"\"\"

        下記の2セクションに分けて、それぞれ具体的に記述してください。
        セクションの見出しはこの表記を厳守してください。

        ## バズった理由
        - 箇条書きで3〜5点

        ## 改善案
        - 箇条書きで3〜5点、次回投稿に活かせる具体的アクションを含める
        """
    }

    private static func splitAnalysis(_ raw: String) -> (String, String) {
        // "## バズった理由" と "## 改善案" で分割。見出しが無ければ全文を reason 側に入れる。
        let reasonMark = "## バズった理由"
        let improvementMark = "## 改善案"

        if let rr = raw.range(of: reasonMark),
           let ir = raw.range(of: improvementMark) {
            let reason = raw[rr.upperBound..<ir.lowerBound]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let improvement = raw[ir.upperBound...]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (reason, improvement)
        }
        return (raw.trimmingCharacters(in: .whitespacesAndNewlines), "")
    }
}
