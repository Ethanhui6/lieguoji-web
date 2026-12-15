import SwiftUI
import UIKit
import LieguojiCore

/// 《列国纪》全站统一游戏原生对话框、选项抽屉与输入弹窗系统（v42.0.4）。
/// 彻底取代 iOS 系统级 `.alert`、`.confirmationDialog`、`.contextMenu` 与系统 `Menu`，
/// 严格遵循 `docs/UI_DESIGN_SPEC.md` 烟墨金 / 白纸金线 / 青碧舆图三套语义 Token、全站纯楷与物理弹簧动效。

// MARK: - 1. 动作模型

struct GameDialogAction: Identifiable {
    enum Style {
        case primary
        case destructive
        case normal
        case cancel
    }

    let id = UUID()
    let title: String
    var subtitle: String? = nil
    var glyph: PhosphorGlyph? = nil
    var style: Style = .normal
    var disabled: Bool = false
    var selected: Bool = false
    let handler: () -> Void

    static func primary(
        _ title: String,
        subtitle: String? = nil,
        glyph: PhosphorGlyph? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> GameDialogAction {
        GameDialogAction(title: title, subtitle: subtitle, glyph: glyph, style: .primary, disabled: disabled, handler: action)
    }

    static func destructive(
        _ title: String,
        subtitle: String? = nil,
        glyph: PhosphorGlyph? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> GameDialogAction {
        GameDialogAction(title: title, subtitle: subtitle, glyph: glyph, style: .destructive, disabled: disabled, handler: action)
    }

    static func normal(
        _ title: String,
        subtitle: String? = nil,
        glyph: PhosphorGlyph? = nil,
        disabled: Bool = false,
        selected: Bool = false,
        action: @escaping () -> Void
    ) -> GameDialogAction {
        GameDialogAction(title: title, subtitle: subtitle, glyph: glyph, style: .normal, disabled: disabled, selected: selected, handler: action)
    }

    static func cancel(
        _ title: String = "取消",
        action: @escaping () -> Void = {}
    ) -> GameDialogAction {
        GameDialogAction(title: title, style: .cancel, handler: action)
    }
}

// MARK: - 2. 弹窗载荷

enum GameDialogLayout {
    case alert
    case choices
}

struct GameDialogPayload {
    let token: UUID
    let title: String
    let message: String?
    let seal: String?
    let layout: GameDialogLayout
    let actions: [GameDialogAction]
    let cancelTitle: String?
    let onDismiss: () -> Void
}

struct GameInputPayload {
    let token: UUID
    let title: String
    let message: String?
    let placeholder: String
    let initialText: String
    let keyboardType: UIKeyboardType
    let confirmTitle: String
    let cancelTitle: String
    let validator: ((String) -> Bool)?
    let onConfirm: (String) -> Void
    let onDismiss: () -> Void
}

enum GameOverlayKind {
    case dialog(GameDialogPayload)
    case input(GameInputPayload)

    var token: UUID {
        switch self {
        case .dialog(let p): return p.token
        case .input(let p): return p.token
        }
    }

    func notifyDismiss() {
        switch self {
        case .dialog(let p): p.onDismiss()
        case .input(let p): p.onDismiss()
        }
    }
}

// MARK: - 3. 独立顶层游戏弹窗窗口管理器（可覆盖任何 Sheet / 抽屉 / 地图且零 UIKit 转场冲突）

@MainActor
final class GameDialogPresenter: ObservableObject {
    static let shared = GameDialogPresenter()

    @Published private(set) var active: GameOverlayKind?
    @Published private(set) var visible = false

    private var overlayWindow: UIWindow?
    private var dismissWork: DispatchWorkItem?

    private init() {}

    func present(_ payload: GameDialogPayload) {
        presentOverlay(.dialog(payload))
    }

    func presentInput(_ payload: GameInputPayload) {
        presentOverlay(.input(payload))
    }

    func dismiss(token: UUID? = nil, runDismissCallback: Bool = true) {
        guard let current = active else { return }
        if let token, current.token != token { return }
        dismissWork?.cancel()
        dismissWork = nil
        if runDismissCallback {
            current.notifyDismiss()
        }
        withAnimation(UIAccessibility.isReduceMotionEnabled ? .easeOut(duration: 0.10) : .easeOut(duration: 0.15)) {
            visible = false
        }
        let closingToken = current.token
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.active?.token == closingToken else { return }
            self.active = nil
            self.tearDownWindow()
        }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    private func presentOverlay(_ next: GameOverlayKind) {
        dismissWork?.cancel()
        dismissWork = nil
        if let previous = active, previous.token != next.token {
            previous.notifyDismiss()
        }
        ensureWindow()
        active = next
        visible = false
        DispatchQueue.main.async { [weak self] in
            guard let self, self.active?.token == next.token else { return }
            withAnimation(UIAccessibility.isReduceMotionEnabled ? .easeOut(duration: 0.12) : GiltMotion.sheetSnap) {
                self.visible = true
            }
        }
    }

    private func activeSceneAndMainWindow() -> (UIWindowScene, UIWindow?)? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
        guard let scene else { return nil }
        let mainWindow = scene.windows.first { $0 !== overlayWindow && $0.isKeyWindow }
            ?? scene.windows.first { $0 !== overlayWindow && !$0.isHidden }
        return (scene, mainWindow)
    }

    private func ensureWindow() {
        guard let (scene, mainWindow) = activeSceneAndMainWindow() else { return }
        let appearance = mainWindow?.traitCollection[GameAppearanceTrait.self] ?? .system
        let interfaceStyle = mainWindow?.overrideUserInterfaceStyle ?? .unspecified

        if let existing = overlayWindow, existing.windowScene === scene {
            existing.traitOverrides[GameAppearanceTrait.self] = appearance
            existing.overrideUserInterfaceStyle = interfaceStyle
            existing.isHidden = false
            return
        }

        tearDownWindow()
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .clear
        window.overrideUserInterfaceStyle = interfaceStyle
        window.traitOverrides[GameAppearanceTrait.self] = appearance

        let host = UIHostingController(
            rootView: GameDialogWindowRoot(presenter: self)
                .environment(\.gameAppearance, appearance)
                .preferredColorScheme(appearance.colorScheme)
        )
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        overlayWindow = window
    }

    private func tearDownWindow() {
        overlayWindow?.isHidden = true
        overlayWindow?.rootViewController = nil
        overlayWindow = nil
    }
}

// MARK: - 4. 游戏原生典籍风格弹窗视图

private struct GameDialogWindowRoot: View {
    @ObservedObject var presenter: GameDialogPresenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let overlay = presenter.active {
                GiltTokens.Palette.mapScrim
                    .opacity(presenter.visible ? 0.54 : 0.0)
                    .ignoresSafeArea()
                    .onTapGesture {
                        GameFeel.shared.tap()
                        presenter.dismiss(token: overlay.token)
                    }

                Group {
                    switch overlay {
                    case .dialog(let payload):
                        if payload.layout == .choices {
                            GameChoiceCardView(payload: payload) { action in
                                trigger(action, token: payload.token)
                            } onCancel: {
                                GameFeel.shared.tap()
                                presenter.dismiss(token: payload.token)
                            }
                        } else {
                            GameAlertCardView(payload: payload) { action in
                                trigger(action, token: payload.token)
                            } onCancel: {
                                GameFeel.shared.tap()
                                presenter.dismiss(token: payload.token)
                            }
                        }
                    case .input(let payload):
                        GameInputCardView(payload: payload) { value in
                            GameFeel.shared.tap()
                            presenter.dismiss(token: payload.token)
                            payload.onConfirm(value)
                        } onCancel: {
                            GameFeel.shared.tap()
                            presenter.dismiss(token: payload.token)
                        }
                    }
                }
                .id(overlay.token)
                .scaleEffect(presenter.visible ? 1.0 : (reduceMotion ? 1.0 : 0.92))
                .opacity(presenter.visible ? 1.0 : 0.0)
                .offset(y: presenter.visible ? 0 : (reduceMotion ? 0 : 14))
            }
        }
        .font(Theme.body)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func trigger(_ action: GameDialogAction, token: UUID) {
        guard !action.disabled else { return }
        GameFeel.shared.tap()
        presenter.dismiss(token: token)
        action.handler()
    }
}

