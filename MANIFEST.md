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
> iOS or the system extension `tech.twodice.morke.tunnel.systemextension` on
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

- A new file in `MorkeTunnel/` → in, automatically. That directory is a
  file-system-synchronized Xcode group: every file added to it joins the iOS
  extension target without anyone editing the project. ⚠️ The macOS system-extension
  target (`MorkeTunnel (macOS)`) lists its sources explicitly in the project file —
  a new file joins it only when added there (found by P9g, 2026-10-06). Either way
  the file is in: it is compiled into the iOS extension.
- A file the macOS system extension alone compiles → in. Today that is one file,
  `MorkeTunnelMac/main.swift`, the extension's executable host; it lives outside
  `MorkeTunnel/` so that the iOS appex never gets an entry point, and it is
  exported with its own copy (since 2026-11-23, block C).
- A new file in `MorkeShared/` → in. The whole module is linked.
- A new module linked by the extension → the whole module joins the perimeter,
  and its own licence position has to be settled before it does. Adding one is
  also constrained independently: the extension's link set is a Packet-Tunnel
  memory budget, not a module boundary.
- A file that the app links but the extension does not → **out**. That is the
  entire closed half of the tree and it stays closed.
- Renaming or moving a file inside the perimeter → still in; update the list.

---

## Resolved list — 2026-12-16

Left column is the path **in this repository**. `MorkeShared/` is published flat;
in the Morke tree it lives at `MorkeKit/Sources/MorkeShared/`. The macOS
`Info.plist` is published as `macOS/MorkeTunnel-macOS-Info.plist`; in the Morke
tree it lives at `Config/MorkeTunnel-macOS-Info.plist` (block B). Nothing else is
remapped.

**37 files in all:** 21 in block A, 5 in B and 11 in D; block C is a dated record and lists none
(`MorkeTunnelMac/main.swift` joined A and C's two files moved to B on 2026-11-23; `singbox-fork/licences.py`
joined D on 2026-09-23, P3, and left it on 2026-12-15, P323; the five files of `singbox-fork/libbox-digest/` replaced `singbox-fork/libbox-digest.py` in D
on 2026-12-15; `MorkeTunnel/TunnelAnalytics.swift` and five `MorkeShared/` files joined A between
2026-10-06 and 2026-11-17).

### A. Compiled into the extension — GPLv3 § 5(c)

| Published path | SHA-256 | Lines |
|---|---|---|
| `MorkeTunnel/PacketTunnelProvider.swift` | `2252dc69…c5ce34` | 405 |
| `MorkeTunnel/SingBoxTunnel.swift` | `120de158…5be4ec` | 216 |
| `MorkeTunnel/TunnelAnalytics.swift` | `205ce77f…871b26` | 310 |
| `MorkeTunnel/ExtensionPlatformInterface.m` | `e41f986f…a2c417` | 631 |
| `MorkeTunnel/ExtensionPlatformInterface.h` | `c25aa6b5…c24460` | 47 |
| `MorkeTunnel/MorkeTunnelNetHelpers.c` | `64a579c9…f3b674` | 105 |
| `MorkeTunnel/MorkeTunnelNetHelpers.h` | `c26def06…20ee1d` | 62 |
| `MorkeTunnel/MorkeTunnel-Bridging-Header.h` | `26500584…a6960a` | 26 |
| `MorkeTunnelMac/main.swift` | `8281af5d…49d6eb` | 71 |
| `MorkeShared/AnalyticsLedger.swift` | `4591918c…8f0213` | 699 |
| `MorkeShared/AppGroup.swift` | `ef833a3f…41053f` | 601 |
| `MorkeShared/MorkeLog.swift` | `bf367528…a7770c` | 45 |
| `MorkeShared/SharedKeychain.swift` | `5af9c25a…f9512d` | 222 |
| `MorkeShared/SingBoxConfig.swift` | `da56c239…210b97` | 49 |
| `MorkeShared/SingBoxConfigStrip.swift` | `19f6c8d5…7be500` | 119 |
| `MorkeShared/SingBoxGVisorStack.swift` | `82ac8e43…884d30` | 78 |
| `MorkeShared/TunnelConfigCache.swift` | `1ad2937d…a423f8` | 372 |
| `MorkeShared/TunnelControl.swift` | `d561ad34…88e0e2` | 500 |
| `MorkeShared/TunnelDiagnostics.swift` | `36a11131…79b779` | 207 |
| `MorkeShared/TunnelExtensionConstants.swift` | `5f59f0dc…4e23f6` | 51 |
| `MorkeShared/VPNSurfaceState.swift` | `8cf69ac3…33ef18` | 125 |

