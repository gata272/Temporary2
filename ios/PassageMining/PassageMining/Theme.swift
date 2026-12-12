import SwiftUI
import UIKit

/// 長文マイニングのテーマ。
/// 紙色の背景、墨色の文字、強い色は朱色1色のみ。余白は 8 / 16 / 24。
enum Theme {
    static let accent = Color(red: 0.780, green: 0.243, blue: 0.114) // 朱色

    static let spaceS: CGFloat = 8
    static let spaceM: CGFloat = 16
    static let spaceL: CGFloat = 24

    /// 紙色（ライト）/ 墨に近い暗色（ダーク）
    static let pageBackground = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.078, blue: 0.059, alpha: 1)
            : UIColor(red: 0.980, green: 0.973, blue: 0.957, alpha: 1)
    })
    static let cardBackground = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.125, green: 0.114, blue: 0.090, alpha: 1)
            : UIColor.white
    })
    static let line = Color.primary.opacity(0.10)
}

/// 影を使わず、細い境界線だけで区切る面。
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(Theme.spaceM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
    }
}

struct SectionLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            if let detail {
                Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

/// 主ボタン。iOS 26では本物のLiquid Glass（glassProminent）、
/// それ以前は従来のborderedProminent。ガラスは浮遊する操作部品にだけ使う。
struct PrimaryButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).tint(Theme.accent)
        } else {
            content.buttonStyle(.borderedProminent).tint(Theme.accent)
        }
    }
}

extension View {
    func primaryButton() -> some View {
        modifier(PrimaryButtonModifier())
    }
}
