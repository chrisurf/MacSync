import AppKit
import SwiftUI
import UserNotifications

@main
struct AlpineSyncApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuPanel().environmentObject(model).tint(Brand.accent)
        } label: {
            Image(nsImage: MenuIcon.image(for: model.state, frame: model.spinFrame)).renderingMode(.original)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var sigterm: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        // `pkill Alpine Sync` (e.g. by the installer): stop the daemon cleanly.
        signal(SIGTERM, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        src.setEventHandler { MainActor.assumeIsolated { AppModel.shared.quit() } }
        src.resume()
        sigterm = src
        // Another Alpine Sync runs, or the installed copy should be used instead.
        guard MainActor.assumeIsolated({ Version.launchChecks() }) else { return }
        MainActor.assumeIsolated { AppModel.shared.launch() }
        // Test hook: ALPINESYNC_COMPARE="OLD|NEW" opens the file comparison.
        MainActor.assumeIsolated { FileCompare.launchHookIfRequested() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.daemon.stop() }
    }

    /// Clicking the conflict notification opens the conflict view.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier == "conflicts" {
            DispatchQueue.main.async { MainActor.assumeIsolated { ConflictsWindow.shared.show() } }
        }
        completionHandler()
    }
}

