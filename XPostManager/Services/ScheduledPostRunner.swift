import Foundation
import SwiftData

/// 予約投稿の自動送信を担当するバックグラウンドランナー。
///
/// アプリ起動中、一定間隔で `ScheduledPost` を走査し、
/// `scheduledDate <= now` かつ `status == .pending` のものを X API 経由で送信する。
///
/// 注意:
///   真の意味でのバックグラウンド送信（アプリ未起動時）には
///   BackgroundTasks 等が必要だが、ここでは「アプリ起動中に指定時刻へ届いたら送信」
///   というシンプルなモデルにしている。UI からもその旨を明示する。
@MainActor
final class ScheduledPostRunner: ObservableObject {
    static let shared = ScheduledPostRunner()

    private var timer: Timer?
    private weak var container: ModelContainer?

    /// チェック間隔（秒）。30秒単位でのずれは許容する。
    private let interval: TimeInterval = 30

    private init() {}

    func start(container: ModelContainer) {
        self.container = container
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // 起動直後も一度チェック。
        Task { @MainActor in
            await self.tick()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() async {
        guard let container else { return }
        let context = container.mainContext

        let now = Date()
        let descriptor = FetchDescriptor<ScheduledPost>(
            predicate: #Predicate { $0.statusRaw == "pending" && $0.scheduledDate <= now },
            sortBy: [SortDescriptor(\.scheduledDate)]
        )

        guard let due = try? context.fetch(descriptor), !due.isEmpty else { return }

        for post in due {
            await send(post: post, context: context)
        }
    }

    private func send(post: ScheduledPost, context: ModelContext) async {
        post.status = .posting
        try? context.save()

        do {
            // 先頭ポストの画像をアップロード。
            var mediaIDs: [String] = []
            for image in post.mediaImages.prefix(4) {
                let id = try await XAPIService.shared.uploadImage(image)
                mediaIDs.append(id)
            }

            if post.isThread {
                _ = try await XAPIService.shared.postThread(
                    bodies: post.allBodies,
                    mediaIDsForFirst: mediaIDs
                )
            } else {
                _ = try await XAPIService.shared.postTweet(
                    text: post.content,
                    mediaIDs: mediaIDs
                )
            }

            post.status = .posted
            post.postedAt = Date()
            post.errorMessage = nil
        } catch {
            post.status = .failed
            post.errorMessage = error.localizedDescription
        }

        try? context.save()
    }
}