**21 files, 4 941 lines.**

**Which extension compiles what.** The iOS extension compiles every source file in
`MorkeTunnel/`. The macOS system extension compiles `PacketTunnelProvider.swift`,
`SingBoxTunnel.swift`, `ExtensionPlatformInterface.m`, `MorkeTunnelNetHelpers.c` and
`MorkeTunnelMac/main.swift`, with the same three headers (the bridging header among them);
`TunnelAnalytics.swift` is the iOS extension's alone. Both link all of `MorkeShared/`.
[BUILD.md](BUILD.md) § 3 and § 4 give each target's settings.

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
> conveyed since 27.0.0 (4) (block C). The twenty files above are unchanged, digest for digest. `main.swift`
> carries no licence notice of its own: it is published exactly as it shipped, and
> [COPYING-SCOPE.md](COPYING-SCOPE.md) places every file in this repository under GPL-3.0-or-later. So
> the notices are still 680 lines and the code without them is 6 288 − 680 = **5 608** lines.
>
> **Re-measured 2026-12-01 (27.1.0 (6), sing-box `v1.14.6`): 21 files, 6 290 lines.** That is 6 288 plus 2:
> `PacketTunnelProvider.swift` and `SingBoxTunnel.swift` grew by one line each, comments naming the
> `v1.14.6` engine (P107b). No notice changed, so the code without them is 6 290 − 680 = **5 610** lines.
> In block B, `PrivacyInfo.xcprivacy` grew from 95 to 101 lines, its comments re-measured for the same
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
> **4 004** lines. In block B, `PrivacyInfo.xcprivacy` (101 → 34), `MorkeTunnel-macOS.entitlements` (31 → 24) and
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
> notices are still 680 lines and the code without them is 4 806 − 680 = **4 126** lines. Block B and the
> `singbox-fork/` digests of D match. The export set is exactly the 26 rows of A and B (P353).

**One system framework joined the extension's links, and the rule adds no file
for it.** `PacketTunnelProvider.swift` now imports Apple's `WidgetKit`, so that a
stopped tunnel refreshes the Morke app's Home Screen widget and Control Center
control. `WidgetKit.framework` ships with iOS: it is not source in this
repository and not code we convey, and GPLv3 § 1 says Corresponding Source "does
not include the work's System Libraries" — the footing `NetworkExtension`,
`UIKit` and `Foundation` were already on. The rule's *new module* clause is about
code compiled into the extension from source, and none was added: the extension
still links `MorkeShared` and `Libbox.xcframework` and nothing else of ours.
[BUILD.md](BUILD.md) § 3 lists `WidgetKit` with the other system links.

### B. Build inputs — GPLv3 § 1, required for the shipped iOS extension and macOS system extension

| Published path | SHA-256 | Lines |
|---|---|---|
| `MorkeTunnel/Info.plist` | `c663970e…c74c89` | 35 |
| `MorkeTunnel/MorkeTunnel.entitlements` | `9f4f660b…28e1ec` | 18 |
| `MorkeTunnel/PrivacyInfo.xcprivacy` | `1c7065bb…493d30` | 34 |
| `MorkeTunnel/MorkeTunnel-macOS.entitlements` | `dcd15a4e…4fb438` | 24 |
| `macOS/MorkeTunnel-macOS-Info.plist` | `122f6bfc…177ef4` | 37 |

