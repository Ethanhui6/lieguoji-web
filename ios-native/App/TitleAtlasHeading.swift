import Foundation
import SwiftUI

/// 标题页古籍卷首签题：仅承接题名、真实存档地名与纪年（无存档时承接卷首题辞）。
struct TitleAtlasHeading: View {
    let motto: String
    let saveTitle: String?
    let saveDate: String?
    let compact: Bool

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    // Theme.serif 已随系统字号缩放，避免辅助字号被二次放大。
    private let regularTitleSize: CGFloat = 44
    private let compactTitleSize: CGFloat = 32
    private let subtitleSize: CGFloat = 15
    private let dateSize: CGFloat = 14

    init(motto: String, saveTitle: String? = nil, saveDate: String? = nil, compact: Bool = false) {
        self.motto = motto
        self.saveTitle = saveTitle
        self.saveDate = saveDate
        self.compact = compact
    }

    private var isCompact: Bool { compact || verticalSizeClass == .compact }
    private var cleanTitle: String? { Self.normalized(saveTitle) }
    private var cleanDate: String? { Self.normalized(saveDate) }
    private var cleanMotto: String? { Self.normalized(motto) }
    private var titleTracking: CGFloat { isCompact ? 3 : 6 }

    var body: some View {
        VStack(spacing: isCompact ? 4 : 6) {
            Text("列國紀")
                .font(Theme.serif(isCompact ? compactTitleSize : regularTitleSize))
                .tracking(titleTracking)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.leading, titleTracking)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            subtitleContent
        }
        .padding(.horizontal, isCompact ? 14 : 18)
        .padding(.vertical, isCompact ? 10 : 13)
        .background(GiltTokens.Palette.canvas)
        .overlay(alignment: .top) { wenWuRule(outerOnTop: true) }
        .overlay(alignment: .bottom) { wenWuRule(outerOnTop: false) }
    }

    private func wenWuRule(outerOnTop: Bool) -> some View {
        VStack(spacing: 2) {
            Rectangle().fill(outerOnTop ? Theme.goldDeep : Theme.hairline).frame(height: outerOnTop ? 1.5 : 0.75)
            Rectangle().fill(outerOnTop ? Theme.hairline : Theme.goldDeep).frame(height: outerOnTop ? 0.75 : 1.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var subtitleContent: some View {
        if let title = cleanTitle, let date = cleanDate {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    subtitleText(title, size: subtitleSize, color: Theme.ink, singleLine: true)
                    subtitleText("·", size: dateSize, color: Theme.goldDeep, singleLine: true)
                        .accessibilityHidden(true)
                    subtitleText(date, size: dateSize, color: Theme.ink2, singleLine: true)
                }
                VStack(spacing: 2) {
                    subtitleText(title, size: subtitleSize, color: Theme.ink)
                    subtitleText(date, size: dateSize, color: Theme.ink2)
                }
            }
        } else if let title = cleanTitle {
            subtitleText(title, size: subtitleSize, color: Theme.ink)
        } else if let date = cleanDate {
            subtitleText(date, size: dateSize, color: Theme.ink2)
        } else if let mottoText = cleanMotto {
            subtitleText(mottoText, size: subtitleSize, color: Theme.ink2)
        }
    }

    private func subtitleText<S: ShapeStyle>(_ text: String, size: CGFloat, color: S, singleLine: Bool = false) -> some View {
        Text(text)
            .font(Theme.serif(size))
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .lineLimit(singleLine ? 1 : 3)
            .fixedSize(horizontal: singleLine, vertical: true)
    }

    private static func normalized(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
