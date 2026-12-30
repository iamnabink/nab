import Foundation
import ServiceManagement

/// Opens Nab when you log in. It's turned on once, the first time Nab runs from an Applications folder,
/// so turning it off later sticks.
public struct LoginItem {
    static let doneKey = "loginItemSetUp"
    var status: () -> SMAppService.Status = { SMAppService.mainApp.status }
    var register: () throws -> Void = { try SMAppService.mainApp.register() }

    public init() {}

    init(status: @escaping () -> SMAppService.Status, register: @escaping () throws -> Void) {
        self.status = status
        self.register = register
    }

    /// Skips copies run from Downloads or a build folder: macOS would open that copy at every login.
    /// If macOS refuses, the next launch tries again.
    public func setUpOnce(app: URL = Bundle.main.bundleURL, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Self.doneKey),
              app.deletingLastPathComponent().pathComponents.contains("Applications") else { return }
        // Already on, or turned off in System Settings: leave it as it is.
        if status() != .enabled, status() != .requiresApproval {
            do { try register() } catch {
                NSLog("Nab: couldn't turn on opening at login: %@", error.localizedDescription)
                return
            }
        }
        defaults.set(true, forKey: Self.doneKey)
    }
}
