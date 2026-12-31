# Export manifest

The definitive statement of what this repository contains, why each file is in
it, and how to regenerate it from the Morke source tree deterministically.

Two audiences. If you received this repository, it tells you the source set is
complete and lets you verify it. If you maintain it, it is the rule that decides
whether a new file belongs here — and the rule matters more than the list below,
because the list changes.

---

## The membership rule

> A file belongs in this repository **if and only if** it is either
>
> **(1)** compiled or linked into the tunnel extension, `MorkeTunnel.appex` on
> iOS and tvOS or the system extension `tech.twodice.morke.tunnel.systemextension` on
> macOS, or
> **(2)** required to generate, install or run that object code — bundle
> configuration, entitlements, privacy manifest, and the build recipe and
> settings.
>
> Nothing else. Not proximity in the source tree, not shared authorship, not
> "it seemed related".

Limb (1) is GPLv3 § 5(c): *"You must license the entire work, as a whole, under
this License to anyone who comes into possession of a copy … regardless of how
they are packaged."* Applied to a static link, that reaches everything compiled
into the extension.

Limb (2) is GPLv3 § 1: Corresponding Source is *"all the source code needed to
generate, install, and … run the object code and to modify the work, including
scripts to control those activities."* A privacy manifest and an entitlements
file are not source code in the everyday sense, but without them the object code
cannot be generated or installed, so they are inside the definition.

**Applying the rule when something changes:**

- A new file in `MorkeTunnel/` → in. The iOS and Apple TV extension targets
  share this file-system-synchronized Xcode group. Each takes `Info.plist`
  through its build settings. The Mac system extension lists its sources
  explicitly, so check its Compile Sources phase as well.
- A file that only the Mac system extension compiles → in. Its executable
  host, `MorkeTunnelMac/main.swift`, lives outside the group so that neither
  app extension gets a `main.swift`.
- A new file in `MorkeShared/` → in. The whole module is linked.
- A new module linked by the extension → the whole module joins the perimeter,
  and its own licence position has to be settled before it does. Adding one is
  also constrained independently: the extension's link set is a Packet-Tunnel
  memory budget, not a module boundary.
- A file that the app links but the extension does not → **out**. That is the
  entire closed half of the tree and it stays closed.
- Renaming or moving a file inside the perimeter → still in; update the list.

---

## Resolved list — 2026-12-31 · 27.3.0 (20)

Left column is the path **in this repository**. `MorkeShared/` is published flat;
in the Morke tree it lives at `MorkeKit/Sources/MorkeShared/`. The macOS
`Info.plist` is published as `macOS/MorkeTunnel-macOS-Info.plist`; in the Morke
tree it lives at `Config/MorkeTunnel-macOS-Info.plist` (section B). Nothing else is
remapped.

**40 files in all.** Section A has 24 source files, B has 5 build inputs and
D has 11 files. Section C records the history of the Mac build and adds no
files. The line counts use `wc -l`.

### A. Compiled into the extension — GPLv3 § 5(c)

