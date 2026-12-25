import AppLock
import SwiftUI

/// What stands in front of the whole app while it is locked, or while iOS shows it from outside.
struct LockScreen: View {
    let lock: AppLock
    /// Whether the app really is in front.
    let isInFront: @MainActor () -> Bool
    @State private var message: String?
    @State private var biometry = Biometry.none

    /// In front of the user and waiting for them. Face ID's own window makes this false for a moment.
    private var isAsking: Bool { lock.isLocked && !lock.isCovered }

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            if !isAsking {
                Image(systemName: "lock.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)
                    .accessibilityLabel(Text(l: "lock.covered"))
            } else if lock.isResettingPIN {
                NewPINPad(onTurnOff: { lock.turnOffInstead() }, onDone: { try lock.finishReset(pin: $0) })
            } else {
                PINPad(title: "lock.enter", message: message, biometry: biometry) {
                    Task { await lock.unlockWithBiometrics(reason: L("lock.reason")) }
                } onFull: { pin in
                    message = lock.unlock(pin: pin).message
                } extra: {
                    ForgotPINButton(lock: lock, message: $message) { _ = await lock.startReset(reason: L("lock.reason.forgot")) }
                }
            }
        }
        .onChange(of: isAsking, initial: true) { _, isAsking in
            guard isAsking else { return }
            biometry = lock.usesBiometrics ? lock.biometry : .none
            Task { await lock.askByItself(reason: L("lock.reason")) }
        }
        .onChange(of: lock.isLocked) { message = nil }
        .task(id: lock.isCovered) {
            // Developers report that iOS sometimes doesn't say the app is active again after Face ID.
            while lock.isCovered, (try? await Task.sleep(for: .milliseconds(500))) != nil {
                if isInFront() { lock.uncover() }
            }
        }
    }
}

struct ForgotPINButton: View {
    let lock: AppLock
    @Binding var message: String?
    let action: () async -> Void

    var body: some View {
        Button {
            guard lock.canReset else {
                message = L("lock.noPasscode")
                return
            }
            Task { await action() }
        } label: { Text(l: "lock.forgot") }.font(.subheadline)
    }
}

#if os(iOS)
/// Finds the window it is in and keeps `LockScreen` in a second window above it. An overlay on the root view would not
/// do: sheets and full-screen covers are drawn over it.
struct LockShield: UIViewRepresentable {
    let lock: AppLock

    final class Finder: UIView {
        var onScene: ((UIWindowScene) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let scene = window?.windowScene { onScene?(scene) }
        }
    }

    func makeCoordinator() -> LockWindow { LockWindow(lock: lock) }

    func makeUIView(context: Context) -> Finder {
        let view = Finder()
        view.isUserInteractionEnabled = false
        view.onScene = { [coordinator = context.coordinator] in coordinator.attach(to: $0) }
        return view
    }

    func updateUIView(_ view: Finder, context: Context) {}

    static func dismantleUIView(_ view: Finder, coordinator: LockWindow) { coordinator.detach() }
}

/// Tells the lock when the app comes and goes, and shows or removes its window. It listens to UIKit and not to SwiftUI's
/// `scenePhase`, because the cover has to be up before iOS takes the picture for the app switcher.
@MainActor
final class LockWindow: NSObject {
    private let lock: AppLock
    private weak var scene: UIWindowScene?
    private weak var previousKey: UIWindow?
    private var window: UIWindow?

    init(lock: AppLock) { self.lock = lock }

    func attach(to scene: UIWindowScene) {
        guard self.scene !== scene else { return }
        let center = NotificationCenter.default
        center.removeObserver(self)
        self.scene = scene
        // Selectors, because these must run at once and not on the next turn of the main queue.
        center.addObserver(self, selector: #selector(willDeactivate), name: UIScene.willDeactivateNotification, object: scene)
        center.addObserver(self, selector: #selector(didEnterBackground), name: UIScene.didEnterBackgroundNotification, object: scene)
        center.addObserver(self, selector: #selector(willEnterForeground), name: UIScene.willEnterForegroundNotification, object: scene)
        center.addObserver(self, selector: #selector(didActivate), name: UIScene.didActivateNotification, object: scene)
        // Launching: Face ID is refused until the app is in front.
        if scene.activationState != .foregroundActive { lock.cover() }
        watch()
    }

    /// Follows the lock itself. SwiftUI may leave a view that is under a full-screen cover without updates.
    private func watch() {
        withObservationTracking {
            _ = (lock.isLocked, lock.isCovered)
        } onChange: { [weak self] in
            Task { @MainActor in self?.watch() }
        }
        update()
    }

    @objc private func willDeactivate() {
        lock.cover()
        update()
    }

    @objc private func didEnterBackground() {
        lock.leave()
        update()
    }

    @objc private func willEnterForeground() {
        lock.enter()
        update()
    }

    @objc private func didActivate() {
        lock.uncover()
        update()
    }

    func update() {
        guard let scene else { return }
        guard lock.hidesApp else {
            close()
            return
        }
        if window == nil {
            let new = UIWindow(windowScene: scene)
            // Above alerts, too.
            new.windowLevel = .alert + 1
            new.rootViewController = UIHostingController(rootView: LockScreen(lock: lock) { [weak scene] in
                scene?.activationState == .foregroundActive
            })
            new.accessibilityViewIsModal = true
            new.isHidden = false
            window = new
        }
        if lock.isLocked, let window, !window.isKeyWindow {
            previousKey = scene.keyWindow
            // iOS draws the keyboard above every window of the app.
            previousKey?.endEditing(true)
            window.makeKey()
        }
    }

    func detach() {
        NotificationCenter.default.removeObserver(self)
        scene = nil
        close()
    }

    private func close() {
        guard let window else { return }
        window.isHidden = true
        self.window = nil
        previousKey?.makeKey()
    }
}
#endif
