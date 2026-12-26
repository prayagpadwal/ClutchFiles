import ClutchFilesCore
import OSLog
import ServiceManagement

/// Opening ClutchFiles at login: on from the first launch, so it is always ready after a restart.
/// The switch in the ClutchFiles window turns it off, and then it stays off.
enum LoginItem {
    private static let log = Logger(subsystem: "app.clutchfiles.ClutchFiles", category: "login")
    private static let firstRun = OneTimeDefault(key: "openAtLogin")

    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Shown under the switch when macOS wants the user to allow it first.
    static var approvalNote: String? {
        SMAppService.mainApp.status == .requiresApproval
            ? "Allow ClutchFiles in System Settings → General → Login Items."
            : nil
    }

    static func turnOnByDefault() {
        do {
            try firstRun.applyIfNeeded { try SMAppService.mainApp.register() }
        } catch {
            log.error("Couldn't turn on open at login: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func set(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
