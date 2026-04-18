import SwiftUI
import SwiftData

/// 予約投稿の一覧と手動送信・削除・再試行。
struct ScheduledPostsView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: [SortDescriptor(\ScheduledPost.scheduledDate)])
    private var posts: [ScheduledPost]

    @State private var sendingID: UUID?

    var body: some View {
        Group {
            if posts.isEmpty {
                ContentUnavailableView(
                    "予約投稿はありません",
                    systemImage: "clock",
                    description: Text("「投稿を作成」タブから予約投稿を登録できます。")
                )
            } else {
                List {
                    ForEach(posts) { post in
                        row(for: post)
                    }
                    .onDelete(perform: delete)
                }
            }
        }
    }

    @ViewBuilder
    private func row(for post: ScheduledPost) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(post.status.displayName, systemImage: icon(for: post.status))
                    .font(.caption)
                    .foregroundStyle(color(for: post.status))
                Spacer()
                Text(post.scheduledDate, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(post.content)
                .lineLimit(3)

            if post.isThread {
                Text("スレッド全 \(post.allBodies.count) ポスト")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let err = post.errorMessage, !err.isEmpty {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                if post.status == .pending || post.status == .failed {
                    Button {
                        Task { await sendNow(post) }
                    } label: {
                        if sendingID == post.id {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(post.status == .failed ? "再試行" : "いますぐ送信", systemImage: "paperplane")
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(sendingID != nil)
                }
                Spacer()
                if post.status != .posted {
                    Button(role: .destructive) {
                        context.delete(post)
                        try? context.save()
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func sendNow(_ post: ScheduledPost) async {
        sendingID = post.id
        defer { sendingID = nil }

        post.status = .posting
        try? context.save()

        do {
            var mediaIDs: [String] = []
            for image in post.mediaImages.prefix(4) {
                let id = try await XAPIService.shared.uploadImage(image)
                mediaIDs.append(id)
            }
            if post.isThread {
                _ = try await XAPIService.shared.postThread(bodies: post.allBodies, mediaIDsForFirst: mediaIDs)
            } else {
                _ = try await XAPIService.shared.postTweet(text: post.content, mediaIDs: mediaIDs)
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

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            context.delete(posts[index])
        }
        try? context.save()
    }

    private func icon(for status: ScheduledPostStatus) -> String {
        switch status {
        case .pending: return "clock"
        case .posting: return "paperplane"
        case .posted:  return "checkmark.circle.fill"
        case .failed:  return "exclamationmark.triangle.fill"
        }
    }

    private func color(for status: ScheduledPostStatus) -> Color {
        switch status {
        case .pending: return .secondary
        case .posting: return .blue
        case .posted:  return .green
        case .failed:  return .red
        }
    }
}
