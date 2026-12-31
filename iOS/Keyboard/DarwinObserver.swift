import Foundation

/// Darwin notifications into closures, on the main thread (the keyboard's debug test hooks). Each name has one handler;
/// they stop with the observer.
final class DarwinObserver {
    private var handlers: [String: () -> Void] = [:]

    func observe(_ name: String, _ handler: @escaping () -> Void) {
        let first = handlers[name] == nil
        handlers[name] = handler
        guard first else { return }
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(), { _, observer, name, _, _ in
            guard let observer, let name else { return }
            let me = Unmanaged<DarwinObserver>.fromOpaque(observer).takeUnretainedValue()
            let n = name.rawValue as String
            if Thread.isMainThread { me.handlers[n]?() } else { DispatchQueue.main.async { [weak me] in me?.handlers[n]?() } }
        }, name as CFString, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }
}
