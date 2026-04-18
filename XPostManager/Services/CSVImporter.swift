import Foundation

/// X（旧Twitter）公式アーカイブまたは互換 CSV のインポーター。
///
/// 公式アーカイブは JS（`tweets.js`）形式だが、
/// 本アプリではユーザーが変換した CSV を対象とする。
/// 以下の列を自動検出する（順不同・列名の日本語/英語どちらも可）。
///
/// 想定列名（大小文字・空白無視）:
/// - tweet_id / id / ツイートID
/// - full_text / text / 本文
/// - created_at / ツイート日時 / 投稿日時
/// - favorite_count / likes / いいね / いいね数
/// - retweet_count / reposts / リポスト / リポスト数
/// - reply_count / replies / 返信数
/// - bookmark_count / bookmarks / ブックマーク / 保存数
/// - impression_count / impressions / インプレッション / インプレッション数
/// - url / ツイートURL
struct CSVImporter {

    struct ParsedRow {
        let tweetID: String?
        let text: String
        let createdAt: Date
        let likes: Int
        let reposts: Int
        let replies: Int
        let bookmarks: Int
        let impressions: Int
        let url: String?
    }

    enum ImportError: LocalizedError {
        case emptyFile
        case missingTextColumn
        case readFailed(Error)

        var errorDescription: String? {
            switch self {
            case .emptyFile: return "CSVが空、またはヘッダー行のみでした。"
            case .missingTextColumn: return "本文の列（text / full_text / 本文）が見つかりませんでした。"
            case .readFailed(let err): return "読み込みに失敗しました: \(err.localizedDescription)"
            }
        }
    }

    static func parse(fileURL: URL) throws -> [ParsedRow] {
        let data: Data
        do {
            // セキュリティスコープドブックマーク対応（macOSでユーザー選択ファイル）。
            let didStart = fileURL.startAccessingSecurityScopedResource()
            defer { if didStart { fileURL.stopAccessingSecurityScopedResource() } }
            data = try Data(contentsOf: fileURL)
        } catch {
            throw ImportError.readFailed(error)
        }

        let text = Self.decodeText(from: data)
        return try parse(text: text)
    }

    static func parse(text: String) throws -> [ParsedRow] {
        let rows = Self.splitCSV(text)
        guard rows.count >= 2 else { throw ImportError.emptyFile }

        let header = rows[0].map { normalize($0) }
        guard let textIndex = firstIndex(in: header, keys: ["full_text", "text", "本文", "tweet"]) else {
            throw ImportError.missingTextColumn
        }

        let idIndex = firstIndex(in: header, keys: ["tweet_id", "id", "ツイートid"])
        let dateIndex = firstIndex(in: header, keys: ["created_at", "ツイート日時", "投稿日時", "日時"])
        let likesIndex = firstIndex(in: header, keys: ["favorite_count", "likes", "like_count", "いいね", "いいね数", "お気に入り"])
        let repostsIndex = firstIndex(in: header, keys: ["retweet_count", "reposts", "repost_count", "リポスト", "リポスト数", "rt"])
        let repliesIndex = firstIndex(in: header, keys: ["reply_count", "replies", "返信", "返信数"])
        let bookmarksIndex = firstIndex(in: header, keys: ["bookmark_count", "bookmarks", "ブックマーク", "ブックマーク数", "保存", "保存数"])
        let impressionsIndex = firstIndex(in: header, keys: ["impression_count", "impressions", "インプレッション", "インプレッション数", "表示回数"])
        let urlIndex = firstIndex(in: header, keys: ["url", "tweet_url", "ツイートurl", "link"])

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let formatterNoFraction = ISO8601DateFormatter()
        let twitterLegacy = DateFormatter()
        twitterLegacy.locale = Locale(identifier: "en_US_POSIX")
        twitterLegacy.dateFormat = "EEE MMM dd HH:mm:ss Z yyyy" // "Wed Jun 25 18:25:50 +0000 2023"
        let jpFormatter = DateFormatter()
        jpFormatter.locale = Locale(identifier: "ja_JP_POSIX")
        jpFormatter.dateFormat = "yyyy/MM/dd HH:mm:ss"

        var results: [ParsedRow] = []
        results.reserveCapacity(rows.count - 1)

        for i in 1..<rows.count {
            let cols = rows[i]
            guard cols.count > textIndex else { continue }
            let body = cols[textIndex]
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }

            let createdAt: Date = {
                guard let idx = dateIndex, idx < cols.count else { return Date() }
                let raw = cols[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                if let d = formatter.date(from: raw) { return d }
                if let d = formatterNoFraction.date(from: raw) { return d }
                if let d = twitterLegacy.date(from: raw) { return d }
                if let d = jpFormatter.date(from: raw) { return d }
                // epoch秒？
                if let v = TimeInterval(raw), v > 0 { return Date(timeIntervalSince1970: v) }
                return Date()
            }()

            let row = ParsedRow(
                tweetID: idIndex.flatMap { cols.indices.contains($0) ? cols[$0] : nil },
                text: body,
                createdAt: createdAt,
                likes: intAt(cols, likesIndex),
                reposts: intAt(cols, repostsIndex),
                replies: intAt(cols, repliesIndex),
                bookmarks: intAt(cols, bookmarksIndex),
                impressions: intAt(cols, impressionsIndex),
                url: urlIndex.flatMap { cols.indices.contains($0) ? cols[$0] : nil }
            )
            results.append(row)
        }
        return results
    }

