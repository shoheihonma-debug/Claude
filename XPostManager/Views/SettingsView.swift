import SwiftUI
import SwiftData

/// API キー設定、閾値設定へのリンク、CloudKit/Gemini 利用状況の表示。
struct SettingsView: View {
    @Environment(\.modelContext) private var context

    @State private var geminiKey: String = ""
    @State private var xToken: String = ""
    @State private var showGeminiKey = false
    @State private var showXToken = false
    @State private var statusText: String?
    @State private var showingFilterSheet = false

    @Query private var settingsList: [AppSettings]
    private var settings: AppSettings? { settingsList.first }

    var body: some View {
        Form {
            Section("Gemini APIキー") {
                HStack {
                    if showGeminiKey {
                        TextField("AIza...", text: $geminiKey)
                    } else {
                        SecureField("AIza...", text: $geminiKey)
                    }
                    Button {
                        showGeminiKey.toggle()
                    } label: {
                        Image(systemName: showGeminiKey ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.borderless)
                }
                HStack {
                    Button("保存") { saveGemini() }
                        .disabled(geminiKey.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button(role: .destructive) {
                        KeychainService.delete(.geminiAPIKey)
                        geminiKey = ""
                    } label: { Text("削除") }
                }
            } footer: {
                Text("Google AI Studio で取得した APIキーを入力してください。iCloud Keychain で他端末にも同期されます。")
                    .font(.caption)
            }

            Section("X API アクセストークン") {
                HStack {
                    if showXToken {
                        TextField("OAuth 2.0 User Access Token など", text: $xToken)
                    } else {
                        SecureField("OAuth 2.0 User Access Token など", text: $xToken)
                    }
                    Button {
                        showXToken.toggle()
                    } label: {
                        Image(systemName: showXToken ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.borderless)
                }
                HStack {
                    Button("保存") { saveX() }
                        .disabled(xToken.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button(role: .destructive) {
                        KeychainService.delete(.xBearerToken)
                        xToken = ""
                    } label: { Text("削除") }
                }
            } footer: {
                Text("X API の無料プランは投稿のみ対応です。読み取り（自分の過去ポスト取得）はCSVインポートから行ってください。")
                    .font(.caption)
            }

            if let s = settings {
                Section("利用状況") {
                    HStack {
                        Text("本日のGemini呼び出し")
                        Spacer()
                        Text("\(s.geminiCountToday) / \(GeminiService.dailyLimit)")
                            .monospacedDigit()
                    }
                    if let last = s.lastGeminiRequestAt {
                        HStack {
                            Text("最終呼び出し")
                            Spacer()
                            Text(last, format: .dateTime.month().day().hour().minute())
                        }
                    }
                }

                Section("バズ判定の閾値") {
                    Button {
                        showingFilterSheet = true
                    } label: {
                        HStack {
                            Label("閾値を変更", systemImage: "slider.horizontal.3")
                            Spacer()
                            Text("♡\(s.likesThreshold)  ⭐\(s.bookmarksThreshold)  📊\(s.impressionsThreshold)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("データ同期") {
                Label("iCloud（CloudKit）で自動同期", systemImage: "icloud")
                Text("Mac と iPhone に同じ Apple ID でサインインしていると、ポスト・分析結果・予約投稿が自動で同期されます。設定Appで iCloud Drive が有効か確認してください。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("このアプリについて") {
                HStack {
                    Text("バージョン")
                    Spacer()
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                        .foregroundStyle(.secondary)
                }
            }

            if let statusText {
                Section {
                    Text(statusText)
                        .font(.callout)
                        .foregroundStyle(.green)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingFilterSheet) {
            FilterSettingsView()
                .frame(minWidth: 360, minHeight: 360)
        }
        .onAppear {
            geminiKey = KeychainService.load(.geminiAPIKey) ?? ""
            xToken = KeychainService.load(.xBearerToken) ?? ""
            // AppSettings を生成しておく。
            _ = AppSettings.current(in: context)
        }
    }

    private func saveGemini() {
        let trimmed = geminiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainService.save(trimmed, for: .geminiAPIKey)
        statusText = "Gemini APIキーを保存しました。"
    }

    private func saveX() {
        let trimmed = xToken.trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainService.save(trimmed, for: .xBearerToken)
        statusText = "X APIトークンを保存しました。"
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: [Post.self, ScheduledPost.self, AnalysisResult.self, AppSettings.self], inMemory: true)
}