These five are in the perimeter under limb (2) of the rule, and this is a
reading, not a copy of somebody's list: without the `Info.plist` there is no
`CFBundlePackageType = XPC!` and the extension will not launch; without the
entitlements it cannot claim the packet-tunnel provider point or reach its App
Group. The last two do the same for the macOS system extension: its `Info.plist`
sets `CFBundlePackageType = SYSX` and the `NEProviderClasses` and
`NEMachServiceName` keys, and its entitlements claim the system-extension
packet-tunnel provider, the sandbox, the App Group and the keychain group.
`PrivacyInfo.xcprivacy` is the iOS extension's; the macOS target bundles no
resources. All five are required to generate and install the object code, so § 1
reaches them. They contain no secret.

In the Morke tree the macOS `Info.plist` lives at `Config/MorkeTunnel-macOS-Info.plist`;
`Config/` also holds the closed app's own build configuration, so only that one
file is exported and it is remapped to `macOS/`.

The complete build-settings tables are in [BUILD.md](BUILD.md) § 3 (iOS) and § 4
(macOS) rather than in a project file, because the Xcode project also configures
targets this licence does not cover. That is the one place where a strict reader could ask for more; the
settings themselves are reproduced verbatim, which is the substance of what § 1
asks for.

### C. macOS build inputs — owed since 27.0.0 (4), a dated record

Until 2026-11-23 this block listed `MorkeTunnel/MorkeTunnel-macOS.entitlements` and
`macOS/MorkeTunnel-macOS-Info.plist` as *included, not yet owed*: the same sources
also build a macOS **system extension**, and while only the iOS application
shipped that build was not conveyed. They were published anyway, so that the
source would build for a platform it plainly supports.

**The Mac app has been conveyed since 27.0.0 (4), released on 2026-11-17** by direct
download (Developer ID, updated by Sparkle), and its system extension is built
from these sources. So on 2026-11-23 the two files moved to block B, the
extension's executable host `MorkeTunnelMac/main.swift` joined block A (block E
had excluded it as not compiled into the iOS appex), and [BUILD.md](BUILD.md) § 4
gained the `MorkeTunnel (macOS)` target's build settings. The tag `v27.0.0-4`
names that source; it was applied after the fact, on 2026-11-23.

### D. Authored for this repository

`LICENSE` · `COPYING-SCOPE.md` · `README.md` · `BUILD.md` · `MANIFEST.md` ·
`singbox-fork/0001-morke-trim.patch` · `singbox-fork/libbox-digest/` (`.gitignore`, `Cargo.toml`, `Cargo.lock`,
`src/lib.rs`, `src/main.rs`)

Not exported from the Morke tree; written for publication. `LICENSE` is the
verbatim GNU GPL v3 text and **nothing else** — the scope notice that used to
precede it moved to `COPYING-SCOPE.md` on 2026-09-05, because a preamble in front
of the text defeats automatic licence detection. The file is byte-identical to
the copy the application ships in **Settings → About → Legal → Licences**,
which is checkable, and the digest is unchanged by the move because only the
preamble was removed:

```sh
shasum -a 256 LICENSE
# 8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903
```

**`singbox-fork/` is a GPLv3 § 1 obligation, not a convenience.** From
2026-09-04 the extension links a **modified** sing-box, so the Corresponding
Source is our modified tree — not upstream's tag. The patch is that
modification, expressed against the upstream commit so it can be reviewed in one
sitting rather than as a re-published 8 MB tree, and applying it to
`a713aee3058f97f3facc98e85244a3e73c82dca1` (tag `v1.14.6`) reproduces our engine
source exactly (re-derived 2026-12-01; the bases it replaces were `v1.14.4`,
`c005f35300ce76427dc285481ec5695f5b179cd2`, and `v1.14.1`,
`1ac1a339cb1223e9c70eae14c44411c75033c02d`).

| File | SHA-256 |
|---|---|
| `singbox-fork/0001-morke-trim.patch` | `e94e8ba87f3cee849f011ff19c22c72d2ba7f07eeedfe15749f33be5f70fbc4b` |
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
toolchain and system tools. This table was read again on 2026-12-15.