private struct GameDialogSealBadge: View {
    let text: String
    var destructive: Bool = false

    var body: some View {
        Text(text)
            .font(Theme.kai(13))
            .foregroundStyle(destructive ? Theme.onSemanticFill : Theme.amberInk)
            .frame(width: 28, height: 28)
            .background(
                destructive ? AnyShapeStyle(Theme.seal) : AnyShapeStyle(GiltTokens.Palette.goldMetallicGradient),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(GiltTokens.Palette.hudHighlight.opacity(0.45), lineWidth: 0.7)
            )
    }
}

private struct GameAlertCardView: View {
    let payload: GameDialogPayload
    let onAction: (GameDialogAction) -> Void
    let onCancel: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
        let nonCancel = payload.actions.filter { $0.style != .cancel }
        let explicitCancel = payload.actions.first { $0.style == .cancel }
        let hasDestructive = nonCancel.contains { $0.style == .destructive }

        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(hasDestructive ? AnyShapeStyle(Theme.seal) : AnyShapeStyle(GiltTokens.Palette.goldMetallicGradient))
                .frame(height: 3)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    if let seal = payload.seal, !seal.isEmpty {
                        GameDialogSealBadge(text: seal, destructive: hasDestructive)
                    }
                    Text(payload.title)
                        .font(Theme.serif(18.5))
                        .foregroundStyle(Theme.ink)
                        .tracking(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }

