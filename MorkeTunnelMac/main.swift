import Foundation
import NetworkExtension
import OSLog
import MorkeShared

let tunnelControl = TunnelControlListener.machService { event in
    let controlLog = Logger(subsystem: MorkeLog.subsystem, category: "tunnel")
    switch event {
    case .accepted:
        controlLog.notice("xpc: a connection from the app accepted (T-MAC-26h)")
    case .put(.cached):
        controlLog.notice("xpc: put — config cached for every start (T-MAC-26h)")
    case .put(.refused(let reason, let code?)):
        controlLog.error("xpc: put refused — \(reason.rawValue, privacy: .public), errno=\(code, privacy: .public) (T-MAC-26h)")
    case .put(.refused(let reason, nil)):
        controlLog.error("xpc: put refused — \(reason.rawValue, privacy: .public) (T-MAC-26h)")
    case .revoke(.removed):
        controlLog.notice("xpc: revoke — the config cache is gone (T-MAC-26h)")
    case .revoke(.nothingToRemove):
        controlLog.notice("xpc: revoke — no cached config, nothing to remove (T-MAC-26h)")
    case .revoke(.keptAnotherUsers):
        controlLog.notice("xpc: revoke — the cached config is another macOS user's, kept (T-MAC-26h)")
    case .revoke(.failed(let code?)):
        controlLog.error("xpc: revoke — the config cache could not be removed, errno=\(code, privacy: .public) (T-MAC-26h)")
    case .revoke(.failed(nil)):
        controlLog.error("xpc: revoke — the config cache could not be removed, errno unavailable (T-MAC-26h)")
    case .killSwitch(let on, .set):
        controlLog.notice("xpc: Kill Switch \(on ? "on" : "off", privacy: .public) — the cached config's start follows it (T-MAC-26h)")
    case .killSwitch(let on, .nothingHeld):
        controlLog.notice("xpc: Kill Switch \(on ? "on" : "off", privacy: .public) — no cached config, nothing to set (T-MAC-26h)")
    case .killSwitch(let on, .failed(let code?)):
        controlLog.error("xpc: Kill Switch \(on ? "on" : "off", privacy: .public) — the cached config could not be updated, errno=\(code, privacy: .public) (T-MAC-26h)")
    case .killSwitch(let on, .failed(nil)):
        controlLog.error("xpc: Kill Switch \(on ? "on" : "off", privacy: .public) — the cached config could not be updated, errno unavailable (T-MAC-26h)")
    case .state(held: true):
        controlLog.notice("xpc: state — a config is cached (T-MAC-26h)")
    case .state(held: false):
        controlLog.notice("xpc: state — no config a start would run (T-MAC-26h)")
    case .analytics(answered: true):
        controlLog.notice("xpc: analytics — the tunnel document sent (T-MAC-33)")
    case .analytics(answered: false):
        controlLog.notice("xpc: analytics — no tunnel document, nothing sent (T-MAC-33)")
    case .eraseAnalytics(let kind, let reply):
        let what = switch kind {
        case .reset?: "Reset"
        case .accountDeletion?: "account deletion"
        case nil: "unknown kind"
        }
        switch reply {
        case .removed:
            controlLog.notice("xpc: analytics erase — \(what, privacy: .public), the numbers removed (T-MAC-33)")
        case .nothingToRemove:
            controlLog.notice("xpc: analytics erase — \(what, privacy: .public), nothing to remove (T-MAC-33)")
        case .failed:
            controlLog.error("xpc: analytics erase — \(what, privacy: .public), not done; the app keeps it owed (T-MAC-33)")
        }
    }
}
tunnelControl.resume()
Logger(subsystem: MorkeLog.subsystem, category: "tunnel").notice("xpc: listening on the Mach service, our app only (T-MAC-26h)")
TunnelControl.watchIdleExit {
    Logger(subsystem: MorkeLog.subsystem, category: "tunnel")
        .notice("xpc: no tunnel, no start and no request for \(TunnelControl.idleExitInterval.components.seconds, privacy: .public) s; the process exits (T-MAC-27)")
    exit(EXIT_SUCCESS)
}

autoreleasepool {
    NEProvider.startSystemExtensionMode()
}

dispatchMain()
