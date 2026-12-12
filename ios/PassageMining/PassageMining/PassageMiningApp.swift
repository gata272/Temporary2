import SwiftUI

/// 長文マイニング単体アプリ。タブは持たず、MiningViewをそのまま表示する。
/// iOS 26ではツールバーやシートが標準でLiquid Glassになるため、
/// こちらでは質感を足さず、朱色のtintだけ指定する（ui-direction.md準拠）。
@main
struct PassageMiningApp: App {
    @StateObject private var miningStore = MiningStore()

    var body: some Scene {
        WindowGroup {
            MiningView()
                .environmentObject(miningStore)
                .tint(Theme.accent)
        }
    }
}
