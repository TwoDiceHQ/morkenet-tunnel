# Building the Morke tunnel extension

This file is part of the Corresponding Source. GPLv3 § 1 defines it as *"all the
source code needed to generate, install, and … run the object code and to modify
the work, **including scripts to control those activities**"* — so the build
recipe belongs here too. This file covers the engine and all three tunnel
targets. On iOS and tvOS the product is `MorkeTunnel.appex`. On macOS it is
`tech.twodice.morke.tunnel.systemextension`. To install one you need a containing
app, your own signing identity and matching entitlements.

Read [README.md](README.md) first for what this repository is and is not.

---

## 1. The pin

**The engine pin is `v1.14.6-morke.2`.** We start with tag `v1.14.6` in
[`SagerNet/sing-box`](https://github.com/SagerNet/sing-box/tree/v1.14.6), commit
`a713aee3058f97f3facc98e85244a3e73c82dca1`, with `singbox-fork/0001-morke-trim.patch`
applied on top.

**We build a modified sing-box, and say so here because GPLv3 § 5(a) requires it.**
The patch is dated `2026-09-23`, `2026-10-04`, `2026-11-14`, `2026-12-01` and `2026-12-24`, every file it touches
carries a modification notice in its own header, and § 2 below is the recipe that turns the upstream
commit and patch into the five slices of `Libbox.xcframework`.

| Artefact | Value |
|---|---|
| Morke pin | `v1.14.6-morke.2` |
| Upstream tag | `v1.14.6` |
| Upstream commit | `a713aee3058f97f3facc98e85244a3e73c82dca1` |
| Patch | `singbox-fork/0001-morke-trim.patch` |
| Patch SHA-256 | `3d53060e52db424c77d8ec9735c14ea93bac6030fe8c5a87aae5a191973db6d7` |
| Version stamped into `constant.Version` | `1.14.6-morke.2` |

Use the commit hash in § 2.1. We have seen a release tag move before, on
`v1.13.13`.

### What the patch changes, and why

The patch has 915 lines. It modifies twelve files and adds two. We trimmed
`v1.14.1` on 2026-09-23 and updated the patch for `v1.14.4` on 2026-11-14
and for `v1.14.6` on 2026-12-01. The change from `1.14.6-morke.1` to
`1.14.6-morke.2` keeps that base and adds the changes to three files under
`common/tls` described first below.

- **`common/tls/utls_chrome.go`** (new), **`common/tls/utls_client.go`** and
  **`common/tls/reality_client.go`** — our own hello for the `chrome` fingerprint (added
  2026-12-24, version `1.14.6-morke.2`). A REALITY connection opens with the first TLS
  message of a browser, so it should be a browser people run now. The `chrome` of the
  pinned uTLS is Chrome 133. Chrome 159 sends more: three ML-DSA signature algorithms,
  one more GREASE value and a `trust_anchors` extension, so the old hello could be told
  from a current Chrome by one look. The new file holds the whole hello of Chrome
  159.0.8154.113, as captured on 2026-12-24, and shuffles its extensions evenly, as that
  Chrome does. `chrome` and its aliases use it; `firefox`, `safari`, `random` and every
  other fingerprint stay upstream's. The REALITY proof itself, the key, its place in the
  session id and the check of the server, is unchanged. When that proof fails and the
  site's own certificate is valid, upstream makes one visit to the site; for `chrome`
  that visit now carries header values modelled on the same Chrome, and its HTTP/2
  window and header-list sizes, where upstream sends the bare word `Chrome` as its
  `User-Agent`. The hello offers ML-DSA because Chrome does, but the engine cannot check
  an ML-DSA certificate: when a site sends one after a failed proof, the client ends the
  connection without that visit.
- **`include/registry.go`** — the protocol registry. The patch keeps the
  `tun` inbound and the `vless`, `direct` and `block` outbounds. The app's
  validator also allows the name `dns`, but this version of sing-box handles
  DNS through a route action. It has no `dns` outbound to register. The
  patch also removes the `api` and `ssm-api` services and the
  `cloudflare-origin-ca` certificate provider.
- **`cmd/internal/build_libbox/main.go`** — the build script. The optional-feature
  tags drop to `with_gvisor,with_utls,badlinkname,tfogo_checklinkname0`
  (+ `grpcnotrace` on Darwin, + `with_low_memory` off macOS), the default Apple bind
  target leaves out the two tvOS slices (built apart, § 2.2), and the version stamp
  comes from `ForkVersion` in place of `git describe`.
- **`experimental/libbox/native_shell_session.go`** and its stub — the build
  constraint selects the stub for the Apple builds, including tvOS. Upstream
  builds the file on Linux, Android, macOS and iOS, which links
  the Tailscale SSH server — and through it the whole Tailscale client and
  `wireguard-go` — into every Apple build, whatever `with_tailscale` says. The two
  functions it defines are called only by a host application that runs a shell
  server. None of the three tunnel targets runs one.
- **`experimental/libbox/bridge_service_darwin.go`** and `bridge_stub.go` — the
  same for `NewBridgeService`, a privileged L3 forwarder that upstream supports on
  iOS only when jailbroken: the file now builds nowhere (`//go:build ignore`), and
  the stub covers every platform but Linux.
- **`daemon/started_service_tailscale_ssh.go`** and a new
  **`daemon/started_service_tailscale_ssh_stub.go`** — the gRPC method that opens
  an SSH session to a Tailscale peer builds only with `with_tailscale`; otherwise
  the stub answers it. This is the pattern upstream already uses for USB/IP. A
  build without Tailscale cannot construct the endpoint the method needs, so it
  could never succeed; ungated, it still linked `golang.org/x/crypto/ssh`.
- **`experimental/libbox/log.go`** — two changes. `CreateZipArchive` no longer
  offers its `encrypt` mode, which seals a report archive to SagerNet's own `age`
  recipient and links `filippo.io/age` and `filippo.io/hpke`. It is called only by
  a host application exporting reports upstream; this one does not. And
  `saveConfigSnapshot` writes nothing (added 2026-10-04, version `1.14.1-morke.2`):
  upstream writes the whole configuration to `<basePath>/configuration.json`, mode
  `0666`, on every start, and nothing ever deletes it. A Morke configuration
  carries the account's live proxy credential. The iOS and tvOS extensions
  read the configuration from the Keychain and the Mac extension reads its
  own cache (§ 4). Nothing reads the file back for behaviour — the engine
  starts from the configuration in memory, and the only reader copies the file
  into a crash, out-of-memory or power report and skips it when it is absent — so
  the reports simply go without it. The function and its call stay, so upstream's
  shape stays recognisable.
- **`experimental/libbox/oom_report.go`** — an out-of-memory report no longer
  contains the engine's log or a `connections.json` listing every open and
  recently closed connection with its source, destination and domain. `v1.14`
  added both; `v1.13.13`'s report had neither. A traffic record on disk is
  something this client does not keep, whatever the reason.
- **`service/powerreport/device_darwin.m`** (added 2026-11-14) — the load-time
  constructor upstream added in `v1.14.4` is removed. On iOS it ran when the library loaded,
  whatever the host asked for, and switched on the device's battery monitoring
  for the life of the process. The battery is read only by the power-report
  recorder, which this client never enables; the reading function stays and,
  unmonitored, reports what it reports on a device without a battery.

### Why we keep these tags

On iOS and macOS the Kill Switch sets `includeAllNetworks`, with which
sing-box's `system` and `mixed` TUN stacks are incompatible. We keep
`with_gvisor` so the tunnel can use `tun.stack = "gvisor"`. REALITY uses
uTLS, so we keep `with_utls`.

We have left out `with_clash_api` since `v1.14.1`. The client accepts only
`cache_file` under `experimental`. It never requests a Clash API server.

---

## 2. Build `Libbox.xcframework` from source

Build the framework from the pinned commit with the patch in § 1.

**Prerequisites**

- Go ≥ 1.26.0. The digests below were measured with **go1.26.11 darwin/arm64**.
  The recipe selects that toolchain with `GOTOOLCHAIN`.
- Xcode with the full command-line tools. Check that `xcode-select -p` points
  into `Xcode.app`. We used **Xcode 27.3 (27C47)**.

> **sing-box uses its own gomobile fork** (`github.com/sagernet/gomobile`),
> installed by `make lib_install` — pinned at `v0.1.13` for this version (as for `v1.14.1` and `v1.14.4`). Upstream
> `golang.org/x/mobile/cmd/gomobile` is **incompatible**. The Makefile target is
> **`lib_apple`** — there is no `lib_ios` target.

### 2.1 The recipe

Start in the root of this repository, with a fresh directory for the build.
Keep the output there for the check in § 2.3.

```sh
SOURCE="$PWD"
WORK=$(mktemp -d)
cd "$WORK"
git init sing-box && cd sing-box
git remote add origin https://github.com/SagerNet/sing-box.git
git fetch --depth 1 origin a713aee3058f97f3facc98e85244a3e73c82dca1
git checkout FETCH_HEAD
export GOTOOLCHAIN=go1.26.11

# 1. Apply the Morke patch
patch -p1 < "$SOURCE/singbox-fork/0001-morke-trim.patch"

# 2. Install SagerNet's gomobile/gobind fork into GOPATH/bin
make lib_install
export PATH="$(go env GOPATH)/bin:$PATH"

# 3. Build the Apple xcframework (iOS device + simulator, macOS)
#    Runs: go run ./cmd/internal/build_libbox -target apple
#    Takes a few minutes; downloads many Go modules on first run.
make lib_apple
mv Libbox.xcframework ../apple

# 3a. Build the two tvOS slices from the same patched tree
go run ./cmd/internal/build_libbox -target apple -platform tvos,tvossimulator
mv Libbox.xcframework ../tvos

# 4. Join the five slices into one xcframework
xcodebuild -create-xcframework \
  -framework ../apple/ios-arm64/Libbox.framework \
  -framework ../apple/ios-arm64_x86_64-simulator/Libbox.framework \
  -framework ../apple/macos-arm64_x86_64/Libbox.framework \
  -framework ../tvos/tvos-arm64/Libbox.framework \
  -framework ../tvos/tvos-arm64_x86_64-simulator/Libbox.framework \
  -output ../Libbox.xcframework

cd "$SOURCE"
```

Step 3a runs `gomobile bind -target tvos,tvossimulator` with the tags of step 3
and `-tvosversion=17.0`. Steps 3 and 3a move their output to `../sing-box-for-apple/`
if that directory exists, which is why the recipe starts with an empty directory.
Step 4 puts the five frameworks together. After checking the result, place
`$WORK/Libbox.xcframework` under `Frameworks/` in your Xcode project. Preserve
its symbolic links.

`gomobile` itself is BSD-3-Clause. Its licence governs the **tool**, not the
sing-box code it wraps; the output is GPL-3.0-or-later like its input.

### 2.2 What it produces

The default Apple build makes the iOS and macOS slices. The comment beside
`bindTarget` in the patch dates from before the Apple TV target existed.
Step 3a builds both tvOS slices from the same patched source. On Apple TV
the app embeds `MorkeTunnel (tvOS)`, and that extension links libbox.
The simulator slices are for local builds. Each extension links only the
slice for its platform and destination.

| Slice | `Libbox` (static library) |
|---|---|
| `ios-arm64` | 47 722 296 bytes |
| `ios-arm64_x86_64-simulator` | 92 985 056 bytes |
| `macos-arm64_x86_64` | 90 404 400 bytes |
| `tvos-arm64` | 47 716 504 bytes |
| `tvos-arm64_x86_64-simulator` | 92 971 952 bytes |

**The product is a static library.**
`Libbox.xcframework/ios-arm64/Libbox.framework/Libbox` is an `ar` archive —
`file(1)` says so. There is no dynamic-linking ambiguity here, which is why
§ 5(c) reaches the whole extension.

### 2.3 Comparing the engine digests

The checker in `singbox-fork/libbox-digest/` blanks the date in every
`ar` member header and zeroes the padding after the last symbol name in the
`__.SYMDEF` index. It does this for each architecture before hashing. The
archives themselves stay untouched. An ordinary SHA-256 includes those
bytes and can differ between builds.

The checker needs Rust 1.88 or later. Its only direct dependency is `sha2`.
Cargo downloads the dependencies pinned in `Cargo.lock` on the first build.
Run these commands from this repository with `WORK` still set as in § 2.1.

```sh
cargo build --release --locked --manifest-path singbox-fork/libbox-digest/Cargo.toml
singbox-fork/libbox-digest/target/release/libbox-digest \
  "$WORK"/Libbox.xcframework/*/Libbox.framework/Versions/A/Libbox
```

Each line gives the canonical digest and the slice path. The checker exits with
status 1 if it encounters a read or parse error.

We measured these canonical digests for `v1.14.6-morke.2`.

| Slice | Canonical SHA-256 |
|---|---|
| `ios-arm64` | `d59ba41a634d9e7582a8bb15f312270c704a7cffa974c7f855dee67532a793b0` |
| `ios-arm64_x86_64-simulator` | `9dd7f23a43086947b91f9ac3eac3d843cfc162797f664ecd6927f280fc087d51` |
| `macos-arm64_x86_64` | `8049e26a825bb27c9c2797f74978fe6ec859c286391119aac87a1f91950b1e74` |
| `tvos-arm64` | `e64991c5f2dc29f778d51873a1db34badc8d5f43aaec0fcffe896bf721e19b09` |
| `tvos-arm64_x86_64-simulator` | `694df77121de4d9704a798a5f8c401399880ef958e5f611c0a61d8645b298f6b` |

Two builds in separate directories with separate Go caches gave these values
on 2026-12-24. This comparison covers only the normalised static libraries.
It says nothing about a bit-for-bit match for an app or extension.

### 2.4 If you build the upstream tag instead

The upstream tag lacks the trim, the version stamp and the changes under
`common/tls`. Check the commit and the patch digest in § 1 before comparing
the libraries.

---

## 3. iOS and Apple TV

`MorkeTunnel` and `MorkeTunnel (tvOS)` are app extension targets
(`com.apple.product-type.app-extension`). Each builds `MorkeTunnel.appex`.
Use the synchronised `MorkeTunnel/` group for both. Compile
`PacketTunnelProvider.swift`, `SingBoxTunnel.swift`, `TunnelAnalytics.swift`,
`ExtensionPlatformInterface.m` and `MorkeTunnelNetHelpers.c` with the four
headers alongside them. Include `PrivacyInfo.xcprivacy` in the bundle. Give
Xcode `Info.plist` through `INFOPLIST_FILE` and leave it out of Copy Bundle
Resources. Embed the extension in the app for the same platform.

The version and build number in §§ 3 and 4 come from the release tag. For
`v27.3.0-18` use `27.3.0` and `18` throughout, including in the containing app.
The iOS target has the same settings in Debug and Release.

```
CLANG_COVERAGE_MAPPING                  = NO
CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER = NO
CODE_SIGN_ENTITLEMENTS                  = MorkeTunnel/MorkeTunnel.entitlements
CODE_SIGN_IDENTITY                      = "Apple Development"
CODE_SIGN_STYLE                         = Automatic
CURRENT_PROJECT_VERSION                 = 18
DEVELOPMENT_TEAM                        = VM3XX8889Q
ENABLE_DEBUG_DYLIB                      = NO
GENERATE_INFOPLIST_FILE                 = NO
INFOPLIST_FILE                          = MorkeTunnel/Info.plist
IPHONEOS_DEPLOYMENT_TARGET              = 17.0
LD_RUNPATH_SEARCH_PATHS                 = ("$(inherited)",
                                           "@executable_path/Frameworks",
                                           "@executable_path/../../Frameworks")
MARKETING_VERSION                       = 27.3.0
PRODUCT_BUNDLE_IDENTIFIER               = tech.twodice.morke.tunnel
PRODUCT_NAME                            = "$(TARGET_NAME)"
PROVISIONING_PROFILE_SPECIFIER          = ""
SKIP_INSTALL                            = YES
SUPPORTED_PLATFORMS                     = "iphoneos iphonesimulator"
SUPPORTS_MACCATALYST                    = NO
SWIFT_APPROACHABLE_CONCURRENCY          = YES
SWIFT_OBJC_BRIDGING_HEADER              = MorkeTunnel/MorkeTunnel-Bridging-Header.h
SWIFT_STRICT_CONCURRENCY                = complete
SWIFT_VERSION                           = 6.0
TARGETED_DEVICE_FAMILY                  = 1
```

### Differences for Apple TV

For `MorkeTunnel (tvOS)`, omit `IPHONEOS_DEPLOYMENT_TARGET` and
`SUPPORTS_MACCATALYST` from the target settings above. Set these values in
both configurations.

```
CODE_SIGN_ENTITLEMENTS                  = "Config/MorkeTunnel-tvOS.entitlements"
PRODUCT_NAME                            = MorkeTunnel
SDKROOT                                 = appletvos
SUPPORTED_PLATFORMS                     = "appletvos appletvsimulator"
TARGETED_DEVICE_FAMILY                  = 3
TVOS_DEPLOYMENT_TARGET                  = 17.0
```

The tvOS entitlements file is identical to `MorkeTunnel/MorkeTunnel.entitlements`.
Use that file for `CODE_SIGN_ENTITLEMENTS` or copy it to the path above.
The project sets `SDKROOT = iphoneos` for iOS and excludes `x86_64` for
`iphonesimulator*` and `appletvsimulator*`. Our simulator builds use `ARCHS=arm64`.

Keep `ENABLE_DEBUG_DYLIB = NO` and use the supplied plist. Leave
`SWIFT_DEFAULT_ACTOR_ISOLATION` unset. The engine can call the platform
interface on an arbitrary thread.

### Bundle configuration

`Info.plist` (checked in, not generated):

```xml
<key>CFBundlePackageType</key>       <string>XPC!</string>
<key>NSExtension</key>
<dict>
  <key>NSExtensionPointIdentifier</key>
  <string>com.apple.networkextension.packet-tunnel</string>
  <key>NSExtensionPrincipalClass</key>
  <string>PacketTunnelProvider</string>
</dict>
```

`PacketTunnelProvider` is pinned with `@objc(PacketTunnelProvider)` so
`NSExtensionPrincipalClass` resolves regardless of the Swift module name.

`MorkeTunnel.entitlements`:

```xml
com.apple.developer.networking.networkextension = [packet-tunnel-provider]
com.apple.security.application-groups          = [group.tech.twodice.morke]
keychain-access-groups                         = [$(AppIdentifierPrefix)tech.morke.shared]
```

Match `AppGroup.appGroupID` and the access-group suffix in `SharedKeychain`
to the entitlements. Match `TunnelExtensionConstants.bundleID` to the
extension's bundle identifier. Use your own registered identifiers and
signing team in both the app and its extension.

### What the app extensions link

The two targets have the same Link Binary With Libraries entries.

| Link | Kind |
|---|---|
| `Libbox.xcframework` | vendored, built in § 2 above (static `ar` archive) |
| `MorkeShared` | the SwiftPM module in this repository |
| `NetworkExtension.framework` | system |
| `UIKit.framework` | system |
| `libresolv.tbd` | system |

`ExtensionPlatformInterface.m` imports Apple's Network framework. On iOS
alone, `PacketTunnelProvider.swift` imports WidgetKit to refresh the widget
and Control Center control when the tunnel starts and stops. Neither import
needs an extra entry in the link phase.

### Building `MorkeShared`

Put `MorkeShared/` under `Sources/` in a Swift package. Here is a standalone
`Package.swift` with the target, product and deployment versions used in the
Morke tree.

```swift
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MorkeShared",
    platforms: [.iOS(.v17), .macOS(.v14), .tvOS(.v17)],
    products: [.library(name: "MorkeShared", targets: ["MorkeShared"])],
    targets: [.target(name: "MorkeShared")]
)
```

All three extensions link this product. The target has no package dependencies.
Its imports include Security, CryptoKit on iOS and tvOS, and CommonCrypto on
macOS.

---

## 4. macOS

The same sources also build `MorkeTunnel (macOS)`, a **system extension**
(`com.apple.product-type.system-extension`) rather than an app extension. The
Morke Mac app embeds it under `Contents/Library/SystemExtensions/`, and it has
been conveyed since 27.0.0 (4), released on 2026-11-17 by direct download
(Developer ID, notarized).

**The host, `MorkeTunnelMac/main.swift`.** A system extension is a standalone
executable rather than a plug-in its host loads, so `main.swift` enters
NetworkExtension's system-extension mode itself (`NEProvider.startSystemExtensionMode()`),
which instantiates `PacketTunnelProvider` from the `NEProviderClasses` map of its
`Info.plist`. Before that it publishes the `NEMachServiceName` as an XPC listener
that accepts only the signed Morke app and carries the tunnel configuration, its
removal and the Kill Switch flag into the extension (`MorkeShared/TunnelControl.swift`,
`MorkeShared/TunnelConfigCache.swift`).

Use the following Release settings for `MorkeTunnel (macOS)`, with the
version and build number from § 3. Substitute your own signing team,
profile and identifiers.

```
CLANG_COVERAGE_MAPPING                  = NO
CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER = NO
CODE_SIGN_ENTITLEMENTS                  = "MorkeTunnel/MorkeTunnel-macOS.entitlements"
"CODE_SIGN_IDENTITY[sdk=macosx*]"       = "Developer ID Application"
CODE_SIGN_STYLE                         = Manual
CURRENT_PROJECT_VERSION                 = 18
DEAD_CODE_STRIPPING                     = YES
DEVELOPMENT_TEAM                        = ""
"DEVELOPMENT_TEAM[sdk=macosx*]"         = VM3XX8889Q
ENABLE_DEBUG_DYLIB                      = NO
ENABLE_HARDENED_RUNTIME                 = YES
GENERATE_INFOPLIST_FILE                 = NO
INFOPLIST_FILE                          = "Config/MorkeTunnel-macOS-Info.plist"
LD_RUNPATH_SEARCH_PATHS                 = ("$(inherited)",
                                           "@executable_path/../Frameworks",
                                           "@loader_path/../Frameworks")
MACOSX_DEPLOYMENT_TARGET                = 14.0
MARKETING_VERSION                       = 27.3.0
MORKE_APP_GROUP                         = group.tech.twodice.morke
MORKE_DISPLAY_NAME                      = Morke
MORKE_KEYCHAIN_GROUP                    = tech.morke.shared
MORKE_NE_PROVIDER                       = "packet-tunnel-provider-systemextension"
PRODUCT_BUNDLE_IDENTIFIER               = tech.twodice.morke.tunnel
PRODUCT_NAME                            = "$(PRODUCT_BUNDLE_IDENTIFIER)"
PROVISIONING_PROFILE_SPECIFIER          = ""
"PROVISIONING_PROFILE_SPECIFIER[sdk=macosx*]" = "MorkeTunnel macOS DevID"
REGISTER_APP_GROUPS                     = YES
SDKROOT                                 = macosx
SKIP_INSTALL                            = YES
SUPPORTED_PLATFORMS                     = macosx
SWIFT_APPROACHABLE_CONCURRENCY          = YES
SWIFT_OBJC_BRIDGING_HEADER              = "MorkeTunnel/MorkeTunnel-Bridging-Header.h"
SWIFT_STRICT_CONCURRENCY                = complete
SWIFT_VERSION                           = 6.0
```

`INFOPLIST_FILE` is the Morke tree's path; the file is published as
`macOS/MorkeTunnel-macOS-Info.plist` ([MANIFEST.md](MANIFEST.md) section B). The
`MORKE_*` settings are expanded into the entitlements and the `Info.plist` below.

**Debug builds a development variant, "Morke Dev".** These target settings
differ from Release.

```
"CODE_SIGN_IDENTITY[sdk=macosx*]"       (not set)
CODE_SIGN_STYLE                         = Automatic
MORKE_APP_GROUP                         = group.tech.twodice.morke.dev
MORKE_DISPLAY_NAME                      = "Morke Dev"
MORKE_KEYCHAIN_GROUP                    = tech.morke.dev.shared
MORKE_NE_PROVIDER                       = packet-tunnel-provider
PRODUCT_BUNDLE_IDENTIFIER               = tech.twodice.morke.dev.tunnel
PRODUCT_NAME                            = tech.twodice.morke.tunnel
PROVISIONING_PROFILE_SPECIFIER          (neither form set)
```

`MorkeShared` selects the matching Debug identifiers with `#if os(macOS) && DEBUG`,
so the settings and the code must move together.

The Release product takes its name from `PRODUCT_BUNDLE_IDENTIFIER`, giving
`tech.twodice.morke.tunnel.systemextension`. Debug keeps that product name
and uses the development bundle identifier shown above.

For Developer ID builds use `packet-tunnel-provider-systemextension` and
the hardened runtime. The development profile uses `packet-tunnel-provider`.
As on iOS and tvOS, leave `SWIFT_DEFAULT_ACTOR_ISOLATION` unset.

### What the macOS target compiles and links

The macOS target lists its sources explicitly in the project; it is not a
synchronized group:

| Compiled | From |
|---|---|
| `PacketTunnelProvider.swift`, `SingBoxTunnel.swift`, `TunnelAnalytics.swift`, `ExtensionPlatformInterface.m`, `MorkeTunnelNetHelpers.c` | `MorkeTunnel/`, with its headers and bridging header |
| `main.swift` | `MorkeTunnelMac/`, the host above |

The Mac target's Copy Bundle Resources phase is empty.

| Link | Kind |
|---|---|
| `Libbox.xcframework` | vendored, built in § 2 above (the `macos-arm64_x86_64` slice, a static `ar` archive) |
| `MorkeShared` | the SwiftPM module in this repository |
| `NetworkExtension.framework`, `SystemConfiguration.framework`, `Cocoa.framework`, `Carbon.framework`, `CoreText.framework`, `UniformTypeIdentifiers.framework` | system |
| `libresolv.tbd`, `libbsm.tbd` | system |

### macOS bundle configuration

`macOS/MorkeTunnel-macOS-Info.plist` (checked in, not generated):

```xml
<key>CFBundlePackageType</key>       <string>SYSX</string>
<key>NetworkExtension</key>
<dict>
  <key>NEMachServiceName</key>       <string>$(MORKE_APP_GROUP).tunnel</string>
  <key>NEProviderClasses</key>
  <dict>
    <key>com.apple.networkextension.packet-tunnel</key>
    <string>PacketTunnelProvider</string>
  </dict>
</dict>
```

`MorkeTunnel-macOS.entitlements`:

```
com.apple.developer.networking.networkextension = [$(MORKE_NE_PROVIDER)]
com.apple.security.app-sandbox                  = true
com.apple.security.application-groups           = [$(MORKE_APP_GROUP)]
com.apple.security.network.client               = true
com.apple.security.network.server               = true
keychain-access-groups                          = [$(AppIdentifierPrefix)$(MORKE_KEYCHAIN_GROUP)]
```

### How the configuration reaches each extension

On the Mac the app puts the configuration over XPC. The system extension
keeps it in a `0600` cache in its own container. The app writes an empty
`providerConfiguration` dictionary. See `MorkeTunnelMac/main.swift`,
`MorkeShared/TunnelControl.swift` and `MorkeShared/TunnelConfigCache.swift`.

On iOS and tvOS the app puts `configInKeychain = true` in
`providerConfiguration`. The extension reads the configuration from the
shared Keychain. On Apple TV a paired device credential can admit a start
when there is no activation key. The checks are in `PacketTunnelProvider.swift`
and `MorkeShared/AppGroup.swift`.

---

## 5. What is deliberately absent

The extension has no client for the Morke API. The sources in `MorkeTunnel/`,
`MorkeTunnelMac/` and `MorkeShared/` contain no `URLSession` or API base URL.
Each extension reads the configuration the app left for it and passes it
to libbox.

The engine has its own HTTP client for remote rule-sets. Its Apple
implementation uses `NSURLSession`, so that name can appear in the linked
binary. See [README.md § Provenance](README.md#provenance-and-what-it-does-not-prove).