    // MARK: - Helpers

    private static func intAt(_ cols: [String], _ idx: Int?) -> Int {
        guard let idx, cols.indices.contains(idx) else { return 0 }
        let cleaned = cols[idx].replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Int(cleaned) ?? 0
    }

    private static func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
         .replacingOccurrences(of: " ", with: "")
         .lowercased()
    }

    private static func firstIndex(in header: [String], keys: [String]) -> Int? {
        for key in keys.map({ $0.lowercased() }) {
            if let i = header.firstIndex(where: { $0.contains(key) }) {
                return i
            }
        }
        return nil
    }

    /// UTF-8 → ダメなら Shift_JIS を試す（X公式アーカイブはUTF-8だが、手動変換の保険）。
    private static func decodeText(from data: Data) -> String {
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .shiftJIS) { return s }
        return String(decoding: data, as: UTF8.self)
    }

    /// シンプルな CSV パーサ。ダブルクォート囲み、" " エスケープ、CRLF / LF 両対応。
    private static func splitCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var current: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.makeIterator()

        while let ch = iterator.next() {
            if inQuotes {
                if ch == "\"" {
                    // 次が " ならエスケープ、そうでなければクォート終了。
                    if let peek = iterator.next() {
                        if peek == "\"" {
                            field.append("\"")
                        } else {
                            inQuotes = false
                            // peek を再処理する必要があるため簡易的に評価。
                            if peek == "," {
                                current.append(field); field = ""
                            } else if peek == "\n" {
                                current.append(field); field = ""
                                rows.append(current); current = []
                            } else if peek == "\r" {
                                // CRLF の可能性。次の LF を消費。
                                current.append(field); field = ""
                                rows.append(current); current = []
                                if let next = iterator.next(), next != "\n" {
                                    field.append(next)
                                }
                            } else {
                                field.append(peek)
                            }
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else {
                switch ch {
                case "\"":
                    inQuotes = true
                case ",":
                    current.append(field); field = ""
                case "\r":
                    // CR は次の LF とまとめる。LF が来なかった場合も行末扱い。
                    current.append(field); field = ""
                    rows.append(current); current = []
                    if let peek = iterator.next(), peek != "\n" {
                        // 次文字は通常文字。フィールド先頭として処理。
                        if peek == "," {
                            current.append("")
                        } else {
                            field.append(peek)
                        }
                    }
                case "\n":
                    current.append(field); field = ""
                    rows.append(current); current = []
                default:
                    field.append(ch)
                }
            }
        }

        // 末尾の残り。
        if !field.isEmpty || !current.isEmpty {
            current.append(field)
            rows.append(current)
        }
        return rows
    }
}