                if let msg = payload.message, !msg.isEmpty {
                    Text(msg)
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink2)
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: 9) {
                    if nonCancel.count == 1, let only = nonCancel.first,
                       (explicitCancel != nil || payload.cancelTitle != nil) {
                        HStack(spacing: 10) {
                            cancelButton(explicitCancel: explicitCancel)
                            actionButton(only)
                        }
                    } else {
                        ForEach(nonCancel) { act in
                            actionButton(act)
                        }
                        if explicitCancel != nil || payload.cancelTitle != nil {
                            cancelButton(explicitCancel: explicitCancel)
                        }
                    }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: 356)
        .background(GiltTokens.Palette.surfaceRaised, in: shape)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                hasDestructive ? AnyShapeStyle(Theme.seal.opacity(0.42)) : AnyShapeStyle(GiltTokens.Palette.cardTopRim),
                lineWidth: 1.0
            )
            .allowsHitTesting(false)
        )
        .shadow(
            color: GiltTokens.Palette.shadowLift,
            radius: 24,
            y: 12
        )
        .padding(.horizontal, 26)
    }

    @ViewBuilder
    private func cancelButton(explicitCancel: GameDialogAction?) -> some View {
        let title = explicitCancel?.title ?? payload.cancelTitle ?? "取消"
        Button {
            if let explicitCancel {
                onAction(explicitCancel)
            } else {
                onCancel()
            }
        } label: {
            Text(title)
                .font(Theme.kai(15))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .padding(.horizontal, 12)
                .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.9)
                )
        }
        .buttonStyle(.giltStandard)
    }

    @ViewBuilder
    private func actionButton(_ act: GameDialogAction) -> some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
        let isPrimary = act.style == .primary
        let isDestructive = act.style == .destructive
        Button {
            onAction(act)
        } label: {
            HStack(spacing: 7) {
                if let glyph = act.glyph {
                    PhosphorIcon(glyph: glyph, size: 15, weight: .light)
                }
                Text(act.title)
                    .font(Theme.kai(15))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(
                act.disabled
                    ? Theme.ink2
                    : (isDestructive ? Theme.onSemanticFill : (isPrimary ? Theme.amberInk : Theme.ink))
            )
            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                if act.disabled {
                    shape.fill(Theme.wash)
                } else if isDestructive {
                    shape.fill(Theme.seal)
                } else if isPrimary {
                    shape.fill(GiltTokens.Palette.goldMetallicGradient)
                } else {
                    shape.fill(Theme.wash)
                }
            }
            .overlay(
                shape.strokeBorder(
                    act.disabled || (!isDestructive && !isPrimary) ? Theme.hairline : GiltTokens.Palette.hudHighlight.opacity(0.32),
                    lineWidth: 0.9
                )
            )
        }
        .buttonStyle(isPrimary || isDestructive ? .giltPrimary : .giltStandard)
        .disabled(act.disabled)
    }
}