| Published path | SHA-256 | Lines |
|---|---|---|
| `MorkeTunnel/PacketTunnelProvider.swift` | `bdafbe8cb6a5656a42c70e39d09f7051b5f27ad881d99ae5bd794448055c2a2e` | 749 |
| `MorkeTunnel/SingBoxTunnel.swift` | `a36a936adf69ecec504715400c26cb9f0d0d1e6c2b0d99ed4326130957b307fb` | 403 |
| `MorkeTunnel/TunnelAnalytics.swift` | `432462c3df7d7a89a54727ff57a1ca54965c6c3a31f75e0d466610866258dd06` | 335 |
| `MorkeTunnel/ExtensionPlatformInterface.m` | `94b8c35554507275c89a528f155abacac1413d160a57c272c49f6a1c140fe728` | 699 |
| `MorkeTunnel/ExtensionPlatformInterface.h` | `76b52d4531a374f51da5e77e4a76ca2c700e2ba4e8e8b47e3c38fbe5346db1a7` | 48 |
| `MorkeTunnel/MorkeDefaultInterface.h` | `b202fa1426a0da953b1ddf9a5ae115ea64d38b699824e9506b914b0e496ca569` | 77 |
| `MorkeTunnel/MorkeTunnelNetHelpers.c` | `a2a86e01843d2cd8800e54e2a49f3efe49b35465e06cd8c612fd5b34bc49b22b` | 133 |
| `MorkeTunnel/MorkeTunnelNetHelpers.h` | `19a29d8786ac6e78d5812bc07ba3cdd2bedeeedce2393afdec5f1ae27b392807` | 77 |
| `MorkeTunnel/MorkeTunnel-Bridging-Header.h` | `26500584e75824507b3881ad56456a6939f4107752ef94f10d3a93af5da6960a` | 26 |
| `MorkeTunnelMac/main.swift` | `eb2619e204ef39e2fd6e0ae0b352b644a2e9b3569f8b854adbfc248a92bdf2d6` | 107 |
| `MorkeShared/AbandonedStart.swift` | `2e569bb2517b7870611e3db9ddbe3beb7c74fb1fbf86571956fc84ff0cdda9ca` | 67 |
| `MorkeShared/AnalyticsLedger.swift` | `5a544c128b6f7cb18c950c8234242a728039f715826c68a38e63d9cfad39c7af` | 722 |
| `MorkeShared/AppGroup.swift` | `07cada53a511cae4867d4ca1289f8f010bbaf08307547d619986907c483a007a` | 699 |
| `MorkeShared/DeviceLogFile.swift` | `372981f9b610917e8f3b0a8d57beed9a86d0aedaf85a783f35025bca18f8b2e7` | 350 |
| `MorkeShared/MorkeLog.swift` | `bf367528598169ba5f62d39f3901bd768d920d73d7841ae2ee9982a995a7770c` | 45 |
| `MorkeShared/SharedKeychain.swift` | `5af9c25aa1349b84791eea669eb838498d7d7a0df788dab32d18539d81f9512d` | 222 |
| `MorkeShared/SingBoxConfig.swift` | `da56c239d5d0649d529fc4b089d644b6f30c9e39e53b0a95037c2fa8b0210b97` | 49 |
| `MorkeShared/SingBoxConfigStrip.swift` | `dc7c9c973092401fdd031e386f1e1f4a6d56fdd88017d6b4aac78321e0d7aef0` | 214 |
| `MorkeShared/SingBoxGVisorStack.swift` | `82ac8e4347aa140235c41e4c5629dd231d41996dfc1ffe9856dc988c97884d30` | 78 |
| `MorkeShared/TunnelConfigCache.swift` | `c0212075342d738cfef7fee45356b24b763de2dd52b96487e85c4f8bfd1bcce7` | 402 |
| `MorkeShared/TunnelControl.swift` | `ec78a443535b64aee47e133280a9e7384b81d3ff3676d2e19dbe351a9741b5fa` | 972 |
| `MorkeShared/TunnelDiagnostics.swift` | `f8c031b05fc95a905086d45c4b2fc4b4bb82bffdd2b4ab9b7e820a2c034807f7` | 223 |
| `MorkeShared/TunnelExtensionConstants.swift` | `5f59f0dc6e4ffaa30e765af3440826cb1f60d5d8fb72b6bad4dfbd7fd24e23f6` | 51 |
| `MorkeShared/VPNSurfaceState.swift` | `8cf69ac367f537a5e6a7318154d4e970dc73f63f14b00c40757f82423633ef18` | 125 |

**24 files, 6 873 lines.** That includes 809 lines of licence notices and
their separating blank lines. The remaining 6 064 lines count all platforms
and conditional code.

**Which extension compiles what.** All three compile `PacketTunnelProvider.swift`,
`SingBoxTunnel.swift`, `TunnelAnalytics.swift`, `ExtensionPlatformInterface.m`
and `MorkeTunnelNetHelpers.c` with the four headers in `MorkeTunnel/`. Only
`MorkeTunnel (macOS)` also compiles `MorkeTunnelMac/main.swift`. All three
link `MorkeShared` and `Libbox.xcframework`. [BUILD.md](BUILD.md) §§ 3–4
give the target settings.

