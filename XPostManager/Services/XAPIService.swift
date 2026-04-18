import Foundation

enum XAPIError: LocalizedError {
    case missingToken
    case invalidResponse
    case http(Int, String)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .missingToken:
            return "X APIのアクセストークンが設定されていません。設定画面から登録してください。"
        case .invalidResponse:
            return "X API からの応答を解釈できませんでした。"
        case .http(let code, let body):
            return "X API エラー (HTTP \(code)): \(body)"
        case .transport(let err):
            return "通信エラー: \(err.localizedDescription)"
        }
    }
}

/// X (Twitter) API v2 の投稿専用クライアント。
///
/// 無料プランでは投稿 (`POST /2/tweets`) とメディアアップロードのみサポート。
/// 本実装はシンプルさを優先し、OAuth 2.0 の User Access Token（または
/// アプリケーション権限の Bearer Token）を Keychain から読み出して使用する。
struct XAPIService {
    static let shared = XAPIService()
    private init() {}

    // MARK: - Public

    /// 単発ポストを送信し、作成されたツイートのIDを返す。
    func postTweet(text: String, replyTo inReplyTo: String? = nil, mediaIDs: [String] = []) async throws -> String {
        guard let token = KeychainService.load(.xBearerToken), !token.isEmpty else {
            throw XAPIError.missingToken
        }

        var payload: [String: Any] = ["text": text]
        if let reply = inReplyTo {
            payload["reply"] = ["in_reply_to_tweet_id": reply]
        }
        if !mediaIDs.isEmpty {
            payload["media"] = ["media_ids": mediaIDs]
        }

        var request = URLRequest(url: URL(string: "https://api.twitter.com/2/tweets")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await perform(request)
        guard let http = response as? HTTPURLResponse else {
            throw XAPIError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let snippet = String(data: data, encoding: .utf8) ?? ""
            throw XAPIError.http(http.statusCode, snippet)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let inner = json["data"] as? [String: Any],
              let id = inner["id"] as? String else {
            throw XAPIError.invalidResponse
        }
        return id
    }

    /// スレッドを連続投稿。返り値は各ポストのIDの配列。
    func postThread(bodies: [String], mediaIDsForFirst: [String] = []) async throws -> [String] {
        var ids: [String] = []
        for (index, text) in bodies.enumerated() {
            let mediaIDs = (index == 0) ? mediaIDsForFirst : []
            let replyTo = ids.last
            let id = try await postTweet(text: text, replyTo: replyTo, mediaIDs: mediaIDs)
            ids.append(id)
        }
        return ids
    }

    /// 画像をアップロードし media_id を返す。
    /// v1.1 `media/upload` を使用（X API v2 の無料プランでもメディアアップロードは可）。
    func uploadImage(_ data: Data) async throws -> String {
        guard let token = KeychainService.load(.xBearerToken), !token.isEmpty else {
            throw XAPIError.missingToken
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: URL(string: "https://upload.twitter.com/1.1/media/upload.json")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"media\"; filename=\"image.png\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/png\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (responseData, response) = try await perform(request)
        guard let http = response as? HTTPURLResponse else {
            throw XAPIError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let snippet = String(data: responseData, encoding: .utf8) ?? ""
            throw XAPIError.http(http.statusCode, snippet)
        }

        guard let json = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any] else {
            throw XAPIError.invalidResponse
        }
        // `media_id_string` が推奨（64bit整数問題回避）。
        if let idString = json["media_id_string"] as? String { return idString }
        if let id = json["media_id"] as? NSNumber { return id.stringValue }
        throw XAPIError.invalidResponse
    }

    // MARK: - Private

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(for: request)
        } catch {
            throw XAPIError.transport(error)
        }
    }
}