private struct GameChoiceCardView: View {
    let payload: GameDialogPayload
    let onAction: (GameDialogAction) -> Void
    let onCancel: () -> Void
    @State private var dragY: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
        let items = payload.actions.filter { $0.style != .cancel }
        let explicitCancel = payload.actions.first { $0.style == .cancel }
        let hasDestructiveOnly = !items.isEmpty && items.allSatisfy { $0.style == .destructive }

        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(hasDestructiveOnly ? AnyShapeStyle(Theme.seal) : AnyShapeStyle(GiltTokens.Palette.goldMetallicGradient))
                .frame(height: 3)

            VStack(spacing: 0) {
                Capsule()
                    .fill(Theme.hairline)
                    .frame(width: 36, height: 4)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

                HStack(alignment: .center, spacing: 10) {
                    if let seal = payload.seal, !seal.isEmpty {
                        GameDialogSealBadge(text: seal, destructive: hasDestructiveOnly)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(payload.title)
                            .font(Theme.serif(18))
                            .foregroundStyle(Theme.ink)
                            .tracking(0.6)
                            .fixedSize(horizontal: false, vertical: true)
                        if let msg = payload.message, !msg.isEmpty {
                            Text(msg)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .lineSpacing(2.5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }

            Divider2()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { Divider2() }
                        Button {
                            onAction(item)
                        } label: {
                            HStack(spacing: 11) {
                                if let glyph = item.glyph {
                                    PhosphorIcon(glyph: glyph, size: 16, weight: item.selected ? .fill : .light)
                                        .foregroundStyle(
                                            item.disabled
                                                ? Theme.ink2
                                                : (item.style == .destructive ? Theme.seal : (item.selected ? Theme.tealInk : Theme.goldDeep))
                                        )
                                        .frame(width: 22)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(Theme.kai(15.5))
                                        .foregroundStyle(
                                            item.disabled
                                                ? Theme.ink2
                                                : (item.style == .destructive ? Theme.seal : (item.selected ? Theme.tealInk : Theme.ink))
                                        )
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let sub = item.subtitle, !sub.isEmpty {
                                        Text(sub)
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.ink2)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 8)
                                if item.selected {
                                    PhosphorIcon(glyph: .check, size: 15, weight: .fill)
                                        .foregroundStyle(Theme.tealInk)
                                } else {
                                    InkIcon(glyph: .chevronRight, size: 11, weight: 1.6)
                                        .foregroundStyle(Theme.ink2.opacity(0.6))
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .frame(minHeight: GiltTokens.Space.minTouch)
                            .background(item.selected ? GiltTokens.Palette.mark : GiltTokens.Palette.surfaceRaised.opacity(0))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        .disabled(item.disabled)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: min(420, max(160, CGFloat(items.count) * 56)))

            if explicitCancel != nil || payload.cancelTitle != nil {
                Divider2()
                Button {
                    if let explicitCancel {
                        onAction(explicitCancel)
                    } else {
                        onCancel()
                    }
                } label: {
                    Text(explicitCancel?.title ?? payload.cancelTitle ?? "取消")
                        .font(Theme.kai(15))
                        .foregroundStyle(Theme.ink2)
                        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: 380)
        .background(GiltTokens.Palette.surfaceRaised, in: shape)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 1.0)
                .allowsHitTesting(false)
        )
        .shadow(color: GiltTokens.Palette.shadowLift, radius: 24, y: 12)
        .padding(.horizontal, 22)
        .offset(y: dragY)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in
                    let dy = v.translation.height
                    dragY = dy >= 0 ? dy : -sqrt(abs(dy)) * 3.0
                }
                .onEnded { v in
                    if dragY > 82 || v.predictedEndTranslation.height > 155 {
                        onCancel()
                    } else {
                        withAnimation(GiltMotion.sheetSnap) { dragY = 0 }
                    }
                }
        )
    }
}

private struct GameInputCardView: View {
    let payload: GameInputPayload
    let onConfirm: (String) -> Void
    let onCancel: () -> Void
    @State private var draft: String
    @FocusState private var focused: Bool

    init(payload: GameInputPayload, onConfirm: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.payload = payload
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _draft = State(initialValue: payload.initialText)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
        let fieldShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(GiltTokens.Palette.goldMetallicGradient)
                .frame(height: 3)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    GameDialogSealBadge(text: "书")
                    Text(payload.title)
                        .font(Theme.serif(18.5))
                        .foregroundStyle(Theme.ink)
                        .tracking(0.6)
                    Spacer(minLength: 0)
                }

                if let msg = payload.message, !msg.isEmpty {
                    Text(msg)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .lineSpacing(3)
                }

                let valid = payload.validator?(draft) ?? true
                TextField(payload.placeholder, text: $draft)
                    .font(Theme.kai(16))
                    .foregroundStyle(Theme.ink)
                    .keyboardType(payload.keyboardType)
                    .submitLabel(.done)
                    .focused($focused)
                    .onSubmit { if valid { onConfirm(draft) } }
                    .padding(.horizontal, 12)
                    .frame(minHeight: GiltTokens.Space.minTouch)
                    .background(Theme.wash, in: fieldShape)
                    .overlay(fieldShape.strokeBorder(GiltTokens.Palette.border, lineWidth: 1.0))

                HStack(spacing: 10) {
                    Button {
                        onCancel()
                    } label: {
                        Text(payload.cancelTitle)
                            .font(Theme.kai(15))
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                            .background(Theme.wash, in: fieldShape)
                            .overlay(fieldShape.strokeBorder(Theme.hairline, lineWidth: 0.9))
                    }
                    .buttonStyle(.giltStandard)

                    Button {
                        if valid { onConfirm(draft) }
                    } label: {
                        Text(payload.confirmTitle)
                            .font(Theme.kai(15))
                            .foregroundStyle(valid ? Theme.amberInk : Theme.ink2)
                            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                            .background(
                                valid ? AnyShapeStyle(GiltTokens.Palette.goldMetallicGradient) : AnyShapeStyle(Theme.wash),
                                in: fieldShape
                            )
                            .overlay(
                                fieldShape.strokeBorder(valid ? GiltTokens.Palette.hudHighlight.opacity(0.32) : Theme.hairline, lineWidth: 0.9)
                            )
                    }
                    .buttonStyle(.giltPrimary)
                    .disabled(!valid)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: 356)
        .background(GiltTokens.Palette.surfaceRaised, in: shape)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 1.0)
                .allowsHitTesting(false)
        )
        .shadow(color: GiltTokens.Palette.shadowLift, radius: 24, y: 12)
        .padding(.horizontal, 26)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                focused = true
            }
        }
    }
}