> **On that number.** The perimeter was measured at **2 079 lines** on
> 2026-09-04 *before* the GPLv3 § 5(b) notices were written into these files;
> that figure is re-measured here and confirmed exactly. Adding the notices —
> 25 lines to each of the 7 tunnel files, 40 to each of the 6 `MorkeShared`
> files — took it to **2 494**. Both numbers are correct for their moment;
> neither supersedes the other. Quote 2 079 when talking about the size of the
> code, 2 494 when talking about the size of the files.
>
> **Re-measured 2026-09-11: 14 files, 3 002 lines.** That is the 2 494 above plus
> 508 — `VPNSurfaceState.swift` is new (235 lines, with the same 40-line notice as
> its neighbours), `AppGroup.swift` grew by 161, `PacketTunnelProvider.swift` by
> 109 and `SharedKeychain.swift` by 3. No existing notice changed, so the code
> without notices is 3 002 − (7 × 25 + 7 × 40) = **2 547** lines. For this
> snapshot quote 2 547 for the code and 3 002 for the files; the 2026-09-04 pair
> stays correct for its moment.
>
> **Re-measured 2026-09-23: 14 files, 3 033 lines.** That is 3 002 plus 31 —
> `ExtensionPlatformInterface.m` grew by 21 (the three platform-interface methods
> libbox `v1.14` added, and one it dropped) and `TunnelDiagnostics.swift` by 10 (a
> change made after 2026-09-11 that this list had not yet recorded). No notice
> changed, so the code without notices is 3 033 − 455 = **2 578** lines.
>
> **Re-measured 2026-10-04: 14 files, 3 062 lines.** That is 3 033 plus 29 —
> `SingBoxTunnel.swift` grew by 29 (T-CFG-67: it deletes the plaintext
> `configuration.json` an earlier engine left, before the engine starts). No notice
> changed, so the code without notices is 3 062 − 455 = **2 607** lines.
>
> **Re-measured 2026-11-19: 20 files, 6 213 lines.** That is 3 062 plus 3 151. Six files are new,
> 2 540 lines between them: `MorkeTunnel/TunnelAnalytics.swift` (396, the 25-line tunnel notice) and,
> each with the 40-line `MorkeShared` notice, `AnalyticsLedger.swift` (961), `SingBoxConfigStrip.swift`
> (159), `SingBoxGVisorStack.swift` (106), `TunnelConfigCache.swift` (524) and `TunnelControl.swift`
> (394). The fourteen already listed grew by 611 net: `AppGroup.swift` +299, `PacketTunnelProvider.swift`
> +141, `SingBoxTunnel.swift` +91, `MorkeTunnelNetHelpers.c` +24, `SharedKeychain.swift` +17,
> `MorkeTunnelNetHelpers.h` +15, `TunnelDiagnostics.swift` +14, `TunnelExtensionConstants.swift` +7,
> `ExtensionPlatformInterface.h` +4, `VPNSurfaceState.swift` +2, `SingBoxConfig.swift` +1,
> `MorkeLog.swift` −1, `ExtensionPlatformInterface.m` −3, the bridging header unchanged. Every file
> still carries its notice (the SPDX check in the release checklist, step 3), so the notices are
> 8 × 25 + 12 × 40 = 680 lines and the code without them is 6 213 − 680 = **5 533** lines.
>
> **Re-measured 2026-11-23: 21 files, 6 288 lines.** That is 6 213 plus `MorkeTunnelMac/main.swift`
> (75 lines), the macOS system extension's host, which joined this list because the Mac app has been
> conveyed since 27.0.0 (4) (section C). The twenty files above are unchanged, digest for digest. `main.swift`
> had no licence notice of its own in that export. The scope notice in
> [COPYING-SCOPE.md](COPYING-SCOPE.md) covered every file under GPL-3.0-or-later. So
> the notices are still 680 lines and the code without them is 6 288 − 680 = **5 608** lines.
>
> **Re-measured 2026-12-01 (27.1.0 (6), sing-box `v1.14.6`): 21 files, 6 290 lines.** That is 6 288 plus 2:
> `PacketTunnelProvider.swift` and `SingBoxTunnel.swift` grew by one line each, comments naming the
> `v1.14.6` engine (P107b). No notice changed, so the code without them is 6 290 − 680 = **5 610** lines.
> In section B, `PrivacyInfo.xcprivacy` grew from 95 to 101 lines, its comments re-measured for the same
> engine (P107b); its declarations did not change. Every other row of A and B, and the three
> `singbox-fork/` digests of D (re-derived by P107), match the tree digest for digest; the export set is
> exactly the 26 rows of A and B. The safety sweep below, run on the three changed files, finds only what
> it found before.
>
> **Re-measured 2026-12-09 (27.2.0 (7), sing-box `v1.14.6` unchanged): 21 files, 4 684 lines.** That is 6 290
> minus 1 606. Every row of A changed. Most of the drop is P181's removal of every code comment (the
> maintainer's no-comments rule, 2026-12-06): twelve files changed by comments alone (`AnalyticsLedger.swift`,
> `TunnelConfigCache.swift`, `SingBoxTunnel.swift`, `TunnelDiagnostics.swift`, `SingBoxConfigStrip.swift`,
> `MorkeTunnelNetHelpers.c`, `SingBoxGVisorStack.swift`, `TunnelExtensionConstants.swift`,
> `ExtensionPlatformInterface.h`, `MorkeLog.swift`, `SingBoxConfig.swift` and the bridging header). Code changed
> in the other nine as well: `TunnelControl.swift` (+106 net), `AppGroup.swift` (−224 net),
> `PacketTunnelProvider.swift` (−231), `ExtensionPlatformInterface.m` (−120), `SharedKeychain.swift` (−133),
> `VPNSurfaceState.swift` (−112), `TunnelAnalytics.swift` (−92), `MorkeTunnelNetHelpers.h` (−44) and
> `MorkeTunnelMac/main.swift` (−4), by P159, P164, P172b, P174c, P177b, P202, P212, P220, P239 and P252
> (`git log 5002d42e..` on the perimeter). No file joined or left the
> perimeter, no `import`, `#import`, `#include` or `@import` line changed, and every licence notice is the 27.1.0
> notice byte for byte, so the notices are still 680 lines and the code without them is 4 684 − 680 =
> **4 004** lines. In section B, `PrivacyInfo.xcprivacy` (101 → 34), `MorkeTunnel-macOS.entitlements` (31 → 24) and
> `macOS/MorkeTunnel-macOS-Info.plist` (57 → 37) lost only their XML comments; their keys and values did not
> change. B totals 5 files, 144 lines. The three `singbox-fork/` digests of D and the `LICENSE` digest match.
> The export set is exactly the 26 rows of A and B. The safety sweep below finds only the plist DTD URLs, the
> GPL notice URLs, the keychain's `kSecClassGenericPassword` and the analytics erase `token`, and no
> `URLSession` (P263).
>
> **Re-measured 2026-12-16 (27.2.1 (8), sing-box `v1.14.6` unchanged): 21 files, 4 806 lines.** That is 4 684
> plus 122. Six rows of A changed: `AppGroup.swift` (+96, P279 and P341), `PacketTunnelProvider.swift` (+27,
> P341), `SharedKeychain.swift` (+6, P341), `TunnelConfigCache.swift` (−7, P327), and `SingBoxConfigStrip.swift` and
> `TunnelDiagnostics.swift` (same length, P346) (`git log 4c89bbdc..` on the perimeter). No file joined or left the
> perimeter, the two extension targets' sources, frameworks and packages are unchanged in the project, no `import`,
> `#import`, `#include` or `@import` line changed, and every licence notice is the 27.2.0 notice byte for byte, so the
> notices are still 680 lines and the code without them is 4 806 − 680 = **4 126** lines. Section B and the
> `singbox-fork/` digests of D match. The export set is exactly the 26 rows of A and B (P353).
>
> **Re-measured 2026-12-24 (engine `1.14.6-morke.2`, sing-box `v1.14.6` unchanged): 22 files, 5 249 lines.** That is
> 4 806 plus 443. One file joined, `MorkeTunnel/MorkeDefaultInterface.h` (77 lines, the choice of the network interface the
> engine is told about, P457 and P486). Eleven rows of A changed: `TunnelDiagnostics.swift` (+73),
> `AppGroup.swift` (+68), `ExtensionPlatformInterface.m` (+55), `TunnelAnalytics.swift` (+31), `MorkeTunnelNetHelpers.c`
> (+28), `PacketTunnelProvider.swift` (+25), `SingBoxConfigStrip.swift` (+25), `AnalyticsLedger.swift` (+23),
> `SingBoxTunnel.swift` (+23), `MorkeTunnelNetHelpers.h` (+15) and `VPNSurfaceState.swift` (same length), by P396, P398 to
> P402, P457, P486 and P497 (`git log 9a41d2ac..` on the perimeter). One `#include` joined, the new header's own in
> `ExtensionPlatformInterface.m`; the header itself includes only system headers and `MorkeTunnelNetHelpers.h`. Every
> earlier licence notice is the 27.2.1 notice byte for byte, and the new file carries the 25-line tunnel notice, so the
> notices are 9 × 25 + 12 × 40 = 705 lines and the code without them is 5 249 − 705 = **4 544** lines. In section B,
> `MorkeTunnel/Info.plist` grew from 31 to 35 lines (P392: it declares `arm64` as a required device capability); B totals
> 5 files, 148 lines. Of the `singbox-fork/` files of D only the patch changed.
> The export set is exactly the 27 rows of A and B. The safety sweep below finds only the plist DTD URLs, the licence
> notices' URLs, the keychain's `kSec` constants, the analytics erase `token` and the name of the configuration
> cache's `.used-token` file, and no `URLSession` (P459).
>
> **2026-12-25 (P503): 22 files, 5 390 lines.** Only `PacketTunnelProvider.swift` changed (+141: on the iPhone the extension
> tells the widget and the Control Center switch about its start as well as its stop); no file and no `#include` joined, the notices
> stay 705 lines, the code without them is **4 685** lines.
>
> **2026-12-25 (P517): 23 files, 5 754 lines.** `MorkeShared/DeviceLogFile.swift` joined by the rule for `MorkeShared/` (350 lines, 39 of
> them the notice); its code compiles only with `MORKE_DEVICE_LOG`, so a shipped extension holds none of it. `PacketTunnelProvider.swift`
> grew by the 14 lines of its calls. The notices are 744 lines, the code without them **5 010**.
>
> **2026-12-25 (P518): 23 files, 5 840 lines.** `SingBoxConfigStrip.swift` (+70) and `TunnelDiagnostics.swift` (+16): a failed start is
> written by its stage, never by the engine's text. The notices stay 744 lines, the code without them is **5 096** lines.

