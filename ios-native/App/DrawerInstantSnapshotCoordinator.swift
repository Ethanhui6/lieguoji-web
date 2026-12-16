import SwiftUI
import UIKit

struct DrawerInstantSnapshotCoordinator: UIViewControllerRepresentable {
    let didSettle: () -> Void

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.update(didSettle: didSettle)
        return controller
    }

    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.update(didSettle: didSettle)
    }

    static func dismantleUIViewController(_ uiViewController: Controller, coordinator: Void) {
        uiViewController.teardown()
    }

    final class Controller: UIViewController {
        private var onSettle: (() -> Void)?
        private var isDone = false
        private var hasAppeared = false
        private var hasLaidOut = false
        private var isAbsent = false
        private var nextToken: UInt64 = 0
        private var scheduledToken: UInt64?
        private weak var observedCoordinator: AnyObject?
        private weak var finishedCoordinator: AnyObject?

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        override func loadView() {
            let passthrough = PassthroughView()
            passthrough.backgroundColor = .clear
            passthrough.isOpaque = false
            passthrough.isUserInteractionEnabled = false
            passthrough.accessibilityElementsHidden = true
            passthrough.onWindowChange = { [weak self] in
                guard let self, !self.isDone else { return }
                if self.viewIfLoaded?.window == nil {
                    self.scheduledToken = nil
                } else {
                    self.scheduleEvaluation()
                }
            }
            view = passthrough
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            guard !isDone else { return }
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(handleDidActivate(_:)), name: UIScene.didActivateNotification, object: nil)
            center.addObserver(self, selector: #selector(handleDidActivate(_:)), name: UIApplication.didBecomeActiveNotification, object: nil)
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            isAbsent = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !isDone else { return }
            hasAppeared = true
            isAbsent = false
            scheduleEvaluation()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard !isDone else { return }
            isAbsent = true
            scheduledToken = nil
            let enclosing = enclosingControllers()
            if let coordinator = enclosing.compactMap({ $0.transitionCoordinator }).first {
                observe(coordinator, enclosing: enclosing)
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            isAbsent = true
            scheduledToken = nil
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            guard !isDone, !hasLaidOut else { return }
            hasLaidOut = true
            scheduleEvaluation()
        }

        func update(didSettle: @escaping () -> Void) {
            guard !isDone else { return }
            onSettle = didSettle
        }

        func teardown() {
            guard !isDone else { return }
            isDone = true
            scheduledToken = nil
            observedCoordinator = nil
            finishedCoordinator = nil
            onSettle = nil
            (viewIfLoaded as? PassthroughView)?.onWindowChange = nil
            NotificationCenter.default.removeObserver(self)
        }

        @objc private func handleDidActivate(_ notification: Notification) {
            guard !isDone else { return }
            if let scene = notification.object as? UIWindowScene,
               let current = viewIfLoaded?.window?.windowScene,
               scene !== current {
                return
            }
            scheduleEvaluation()
        }

        private func scheduleEvaluation() {
            guard !isDone, scheduledToken == nil else { return }
            nextToken &+= 1
            let token = nextToken
            scheduledToken = token
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.scheduledToken == token else { return }
                    self.scheduledToken = nil
                    self.evaluate()
                }
            }
        }

        private func evaluate() {
            guard !isDone, !isAbsent, hasAppeared || hasLaidOut, isInActiveVisibleWindow else { return }
            let enclosing = enclosingControllers()
            if let coordinator = enclosing.compactMap({ $0.transitionCoordinator }).first(where: { ($0 as AnyObject) !== finishedCoordinator }) {
                observe(coordinator, enclosing: enclosing)
                return
            }
            guard observedCoordinator == nil, !enclosing.contains(where: { $0.isBeingDismissed || $0.isMovingFromParent }) else { return }
            let callback = onSettle
            teardown()
            callback?()
        }

        private func observe(_ coordinator: UIViewControllerTransitionCoordinator, enclosing: [UIViewController]) {
            let token = coordinator as AnyObject
            guard observedCoordinator !== token, finishedCoordinator !== token else { return }
            let toVC = coordinator.viewController(forKey: .to)
            let isAppearing = enclosing.contains { $0.isBeingPresented || $0.isMovingToParent || (toVC != nil && $0 === toVC) }
            let isDismissing = enclosing.contains { $0.isBeingDismissed || $0.isMovingFromParent }
            observedCoordinator = token
            let handle: (UIViewControllerTransitionCoordinatorContext, Bool) -> Void = { [weak self, weak token] context, markFinished in
                MainActor.assumeIsolated {
                    guard let self, !self.isDone, let token, self.observedCoordinator === token else { return }
                    self.observedCoordinator = nil
                    if markFinished { self.finishedCoordinator = token }
                    if context.isCancelled ? isAppearing : isDismissing { return }
                    self.isAbsent = false
                    self.scheduleEvaluation()
                }
            }
            let attached = coordinator.animate(alongsideTransition: nil) { handle($0, true) }
            guard !attached, observedCoordinator === token else { return }
            observedCoordinator = nil
            if coordinator.isInteractive {
                observedCoordinator = token
                coordinator.notifyWhenInteractionChanges { handle($0, false) }
            } else {
                finishedCoordinator = token
                scheduleEvaluation()
            }
        }

        private var isInActiveVisibleWindow: Bool {
            guard let view = viewIfLoaded, !view.isHidden, let window = view.window, !window.isHidden else { return false }
            return window.windowScene.map { $0.activationState == .foregroundActive } ?? (UIApplication.shared.applicationState == .active)
        }

        private func enclosingControllers() -> [UIViewController] {
            var result: [UIViewController] = []
            var presenter: UIViewController?
            var responder: UIResponder? = self
            var visited = Set<ObjectIdentifier>()
            while let current = responder, !(current is UIWindow), visited.insert(ObjectIdentifier(current)).inserted {
                if let vc = current as? UIViewController {
                    if let presenter, vc === presenter { break }
                    var node: UIViewController? = vc
                    while let parent = node {
                        if !result.contains(where: { $0 === parent }) { result.append(parent) }
                        node = parent.parent
                    }
                    presenter = presenter ?? result.last?.presentingViewController
                }
                responder = current === self ? viewIfLoaded?.superview : current.next
            }
            return result
        }
    }

    private final class PassthroughView: UIView {
        var onWindowChange: (@MainActor () -> Void)?

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            nil
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChange?()
        }
    }
}
