# XPostManager

X（旧Twitter）の投稿管理・分析・作成支援を行うアプリです。macOSとiOSの両方で動作し、iCloud（CloudKit）でデータをリアルタイム同期します。

## 主な機能

- **ポスト作成・投稿**: テキスト投稿、画像添付、スレッド投稿、予約投稿
- **ポスト管理**: X公式アーカイブCSVのインポート、キーワード検索、閾値フィルター
- **AI分析**: 自分 / 他人のポストを Gemini が分析（バズった理由・改善案）
- **AIポスト作成支援**: テーマ提案、投稿文生成

## 技術スタック

- SwiftUI（macOS 14+ / iOS 17+）
- SwiftData + CloudKit（自動同期）
- Gemini API（gemini-2.5-flash、無料枠）
- X API v2（投稿専用、無料プラン）
- Keychain（APIキーの安全な保存 / iCloud Keychain同期）

## プロジェクト構成

```
XPostManager/
├── XPostManagerApp.swift        # エントリポイント
├── ContentView.swift            # ルートナビゲーション
├── Models/                      # SwiftData モデル
│   ├── Post.swift
│   ├── ScheduledPost.swift
│   ├── AnalysisResult.swift
│   └── AppSettings.swift
├── Services/                    # APIクライアント等
│   ├── KeychainService.swift
│   ├── GeminiService.swift
│   ├── XAPIService.swift
│   ├── CSVImporter.swift
│   └── ScheduledPostRunner.swift
└── Views/                       # 画面
    ├── ComposeView.swift
    ├── ScheduledPostsView.swift
    ├── PostListView.swift
    ├── FilterSettingsView.swift
    ├── AnalysisView.swift
    ├── AIComposeView.swift
    ├── SettingsView.swift
    └── ImportView.swift
```

## Xcode プロジェクトの生成

このリポジトリには `project.yml`（[XcodeGen](https://github.com/yonaskolb/XcodeGen)用）が含まれています。

```bash
brew install xcodegen
xcodegen generate
open XPostManager.xcodeproj
```

XcodeGenを使わない場合は、Xcodeで新規Multiplatform Appを作成し、`XPostManager/` 配下のファイルをドラッグ追加してください。

## 初回セットアップ

1. Xcodeで `Signing & Capabilities` → `iCloud` を有効化し、対象コンテナ `iCloud.com.example.XPostManager` を作成します（Team / Bundle ID に応じて調整してください）。
2. アプリを起動し、**設定** タブから以下を入力してください：
   - Gemini APIキー（[Google AI Studio](https://aistudio.google.com/apikey) で取得）
   - X APIのBearer Token（または OAuth2 User Access Token）
3. **インポート** タブから、X公式の「アーカイブのダウンロード」で得られる `tweets.csv` または互換CSVを読み込めます。

## 設計上の注意

- **APIキーはCloudKitに同期しません**。Keychainの `kSecAttrSynchronizable` を使用し、iCloud Keychainで端末間連携します。
- **Gemini APIは無料枠（1日20リクエスト程度）を想定**。連打防止、結果のSwiftData永続化（再分析回避）、プレビュー確認UI で API 呼び出しを抑制しています。
- **X APIは投稿専用**。読み取りは無料プランで不可のため、自分の過去投稿はCSVインポートから取得します。

## ライセンス

MIT