// MARK: - 5. 通用 SwiftUI ViewModifiers

private struct GameDialogBoolModifier: ViewModifier {
    @Binding var isPresented: Bool
    let title: () -> String
    let message: () -> String?
    let seal: String?
    let layout: GameDialogLayout
    let cancelTitle: String?
    let actions: () -> [GameDialogAction]
    @State private var token: UUID?

    func body(content: Content) -> some View {
        content
            .onAppear { sync(isPresented) }
            .onChange(of: isPresented) { _, next in sync(next) }
            .onDisappear {
                if let current = token {
                    token = nil
                    GameDialogPresenter.shared.dismiss(token: current, runDismissCallback: false)
                }
            }
    }

    private func sync(_ open: Bool) {
        if open {
            let nextToken = UUID()
            token = nextToken
            GameDialogPresenter.shared.present(
                GameDialogPayload(
                    token: nextToken,
                    title: title(),
                    message: message(),
                    seal: seal,
                    layout: layout,
                    actions: actions(),
                    cancelTitle: cancelTitle,
                    onDismiss: {
                        if token == nextToken {
                            token = nil
                            isPresented = false
                        }
                    }
                )
            )
        } else if let current = token {
            token = nil
            GameDialogPresenter.shared.dismiss(token: current, runDismissCallback: false)
        }
    }
}