> **2026-12-29 · 27.3.0 (18) · 24 files, 6 817 lines.** Since `v27.2.2-15`,
> `MorkeTunnel/MorkeDefaultInterface.h`, `MorkeShared/DeviceLogFile.swift` and
> `MorkeShared/AbandonedStart.swift` have joined. All the previous files remain. The Mac host now
> carries the same notice as the nine files in `MorkeTunnel/`. Counting those
> notices and the fourteen dual-licence notices gives 10 × 25 + 13 × 40 + 39
> = 809 lines. `DeviceLogFile.swift` has no blank line after its notice.

> **2026-12-31 · 27.3.0 (20) · 24 files, 6 873 lines.** Since the list of build 18 two files changed:
> `MorkeTunnel/PacketTunnelProvider.swift` (+1) and `MorkeShared/TunnelControl.swift` (+55). On the Mac a start that
> failed ends the extension's process. No file joined or left, and the notices are unchanged.

The three targets' explicit links and the Mac Compile Sources list are
unchanged since that tag. On iOS, `PacketTunnelProvider.swift` imports
Apple's WidgetKit to refresh the widget and Control Center control. Like
NetworkExtension, it is a system framework.

### B. Build inputs — GPLv3 § 1, for iOS, tvOS and macOS

| Published path | SHA-256 | Lines |
|---|---|---|
| `MorkeTunnel/Info.plist` | `c663970e0c0de502e4dba14a6c1b95e17617672f73d35df98a1dde5f1dc74c89` | 35 |
| `MorkeTunnel/MorkeTunnel.entitlements` | `9f4f660b84a0a6dd151d1211f56cc51e15398a4e88d10102be6ed5124628e1ec` | 18 |
| `MorkeTunnel/PrivacyInfo.xcprivacy` | `037cd7492f3f075aaf579d5b8b5a68627c8e682e345c194e159596e624f0a169` | 42 |
| `MorkeTunnel/MorkeTunnel-macOS.entitlements` | `dcd15a4e371462f896c25805df9f84b2de2ee3fd4481a632640887ca5c4fb438` | 24 |
| `macOS/MorkeTunnel-macOS-Info.plist` | `122f6bfc7270bb6f8b5922dc4a64acaded215ffbd9cde2370799ca1c50177ef4` | 37 |

