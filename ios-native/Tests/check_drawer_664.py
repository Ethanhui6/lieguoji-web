"""Run the drawer's actual scheduling code against a controllable UIKit boundary.

No real view is drawn. This checks lifetime, cancellation and one-shot delivery.
The original source is read unmodified except for imports, Objective-C notifications,
and the main queue, which is drained explicitly by the probe.
"""
import os
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
code = (root / "App/DrawerInstantSnapshotCoordinator.swift").read_text(encoding="utf8")
code = code.replace("import SwiftUI\nimport UIKit", "").replace("@objc private", "")
code = code.replace("DispatchQueue.main.async", "TestQueue.enqueue")
code = re.sub(r" *center.addObserver\(self, selector: #selector.*", "", code)
code = code.replace("let center = NotificationCenter.default", "")
code = code.replace("MainActor.assumeIsolated {", "do {")
boundary = r"""
import Foundation
@MainActor enum TestQueue {
    static var items: [@MainActor () -> Void] = []
    static func enqueue(_ work: @escaping @MainActor () -> Void) { items.append(work) }
    static func drain() {
        var count = 0
        while !items.isEmpty {
            count += 1
            precondition(count < 10, "busy loop")
            items.removeFirst()()
        }
    }
}
@MainActor protocol UIViewControllerRepresentable { typealias Context = Void }
@MainActor class UIResponder { var next: UIResponder? }
@MainActor class UIView: UIResponder {
    var backgroundColor: Color?
    var isOpaque = true, isUserInteractionEnabled = true, accessibilityElementsHidden = false, isHidden = false
    var window: UIWindow?
    var superview: UIView?
    func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { self }
    func didMoveToWindow() {}
    enum Color { case clear }
}
class UIEvent {}
class UIWindow: UIView { var windowScene: UIWindowScene? = UIWindowScene() }
class UIWindowScene {
    enum State { case foregroundActive, background }
    var activationState = State.foregroundActive
}
@MainActor class UIApplication {
    enum State { case active }
    static let shared = UIApplication()
    let applicationState = State.active
}
@MainActor class UIViewController: UIResponder {
    var view: UIView!
    var viewIfLoaded: UIView? { view }
    var parent: UIViewController?
    var presentingViewController: UIViewController?
    var transitionCoordinator: UIViewControllerTransitionCoordinator?
    var isBeingPresented = false, isMovingToParent = false, isBeingDismissed = false, isMovingFromParent = false
    func loadView() {}
    func viewDidLoad() {}
    func viewWillAppear(_ animated: Bool) {}
    func viewDidAppear(_ animated: Bool) {}
    func viewWillDisappear(_ animated: Bool) {}
    func viewDidDisappear(_ animated: Bool) {}
    func viewDidLayoutSubviews() {}
}
class UIViewControllerTransitionCoordinatorContext {
    var isCancelled = false
}
@MainActor final class UIViewControllerTransitionCoordinator {
    enum Key { case to }
    var isInteractive = false, accepts = true
    var to: UIViewController?
    var callbacks: [(UIViewControllerTransitionCoordinatorContext) -> Void] = []
    func viewController(forKey key: Key) -> UIViewController? { to }
    func animate(alongsideTransition: (() -> Void)?, completion: @escaping (UIViewControllerTransitionCoordinatorContext) -> Void) -> Bool {
        if accepts { callbacks.append(completion) }
        return accepts
    }
    func notifyWhenInteractionChanges(_ done: @escaping (UIViewControllerTransitionCoordinatorContext) -> Void) {
        callbacks.append(done)
    }
    func finish(_ cancelled: Bool = false) {
        let context = UIViewControllerTransitionCoordinatorContext()
        context.isCancelled = cancelled
        let delivery = callbacks
        callbacks.removeAll()
        delivery.forEach { $0(context) }
    }
}
"""
tests = r"""
@main struct Check {
    @MainActor static func main() {
        typealias C = DrawerInstantSnapshotCoordinator.Controller
        var count = 0
        func make() -> C {
            let c = C()
            c.update { count += 1 }
            c.loadView()
            c.viewDidLoad()
            c.view.window = UIWindow()
            c.view.didMoveToWindow()
            return c
        }
        do {
            let c = make()
            let t = UIViewControllerTransitionCoordinator()
            c.transitionCoordinator = t
            c.viewDidLayoutSubviews()
            c.viewDidAppear(true)
            precondition(count == 0)
            TestQueue.drain()
            precondition(count == 0 && t.callbacks.count == 1)
            c.update { count += 2 }
            t.finish()
            TestQueue.drain()
            c.viewDidAppear(false)
            TestQueue.drain()
            precondition(count == 2)
        }
        do {
            let c = make()
            c.viewDidLayoutSubviews()
            c.teardown()
            TestQueue.drain()
            precondition(count == 2)
        }
        do {
            let c = make()
            c.view.window?.windowScene?.activationState = .background
            c.viewDidLayoutSubviews()
            TestQueue.drain()
            precondition(count == 2)
            c.view.window?.windowScene?.activationState = .foregroundActive
            c.handleDidActivate(Notification(name: Notification.Name("active")))
            TestQueue.drain()
            precondition(count == 3)
        }
        do {
            let c = make()
            let t = UIViewControllerTransitionCoordinator()
            t.to = c
            c.transitionCoordinator = t
            c.viewDidLayoutSubviews()
            TestQueue.drain()
            t.finish(true)
            c.viewDidDisappear(true)
            TestQueue.drain()
            precondition(count == 3)
        }
        do {
            let c = make()
            let t = UIViewControllerTransitionCoordinator()
            c.transitionCoordinator = t
            c.viewDidLayoutSubviews()
            TestQueue.drain()
            c.isBeingDismissed = true
            c.viewWillDisappear(true)
            t.finish(true)
            c.isBeingDismissed = false
            c.viewDidAppear(true)
            TestQueue.drain()
            precondition(count == 4)
        }
        do {
            let c = make()
            let t = UIViewControllerTransitionCoordinator()
            c.transitionCoordinator = t
            t.accepts = false
            c.viewDidLayoutSubviews()
            TestQueue.drain()
            precondition(count == 5)
        }
        do {
            let c = make()
            c.viewDidAppear(true)
            c.view.window = nil
            c.view.didMoveToWindow()
            TestQueue.drain()
            precondition(count == 5)
            c.view.window = UIWindow()
            c.view.didMoveToWindow()
            TestQueue.drain()
            precondition(count == 6)
        }
        print("PASS drawer completion, replacement, dismantle, inactive window, cancel, reattach and no coordinator")
    }
}
"""
with tempfile.TemporaryDirectory(prefix="lgj-drawer-") as tmp:
    swift = Path(tmp) / "Probe.swift"
    exe = Path(tmp) / ("check.exe" if os.name == "nt" else "check")
    swift.write_text(boundary + code + tests, encoding="utf8")
    subprocess.run([os.environ.get("SWIFTC", "swiftc"), "-swift-version", "5", "-parse-as-library",
                    str(swift), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