private struct GameDialogItemModifier<Item>: ViewModifier {
    @Binding var item: Item?
    let title: (Item) -> String
    let message: (Item) -> String?
    let seal: String?
    let layout: GameDialogLayout
    let cancelTitle: String?
    let actions: (Item) -> [GameDialogAction]
    @State private var token: UUID?

    private var hasItem: Bool { item != nil }

    func body(content: Content) -> some View {
        content
            .onAppear { sync(hasItem) }
            .onChange(of: hasItem) { _, next in sync(next) }
            .onDisappear {
                if let current = token {
                    token = nil
                    GameDialogPresenter.shared.dismiss(token: current, runDismissCallback: false)
                }
            }
    }

    private func sync(_ open: Bool) {
        if open, let currentItem = item {
            let nextToken = UUID()
            token = nextToken
            GameDialogPresenter.shared.present(
                GameDialogPayload(
                    token: nextToken,
                    title: title(currentItem),
                    message: message(currentItem),
                    seal: seal,
                    layout: layout,
                    actions: actions(currentItem),
                    cancelTitle: cancelTitle,
                    onDismiss: {
                        if token == nextToken {
                            token = nil
                            item = nil
                        }
                    }
                )
            )
        } else if let current = token {
            token = nil
            GameDialogPresenter.shared.dismiss(token: current, runDismissCallback: false)
        }
    }
}

private struct GameInputDialogModifier: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let message: String?
    let placeholder: String
    @Binding var text: String
    let keyboardType: UIKeyboardType
    let confirmTitle: String
    let cancelTitle: String
    let validator: ((String) -> Bool)?
    let onConfirm: (String) -> Void
    @State private var token: UUID?

    func body(content: Content) -> some View {
        content
            .onAppear { sync(isPresented) }
            .onChange(of: isPresented) { _, next in sync(next) }
            .onDisappear {
                if let current = token {
                    token = nil
                    GameDialogPresenter.shared.dismiss(token: current, runDismissCallback: false)
                }
            }
    }

    private func sync(_ open: Bool) {
        if open {
            let nextToken = UUID()
            token = nextToken
            GameDialogPresenter.shared.presentInput(
                GameInputPayload(
                    token: nextToken,
                    title: title,
                    message: message,
                    placeholder: placeholder,
                    initialText: text,
                    keyboardType: keyboardType,
                    confirmTitle: confirmTitle,
                    cancelTitle: cancelTitle,
                    validator: validator,
                    onConfirm: { value in
                        text = value
                        onConfirm(value)
                    },
                    onDismiss: {
                        if token == nextToken {
                            token = nil
                            isPresented = false
                        }
                    }
                )
            )
        } else if let current = token {
            token = nil
            GameDialogPresenter.shared.dismiss(token: current, runDismissCallback: false)
        }
    }
}