**5 files, 156 lines.** The two app extensions use the same `Info.plist`
(`CFBundlePackageType = XPC!`) and `PrivacyInfo.xcprivacy`. The latter now
declares the UserDefaults API with reason `1C8F.1`. The Apple TV target names
`Config/MorkeTunnel-tvOS.entitlements` in the project. Its contents are
identical to `MorkeTunnel/MorkeTunnel.entitlements`, so one copy serves both.

The last two files are the Mac system extension's entitlements and plist.
The plist sets `CFBundlePackageType = SYSX`, `NEProviderClasses` and
`NEMachServiceName`. The Mac target bundles no resources. See
[BUILD.md](BUILD.md) §§ 3–4 for the settings and paths to use.

### C. macOS build inputs — owed since 27.0.0 (4), a dated record

Until 2026-11-23 this section listed `MorkeTunnel/MorkeTunnel-macOS.entitlements` and
`macOS/MorkeTunnel-macOS-Info.plist` as *included, not yet owed*: the same sources
also build a macOS **system extension**, and while only the iOS application
shipped that build was not conveyed. They were published anyway, so that the
source would build for a platform it plainly supports.

**The Mac app has been conveyed since 27.0.0 (4), released on 2026-11-17** by direct
download (Developer ID, updated by Sparkle), and its system extension is built
from these sources. So on 2026-11-23 the two files moved to section B, the
extension's executable host `MorkeTunnelMac/main.swift` joined section A (section E
had excluded it as not compiled into the iOS appex), and [BUILD.md](BUILD.md) § 4
gained the `MorkeTunnel (macOS)` target's build settings. The tag `v27.0.0-4`
names that source; it was applied after the fact, on 2026-11-23.

