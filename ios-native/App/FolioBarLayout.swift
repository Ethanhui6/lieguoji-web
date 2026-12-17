import Foundation

enum FolioBarLayout {
    static func stackedTransport(width: CGFloat) -> Bool {
        !width.isFinite || width < 364
    }

    static func toolWidth(width: CGFloat, landscape: Bool, crowded: Bool) -> CGFloat {
        let floorWidth: CGFloat = crowded ? 32 : 34
        guard width.isFinite else { return floorWidth }
        let time: CGFloat = landscape ? 117 : 0
        let date: CGFloat = crowded ? 172 : 145
        return min(44, max(floorWidth, ((width - 24 - date - 8 - 10 - time) / 4).rounded(.down)))
    }

    static func compactDate(width: CGFloat, wars: Int, count: Int, landscape: Bool) -> Bool {
        guard width.isFinite else { return true }
        return width < (landscape ? 625 : 375) || (!landscape && wars > 0 && count >= 10)
    }

    static func compactNavLeaves(width: CGFloat) -> Bool {
        width.isFinite && width >= 364 && width < 386
    }

    static func horizontalInset(width: CGFloat, landscape: Bool) -> CGFloat {
        guard width.isFinite else { return 12 }
        if width < 364 { return 8 }
        return (landscape && width >= 960) ? 16 : 12
    }
}
