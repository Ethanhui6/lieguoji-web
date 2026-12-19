import Foundation
import SwiftUI

/// 标题页古籍卷首签题：仅承接题名、真实存档地名与纪年（无存档时承接卷首题辞）。
struct TitleAtlasHeading: View {
    let motto: String
    let saveTitle: String?
    let saveDate: String?
    let compact: Bool
    let miniature: CGImage?

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Theme.serif 已随系统字号缩放，避免辅助字号被二次放大。
    private let regularTitleSize: CGFloat = 44
    private let compactTitleSize: CGFloat = 32
    private let landscapeTitleSize: CGFloat = 28
    private let subtitleSize: CGFloat = 15
    private let dateSize: CGFloat = 14


    init(motto: String, saveTitle: String? = nil, saveDate: String? = nil, compact: Bool = false,
         miniature: CGImage? = nil) {
        self.motto = motto
        self.saveTitle = saveTitle
        self.saveDate = saveDate
        self.compact = compact
        self.miniature = miniature
    }

    private var isLandscape: Bool { verticalSizeClass == .compact }
    private var isCompact: Bool { compact || isLandscape }
    private var cleanTitle: String? { Self.normalized(saveTitle) }
    private var cleanDate: String? { Self.normalized(saveDate) }
    private var cleanMotto: String? { Self.normalized(motto) }
    private var hasSubtitle: Bool { cleanTitle != nil || cleanDate != nil || cleanMotto != nil }
    private var useHorizontalLandscape: Bool {
        isLandscape && hasSubtitle && !dynamicTypeSize.isAccessibilitySize
    }
    private var titleSize: CGFloat {
        if useHorizontalLandscape { return landscapeTitleSize }
        return compact ? compactTitleSize : regularTitleSize
    }
    private var titleTracking: CGFloat { isCompact ? 3 : 6 }
    private var titleLineLimit: Int? { dynamicTypeSize.isAccessibilitySize ? nil : (isLandscape ? 2 : 3) }
    private var dateLineLimit: Int? { dynamicTypeSize.isAccessibilitySize ? nil : 2 }

