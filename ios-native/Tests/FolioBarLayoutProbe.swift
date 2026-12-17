import Foundation

@main enum FolioBarLayoutProbe {
    static func main() {
        typealias Layout = FolioBarLayout
        for side in [false, true] {
            for crowded in [false, true] {
                var prior: CGFloat = 0
                for w: CGFloat in [320, 360, 364, 375, 390, 414, 430, 568, 640, 844, 1024] {
                    let width = Layout.toolWidth(width: w, landscape: side, crowded: crowded)
                    precondition(width >= prior && width >= (crowded ? 32 : 34) && width <= 44)
                    precondition(Layout.stackedTransport(width: w) == (w < 364))
                    let room = w - (side ? 117 : 0) - 24 - 8 - 10
                    if room >= 172 + 4 * 32 && crowded {
                        precondition(width * 4 + 172 <= room)
                    }
                    prior = width
                }
            }
        }
        for w: CGFloat in [.nan, .infinity, -.infinity, -1] {
            precondition(Layout.stackedTransport(width: w))
            precondition(Layout.toolWidth(width: w, landscape: true, crowded: true) == 32)
        }
        precondition(Layout.compactDate(width: 390, wars: 2, count: 10, landscape: false))
        precondition(Layout.compactDate(width: 568, wars: 0, count: 9, landscape: true))
        precondition(!Layout.compactDate(width: 844, wars: 0, count: 10, landscape: true))
        print("PASS title, tools and transport layouts")
    }
}
