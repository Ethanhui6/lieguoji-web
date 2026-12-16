#if PANEL_GESTURE_PROBE
import Foundation
@main
enum PanelGestureProbe {
    static func main() {
        func check(_ condition: Bool, _ label: String) {
            precondition(condition, "自测失败：\(label)")
        }

        // 1. 短滑、拖回零与边界限幅
        check(PanelGestureIntent.backOffset(startX: 12, dx: 18, dy: 0, width: 390) == 18, "短滑跟手位移")
        check(PanelGestureIntent.backOffset(startX: 12, dx: 0, dy: 0, width: 390) == 0, "拖回零点归零")
        check(PanelGestureIntent.backOffset(startX: 12, dx: -15, dy: 0, width: 390) == 0, "左拉越零归零")
        check(PanelGestureIntent.backOffset(startX: 44, dx: 50, dy: 10, width: 390) == 50, "左缘44点内有效")
        check(PanelGestureIntent.backOffset(startX: 45, dx: 90, dy: 0, width: 390) == 0, "超出左缘无效")
        check(PanelGestureIntent.backOffset(startX: 10, dx: 520, dy: 0, width: 390) == 390, "限制不超屏宽")
        check(!PanelGestureIntent.shouldGoBack(startX: 12, dx: 18, dy: 0, predictedX: 320, width: 390), "极短滑不凭预测回退")
        check(!PanelGestureIntent.closeSidebar(dx: 16, dy: 0, predictedX: 300, width: 360), "极短滑不凭预测关侧栏")

        // 2. 翻页成功与取消、侧栏关闭、左拖调宽与反向回收
        check(PanelGestureIntent.shouldGoBack(startX: 16, dx: 120, dy: 12, predictedX: 124, width: 390), "正常右拖翻页成功")
        check(!PanelGestureIntent.shouldGoBack(startX: 16, dx: 85, dy: 8, predictedX: 120, width: 390), "位移不足取消翻页")
        check(!PanelGestureIntent.shouldGoBack(startX: 16, dx: 160, dy: 6, predictedX: 130, width: 390), "反向撤销优先取消翻页")
        check(!PanelGestureIntent.shouldGoBack(startX: 50, dx: 160, dy: 0, predictedX: 260, width: 390), "非左缘不触发翻页")
        check(PanelGestureIntent.closeSidebar(dx: 120, dy: 10, predictedX: 122, width: 360), "右拖足够距离关闭侧栏")
        check(!PanelGestureIntent.closeSidebar(dx: -140, dy: 0, predictedX: -220, width: 360), "左拖调宽不关闭侧栏")
        check(!PanelGestureIntent.closeSidebar(dx: -10, dy: 0, predictedX: 240, width: 360), "左拖即使预测为正也不关")
        check(!PanelGestureIntent.closeSidebar(dx: 150, dy: 8, predictedX: 120, width: 360), "手指反向回收取消关闭")

        // 3. 斜向滚列表不误触
        check(PanelGestureIntent.backOffset(startX: 12, dx: 60, dy: 50, width: 390) == 0, "向下斜滚不触发偏移")
        check(PanelGestureIntent.backOffset(startX: 12, dx: 60, dy: -50, width: 390) == 0, "向上斜滚不触发偏移")
        check(!PanelGestureIntent.shouldGoBack(startX: 12, dx: 130, dy: 110, predictedX: 260, width: 390), "斜滚不误触回退")
        check(!PanelGestureIntent.closeSidebar(dx: 130, dy: -110, predictedX: 260, width: 360), "斜滚不误触关侧栏")

        // 4. 非有限与非法数值保守处理
        check(PanelGestureIntent.backOffset(startX: .nan, dx: 80, dy: 0, width: 390) == 0, "起手NaN保守归零")
        check(PanelGestureIntent.backOffset(startX: 10, dx: .infinity, dy: 0, width: 390) == 0, "位移无穷保守归零")
        check(PanelGestureIntent.backOffset(startX: -1, dx: 80, dy: 0, width: 390) == 0, "负起手保守归零")
        check(PanelGestureIntent.backOffset(startX: 10, dx: 80, dy: 0, width: 0) == 0, "零宽度保守归零")
        check(!PanelGestureIntent.shouldGoBack(startX: 10, dx: 120, dy: .nan, predictedX: 200, width: 390), "纵向NaN不回退")
        check(!PanelGestureIntent.shouldGoBack(startX: 10, dx: 120, dy: 0, predictedX: .infinity, width: 390), "预测无穷不回退")
        check(!PanelGestureIntent.shouldGoBack(startX: 10, dx: 120, dy: 0, predictedX: 200, width: -390), "负宽度不回退")
        check(!PanelGestureIntent.closeSidebar(dx: 140, dy: 0, predictedX: -.infinity, width: 360), "预测负无穷不关侧栏")
        check(!PanelGestureIntent.closeSidebar(dx: .nan, dy: 0, predictedX: 240, width: 360), "位移NaN不关侧栏")
        check(!PanelGestureIntent.closeSidebar(dx: 140, dy: 0, predictedX: 240, width: 0), "零宽度不关侧栏")

        // 5. 快速抛出
        check(PanelGestureIntent.shouldGoBack(startX: 10, dx: 46, dy: 8, predictedX: 220, width: 390), "页边快速抛出回退")
        check(PanelGestureIntent.closeSidebar(dx: 42, dy: 6, predictedX: 230, width: 360), "侧栏快速抛出关闭")

        // 6. 不同宽度自适应与上下限
        check(PanelGestureIntent.shouldGoBack(startX: 10, dx: 88, dy: 0, predictedX: 88, width: 240), "窄屏触发回退下限")
        check(!PanelGestureIntent.shouldGoBack(startX: 10, dx: 88, dy: 0, predictedX: 88, width: 390), "标准屏同位移不足")
        check(PanelGestureIntent.shouldGoBack(startX: 10, dx: 165, dy: 0, predictedX: 165, width: 1024), "宽屏触发回退上限")
        check(!PanelGestureIntent.shouldGoBack(startX: 10, dx: 145, dy: 0, predictedX: 145, width: 1024), "宽屏未达上限取消")
        check(!PanelGestureIntent.shouldGoBack(startX: 10, dx: 38, dy: 0, predictedX: 300, width: 1024), "宽屏实际下限防护")
        check(PanelGestureIntent.shouldGoBack(startX: 10, dx: 48, dy: 0, predictedX: 260, width: 1024), "宽屏快抛成功")
        check(PanelGestureIntent.closeSidebar(dx: 92, dy: 0, predictedX: 92, width: 240), "窄侧栏触发关闭下限")
        check(!PanelGestureIntent.closeSidebar(dx: 92, dy: 0, predictedX: 92, width: 480), "宽侧栏同位移不足")
        check(PanelGestureIntent.closeSidebar(dx: 165, dy: 0, predictedX: 165, width: 640), "宽侧栏触发关闭上限")
        check(PanelGestureIntent.closeSidebar(dx: 48, dy: 0, predictedX: 270, width: 640), "宽侧栏快抛关闭")

        let result = PanelGestureIntent.sidebarResult
        check(result(130, 0, 70, 360) == .cancel, "反向回拉不保存窄侧栏")
        check(result(130, 110, 230, 360) == .cancel, "斜滚不保存侧栏宽度")
        check(result(-80, 0, -30, 360) == .cancel, "放宽后回拉也能取消")
        check(result(-80, 0, -90, 360) == .resize(440), "左拖调宽")
        check(result(40, 0, 40, 360) == .resize(320), "右拖微调")
        check(result(150, 0, 150, 360) == .close, "长拖关闭")
        check(!PanelGestureIntent.canResize(dx: 12, dy: 10), "首次位移拒绝斜向")
        for width: CGFloat in [320, 390, 568, 667, 844, 932, 1024, 1366] {
            for setting: CGFloat? in [nil, .nan, -10, 308, 400, 520] {
                let w = PanelGestureIntent.sidebarWidth(viewport: width, custom: setting)
                let fraction = PanelGestureIntent.trailingFraction(viewport: width, custom: setting)
                check(w > 0 && w <= width - 16 && w <= 460, "侧栏不超出视口")
                check(abs(fraction * Double(width) - Double(w + 8)) < 0.001, "镜头避让和实际宽度一致")
            }
        }
        check(PanelGestureIntent.trailingFraction(viewport: .nan, custom: 400) == 0.44, "旋转过渡宽度无效")
        print("PanelGestureIntent 自测全部通过")
    }
}
#endif