### D. Authored for this repository

`LICENSE` · `COPYING-SCOPE.md` · `README.md` · `BUILD.md` · `MANIFEST.md` ·
`singbox-fork/0001-morke-trim.patch` · `singbox-fork/libbox-digest/` (`.gitignore`, `Cargo.toml`, `Cargo.lock`,
`src/lib.rs`, `src/main.rs`)

These files come from `publish/tunnel-source/` in the Morke tree. `LICENSE` is the
verbatim GNU GPL v3 text and **nothing else** — the scope notice that used to
precede it moved to `COPYING-SCOPE.md` on 2026-09-05, because a preamble in front
of the text defeats automatic licence detection. The file is byte-identical to
the copy the application includes under **Licences**,
as you can check with the digest below.

```sh
shasum -a 256 LICENSE
# 8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903
```

**The engine pin is `v1.14.6-morke.2`.** Apply the one patch below to
sing-box commit `a713aee3058f97f3facc98e85244a3e73c82dca1` (tag `v1.14.6`).
It includes the trim and the changes under `common/tls` dated 2026-12-24.
[BUILD.md](BUILD.md) §§ 1–2 describe the changes and the five Apple slices.

| File | SHA-256 |
|---|---|
| `singbox-fork/0001-morke-trim.patch` | `3d53060e52db424c77d8ec9735c14ea93bac6030fe8c5a87aae5a191973db6d7` |
| `singbox-fork/libbox-digest/.gitignore` | `306fd52e74fca6746e12acc750f232de15e71da917756a1270d74c91f5eb7368` |
| `singbox-fork/libbox-digest/Cargo.lock` | `e0bb5cfe64d43ac0dd3ff39f59a627411b7058aa3a83c3ca2ef9a0172e4c163d` |
| `singbox-fork/libbox-digest/Cargo.toml` | `355fdbc6436d9115ea48ac3b51c60ffa22e8bf858b635434fe172aa5b46b7759` |
| `singbox-fork/libbox-digest/src/lib.rs` | `5de9442970b52ba561d7f33426496994d88e1306abf05635e8368a7b26b4380c` |
| `singbox-fork/libbox-digest/src/main.rs` | `074ee0de407685a2b01723d0b0ed05222a3bb791bc0640e23bd8fc3c5cb78ec9` |