/// 替代系统 `Menu { ... } label: { ... }` 的全站典籍风格选项触发按钮。
struct GameMenuButton<Label: View>: View {
    let title: String
    var message: String? = nil
    var seal: String? = "择"
    var cancelTitle: String? = "取消"
    var rowStyle: Bool = false
    let actions: () -> [GameDialogAction]
    @ViewBuilder let label: () -> Label
    @State private var open = false

    var body: some View {
        Group {
            if rowStyle {
                Button {
                    GameFeel.shared.tap()
                    open = true
                } label: {
                    label()
                }
                .buttonStyle(.giltRow)
            } else {
                Button {
                    GameFeel.shared.tap()
                    open = true
                } label: {
                    label()
                }
                .buttonStyle(.giltStandard)
            }
        }
        .gameChoiceDialog(
            isPresented: $open,
            title: title,
            message: message,
            seal: seal,
            cancelTitle: cancelTitle,
            actions: actions
        )
    }
}

extension View {
    func gameDialog(
        isPresented: Binding<Bool>,
        title: @autoclosure @escaping () -> String,
        message: @autoclosure @escaping () -> String? = nil,
        seal: String? = "令",
        cancelTitle: String? = "取消",
        actions: @escaping () -> [GameDialogAction]
    ) -> some View {
        modifier(GameDialogBoolModifier(
            isPresented: isPresented,
            title: title,
            message: message,
            seal: seal,
            layout: .alert,
            cancelTitle: cancelTitle,
            actions: actions
        ))
    }

    func gameDialog<Item>(
        item: Binding<Item?>,
        title: @escaping (Item) -> String,
        message: @escaping (Item) -> String? = { _ in nil },
        seal: String? = "令",
        cancelTitle: String? = "取消",
        actions: @escaping (Item) -> [GameDialogAction]
    ) -> some View {
        modifier(GameDialogItemModifier(
            item: item,
            title: title,
            message: message,
            seal: seal,
            layout: .alert,
            cancelTitle: cancelTitle,
            actions: actions
        ))
    }

    func gameChoiceDialog(
        isPresented: Binding<Bool>,
        title: @autoclosure @escaping () -> String,
        message: @autoclosure @escaping () -> String? = nil,
        seal: String? = "择",
        cancelTitle: String? = "取消",
        actions: @escaping () -> [GameDialogAction]
    ) -> some View {
        modifier(GameDialogBoolModifier(
            isPresented: isPresented,
            title: title,
            message: message,
            seal: seal,
            layout: .choices,
            cancelTitle: cancelTitle,
            actions: actions
        ))
    }

    func gameChoiceDialog<Item>(
        item: Binding<Item?>,
        title: @escaping (Item) -> String,
        message: @escaping (Item) -> String? = { _ in nil },
        seal: String? = "择",
        cancelTitle: String? = "取消",
        actions: @escaping (Item) -> [GameDialogAction]
    ) -> some View {
        modifier(GameDialogItemModifier(
            item: item,
            title: title,
            message: message,
            seal: seal,
            layout: .choices,
            cancelTitle: cancelTitle,
            actions: actions
        ))
    }

    func gameInputDialog(
        isPresented: Binding<Bool>,
        title: String,
        message: String? = nil,
        placeholder: String = "",
        text: Binding<String>,
        keyboardType: UIKeyboardType = .default,
        confirmTitle: String = "确定",
        cancelTitle: String = "取消",
        validator: ((String) -> Bool)? = nil,
        onConfirm: @escaping (String) -> Void
    ) -> some View {
        modifier(GameInputDialogModifier(
            isPresented: isPresented,
            title: title,
            message: message,
            placeholder: placeholder,
            text: text,
            keyboardType: keyboardType,
            confirmTitle: confirmTitle,
            cancelTitle: cancelTitle,
            validator: validator,
            onConfirm: onConfirm
        ))
    }
}