    var body: some View {
        HStack(spacing: isCompact ? 10 : 14) {
            if let miniature, !dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: isCompact ? 2 : 3) {
                    Image(decorative: miniature, scale: 1)
                        .resizable().scaledToFit()
                        .frame(width: isCompact ? 66 : 86)
                        .overlay(Rectangle().stroke(Theme.hairline, lineWidth: 1))
                    Text("地形缩览")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("存档地形缩览")
                .accessibilityAddTraits(.isImage)
            }
            if useHorizontalLandscape {
                landscapeBody
            } else {
                stackedBody
            }
        }
        .frame(maxWidth: cleanTitle == nil && cleanDate == nil ? nil : .infinity)
        .padding(.horizontal, isCompact ? 14 : 18)
        .padding(.vertical, isLandscape ? 7 : (compact ? 9 : 13))
        .background(GiltTokens.Palette.canvas)
        .overlay(alignment: .top) { wenWuRule(outerOnTop: true) }
        .overlay(alignment: .bottom) { wenWuRule(outerOnTop: false) }
    }

    private var stackedBody: some View {
        VStack(spacing: isCompact ? 4 : 6) {
            mastheadTitle(centered: true)
            if hasSubtitle {
                stackedSubtitleContent
            }
        }
    }

    private var landscapeBody: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                mastheadTitle(centered: false)
                landscapeDivider(height: 20)
                landscapeInlineSubtitle
            }
            HStack(alignment: .center, spacing: 10) {
                mastheadTitle(centered: false)
                landscapeDivider(height: 26)
                landscapeWrappedSubtitle
            }
        }
    }

    private func mastheadTitle(centered: Bool) -> some View {
        Text("列國紀")
            .font(Theme.serif(titleSize))
            .tracking(titleTracking)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.leading, centered ? titleTracking : 0)
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(centered ? .center : .leading)
            .fixedSize(horizontal: !centered, vertical: true)
            .layoutPriority(1)
            .accessibilityAddTraits(.isHeader)
    }

    private func landscapeDivider(height: CGFloat) -> some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(width: 1, height: height)
            .accessibilityHidden(true)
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
    private var stackedSubtitleContent: some View {
        if let title = cleanTitle, let date = cleanDate {
            if dynamicTypeSize.isAccessibilitySize {
                stackedSavePair(title: title, date: date, alignment: .center)
            } else {
                ViewThatFits(in: .horizontal) {
                    inlineSavePair(title: title, date: date)
                    stackedSavePair(title: title, date: date, alignment: .center)
                }
            }
        } else if let title = cleanTitle {
            subtitleText(title, size: subtitleSize, color: Theme.ink, alignment: .center, maxLines: titleLineLimit)
        } else if let date = cleanDate {
            dateText(date, alignment: .center)
        } else if let mottoText = cleanMotto {
            subtitleText(mottoText, size: subtitleSize, color: Theme.ink2, alignment: .center, maxLines: titleLineLimit)
        }
    }

    @ViewBuilder
    private var landscapeInlineSubtitle: some View {
        if let title = cleanTitle, let date = cleanDate {
            inlineSavePair(title: title, date: date)
        } else if let title = cleanTitle {
            subtitleText(title, size: subtitleSize, color: Theme.ink, alignment: .leading, singleLine: true)
        } else if let date = cleanDate {
            dateText(date, alignment: .leading, singleLine: true)
        } else if let mottoText = cleanMotto {
            subtitleText(mottoText, size: subtitleSize, color: Theme.ink2, alignment: .leading, singleLine: true)
        }
    }

    @ViewBuilder
    private var landscapeWrappedSubtitle: some View {
        if let title = cleanTitle, let date = cleanDate {
            stackedSavePair(title: title, date: date, alignment: .leading)
        } else if let title = cleanTitle {
            subtitleText(title, size: subtitleSize, color: Theme.ink, alignment: .leading, maxLines: titleLineLimit)
        } else if let date = cleanDate {
            dateText(date, alignment: .leading)
        } else if let mottoText = cleanMotto {
            subtitleText(mottoText, size: subtitleSize, color: Theme.ink2, alignment: .leading, maxLines: titleLineLimit)
        }
    }

    private func inlineSavePair(title: String, date: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            subtitleText(title, size: subtitleSize, color: Theme.ink, alignment: .center, singleLine: true)
            subtitleText("·", size: dateSize, color: Theme.ink2, alignment: .center, singleLine: true)
                .accessibilityHidden(true)
            dateText(date, alignment: .center, singleLine: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func stackedSavePair(title: String, date: String, alignment: HorizontalAlignment) -> some View {
        let textAlignment: TextAlignment = alignment == .leading ? .leading : .center
        return VStack(alignment: alignment, spacing: isCompact ? 2 : 3) {
            subtitleText(title, size: subtitleSize, color: Theme.ink, alignment: textAlignment, maxLines: titleLineLimit)
            dateText(date, alignment: textAlignment)
        }
        .accessibilityElement(children: .combine)
    }

    private func subtitleText<S: ShapeStyle>(
        _ text: String,
        size: CGFloat,
        color: S,
        alignment: TextAlignment,
        maxLines: Int? = 3,
        singleLine: Bool = false
    ) -> some View {
        Text(text)
            .font(Theme.serif(size))
            .foregroundStyle(color)
            .multilineTextAlignment(alignment)
            .lineLimit(singleLine ? 1 : maxLines)
            .fixedSize(horizontal: singleLine, vertical: true)
    }

    private func dateText(_ text: String, alignment: TextAlignment, singleLine: Bool = false) -> some View {
        Text(text)
            .font(Theme.serif(dateSize))
            .monospacedDigit()
            .foregroundStyle(Theme.tealInk)
            .multilineTextAlignment(alignment)
            .lineLimit(singleLine ? 1 : dateLineLimit)
            .fixedSize(horizontal: singleLine, vertical: true)
    }

    private static func normalized(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