### E. Excluded, deliberately

| Not published | Why |
|---|---|
| `Morke.xcodeproj/` | configures targets outside the perimeter; the two covered targets' settings are reproduced verbatim in BUILD.md § 3 and § 4 instead |
| `Frameworks/Libbox.xcframework` | a build product, not source. Rebuild it from commit `a713aee3…` (tag `v1.14.6`) **plus `singbox-fork/0001-morke-trim.patch`** by BUILD.md § 2, and check it against the digests in § 2.3 |
| `MorkeKit/Sources/{MorkeFeatures,MorkeServices,MorkeModels,MorkeDesignSystem,PlatformKit}` | linked by the app, never by the extension |
| `MorkeTunnelTests/`, every other test target | not compiled into the extension |
| `Config/Debug.xcconfig`, `Config/Release.xcconfig` | the app's configuration, and gitignored locally |
| `.DS_Store` | Finder metadata. Present in `MorkeTunnel/` on macOS; it is not source and must not be exported |
| `Docs/`, `store/`, `scripts/` | internal working documents and tooling |

---

## Verifying this repository

Every file in blocks A and B, and the `singbox-fork/` files of D, in one command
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
mkdir -p "$OUT/MorkeTunnel" "$OUT/MorkeShared" "$OUT/MorkeTunnelMac" "$OUT/macOS"

# A + B — everything in MorkeTunnel/ except Finder metadata
find MorkeTunnel -type f ! -name '.DS_Store' -exec cp {} "$OUT/MorkeTunnel/" \;

# A — the shared module, published flat
cp MorkeKit/Sources/MorkeShared/*.swift "$OUT/MorkeShared/"

# A — the macOS system extension's executable host
cp MorkeTunnelMac/*.swift "$OUT/MorkeTunnelMac/"

# B — the one macOS build input that lives outside MorkeTunnel/
cp Config/MorkeTunnel-macOS-Info.plist "$OUT/macOS/"

# D — the authored files
cp publish/tunnel-source/{LICENSE,COPYING-SCOPE.md,README.md,BUILD.md,MANIFEST.md} "$OUT/"
cp -R publish/tunnel-source/singbox-fork "$OUT/"
```

The `cp -R` takes `singbox-fork/libbox-digest/target/` too if the checker was built in place in the
Morke tree; remove that folder first (the tools build it into `tools/target/` instead).

The first `find` is the rule expressed as a command: `MorkeTunnel/` is a
file-system-synchronized Xcode group, so its contents and the iOS target's contents
are the same set by construction (the macOS target compiles a subset of it, plus
its host in `MorkeTunnelMac/`, which the third copy takes). That is why the export is a directory copy and
not a hand-kept file list — a hand-kept list is what goes stale.

**Then, before publishing, re-run the safety sweep.** It is not a formality; it
is what stands between this repository and a leaked credential:

```sh
grep -rniE 'api\.morkenet|morkenet\.com|https?://|apiKey|secret|password|token' "$OUT"
grep -rn 'URLSession' "$OUT"
```

Expected on 2026-09-23, and read again on 2026-11-19 and on 2026-11-23 (with `MorkeTunnelMac/main.swift`, which
matches neither grep) with the same result: no live secret, no API base URL, and no `URLSession` in
any source file — the extension makes no control-plane call at all; the only
`URLSession` matches are sentences in this repository's documents and in
`PrivacyInfo.xcprivacy` saying so. The `https://`
matches are Apple's plist DTD declarations, links in comments, and the GPL's own
`gnu.org` URL. One real identifier is present and is published knowingly: the
Apple Team ID `VM3XX8889Q`, in `MorkeShared/SharedKeychain.swift`, as a
documented fallback Keychain access-group prefix, and since 2026-11-17 in
`MorkeShared/TunnelControl.swift` as `teamIdentifier`, the team the Mac extension's
code-signing requirement names (and in `BUILD.md` as `DEVELOPMENT_TEAM`). See
[README.md § A note on the Apple Team ID](README.md#a-note-on-the-apple-team-id).
