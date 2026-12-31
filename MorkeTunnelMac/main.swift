// SPDX-License-Identifier: GPL-3.0-or-later
//
// Copyright (C) 2026 Two Dice Ltd
//
// This file is part of the Morke VPN Network Extension, which statically links
// sing-box (https://github.com/SagerNet/sing-box), licensed GPL-3.0-or-later.
// GPLv3 § 5(c) requires the entire work, as a whole, to be licensed under the same
// terms to anyone who comes into possession of a copy — so this file is GNU General
// Public License v3 or later.
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
// PARTICULAR PURPOSE. See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with
// this program. If not, see <https://www.gnu.org/licenses/>.
//
// Corresponding Source (GPLv3 § 6) and the build recipe that produced the object
// code: README.md and BUILD.md in the repository this file is published from.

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
    #if MORKE_PROFILE_CONFIRM
    case .copies(isHeld: true, isRestGone: true):
        controlLog.notice("xpc: copies — the caller's config is cached, no older copy is left (T-CFG-85)")
    case .copies(isHeld: false, isRestGone: true):
        controlLog.notice("xpc: copies — no config of the caller's is cached, no older copy is left (T-CFG-85)")
    case .copies(isHeld: _, isRestGone: false):
        controlLog.error("xpc: copies — an older copy may be left in the extension's files (T-CFG-85)")
    #endif
    }
}
#if MORKE_PROFILE_CONFIRM
Logger(subsystem: MorkeLog.subsystem, category: "tunnel").notice("xpc: a test build with profile-transition-v1 (T-CFG-85)")
#endif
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