`libbox-digest/` is the checker for [BUILD.md § 2.3](BUILD.md), a Rust crate on the standard library
and `sha2`; it makes no network call and writes nothing. Its build writes `target/` beside it, which
`.gitignore` keeps out of git and the verifying `find` below leaves out. Until 2026-12-15 the checker was
`singbox-fork/libbox-digest.py` (`7b14008f…2167ff`). `singbox-fork/licences.py` (`ca172761…a6101`) left on 2026-12-15: the in-app list is generated in the Morke tree,
and [README.md § Component licences](README.md#component-licences) says how to derive the linked set with the Go
toolchain and system tools. The digests above were checked on 2026-12-31.

### E. Excluded, deliberately

| Not published | Why |
|---|---|
| `Morke.xcodeproj/` | configures targets outside the perimeter; BUILD.md §§ 3–4 give the settings for the three extension targets |
| `Frameworks/Libbox.xcframework` | the build product for `v1.14.6-morke.2`. Build it from the commit and patch in D by BUILD.md § 2 and compare the canonical digests in § 2.3 |
| `MorkeKit/Sources/{MorkeFeatures,MorkeServices,MorkeModels,MorkeDesignSystem,PlatformKit}` | linked by the app, never by the extension |
| `MorkeTunnelTests/`, every other test target | not compiled into the extension |
| `Config/Debug.xcconfig`, `Config/Release.xcconfig` | the app's configuration, and gitignored locally |
| `.DS_Store` | Finder metadata |
| `Docs/`, `store/`, `scripts/` | internal working documents and tooling |

---

## Verifying this repository

Every file in sections A and B, and the `singbox-fork/` files of D, in one command
from the repository root:

```sh
find MorkeTunnel MorkeShared MorkeTunnelMac macOS singbox-fork -type f ! -name '.DS_Store' ! -path '*/target/*' -print0 \
  | LC_ALL=C sort -z | xargs -0 shasum -a 256
```

Compare against the tables above. A digest that does not match means the file
changed after this manifest was written — which is the point of recording them.
They date the snapshot; they are a change detector, not a promise about any
binary. What the digests **cannot** tell you is whether this source built the
`.ipa` or the Mac app you downloaded: see [README.md § Provenance](README.md#provenance-and-what-it-does-not-prove).

## Regenerating this repository from the Morke tree

Run from the root of the Morke source tree, with `$OUT` an empty directory:

```sh
cmp Config/MorkeTunnel-tvOS.entitlements MorkeTunnel/MorkeTunnel.entitlements || exit 1
mkdir -p "$OUT/MorkeTunnel" "$OUT/MorkeShared" "$OUT/MorkeTunnelMac" "$OUT/macOS"

# A + B — everything in MorkeTunnel/ except Finder metadata
find MorkeTunnel -type f ! -name '.DS_Store' -exec cp {} "$OUT/MorkeTunnel/" \;

# A — the shared module, published flat
cp MorkeKit/Sources/MorkeShared/*.swift "$OUT/MorkeShared/"

# A — the macOS system extension's executable host
cp MorkeTunnelMac/*.swift "$OUT/MorkeTunnelMac/"

# B — the Mac system extension's plist
cp Config/MorkeTunnel-macOS-Info.plist "$OUT/macOS/"

# D — the authored files
cp publish/tunnel-source/{LICENSE,COPYING-SCOPE.md,README.md,BUILD.md,MANIFEST.md} "$OUT/"
cp -R publish/tunnel-source/singbox-fork "$OUT/"
```

The `cp -R` takes `singbox-fork/libbox-digest/target/` too if the checker was built in place in the
Morke tree; remove that folder first (the tools build it into `tools/target/` instead).

If `cmp` fails, the tvOS entitlements need their own entry in B and their
own copy in the export. The `find` takes the whole group shared by the iOS
and tvOS targets. Check the Mac target's explicit sources against A and the
link phases of all three targets against [BUILD.md](BUILD.md) §§ 3–4.

**Then, before publishing, re-run the safety sweep.** It is not a formality; it
is what stands between this repository and a leaked credential:

```sh
grep -rniE 'api\.morkenet|morkenet\.com|https?://|apiKey|secret|password|token' "$OUT"
grep -rn 'URLSession' "$OUT"
```

For this export the URLs are Apple plist declarations, licence and
documentation links, and the crates.io index in the checker's lockfile.
The Keychain matches name an item class and query flags. The token in
`AppGroup.swift` is a UUID generated locally to track a pending analytics
erase. The cache's `.used-token` is a retired filename. In the patch,
`ExtendedMasterSecretExtension` is the name of a TLS extension type. The
remaining matches are prose and the sweep itself. Only the documents
mention `URLSession`. The tunnel sources contain no API base URL or live
secret.

The Apple Team ID in `MorkeShared/SharedKeychain.swift`,
`MorkeShared/TunnelControl.swift` and [BUILD.md](BUILD.md) is a public signing
identifier. See [README.md § A note on the Apple Team ID](README.md#a-note-on-the-apple-team-id).
