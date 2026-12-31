# Morke tunnel — Corresponding Source

This repository is the **Corresponding Source** (GNU GPL v3 § 1) for the Morke
tunnel. The iOS and Apple TV targets each build `MorkeTunnel.appex`, a Network
Extension inside the app. The Mac app embeds the system extension
`tech.twodice.morke.tunnel.systemextension`. The two app extensions share the
same sources with the Mac system extension, which also has an executable host.

It exists because the extension statically links
[sing-box](https://github.com/SagerNet/sing-box), which is licensed
GPL-3.0-or-later. Distributing an app with the extension is **conveying**, and GPLv3
§ 5(c) requires the entire extension, as a whole, to be licensed under the same
terms to anyone who comes into possession of a copy. § 6 then requires us to
offer the source. This is that offer, discharged by publication.

**The engine is pinned to `v1.14.6-morke.2`.** We build it from sing-box `v1.14.6`.
The engine is trimmed to the protocols this client can actually reach, and since
2026-12-24 it also opens its `chrome` connections with a TLS hello of our own, the
one Chrome 159 sends, because the one in upstream's pinned uTLS library is Chrome
133's. The single 915-line patch changes twelve files and adds two to
upstream commit `a713aee3058f97f3facc98e85244a3e73c82dca1` — see
[`singbox-fork/`](singbox-fork/) and [BUILD.md § 1](BUILD.md). GPLv3 § 5(a)
requires us to say that the work is modified and to date it; those dates are
**2026-09-23**, **2026-10-04**, **2026-11-14**, **2026-12-01** and **2026-12-24**, and every file the patch
touches carries the notice in its own header. (The engine was first modified on 2026-09-04, on top of `v1.13.13`; this
patch replaces that one.)

**Licence: GNU GPL v3 or later.** The text is [`LICENSE`](LICENSE), verbatim and
unmodified. What it covers, what it deliberately does *not* reach, the one module
that is dual-licensed, and why an automatic detector may label this repository
`GPL-3.0-only` when our position is `-or-later` — all of that is in
[**`COPYING-SCOPE.md`**](COPYING-SCOPE.md). **Read it before the licence itself.**

---

## What is here

| Path | What it is |
|---|---|
| `MorkeTunnel/PacketTunnelProvider.swift` | the `NEPacketTunnelProvider` subclass that reads the configuration and handles start, stop, sleep and wake |
| `MorkeTunnel/TunnelAnalytics.swift` | records tunnel statistics on all three platforms |
| `MorkeTunnel/SingBoxTunnel.swift` | the libbox engine wrapper: `LibboxCommandServer` setup → start → stop |
| `MorkeTunnel/ExtensionPlatformInterface.m/.h` | the Objective-C bridge implementing `LibboxPlatformInterface` and `LibboxCommandServerHandler` — TUN file-descriptor handover, interface enumeration, default-route monitoring, socket binding |
| `MorkeTunnel/MorkeDefaultInterface.h` | the choice of the network interface the engine is told about, unit-tested off-device |
| `MorkeTunnel/MorkeTunnelNetHelpers.c/.h` | pure-C address and interface-classification helpers, split out so they can be unit-tested off-device |
| `MorkeTunnel/MorkeTunnel-Bridging-Header.h` | Swift ↔ Objective-C bridging header |
| `MorkeTunnel/Info.plist`, `*.entitlements`, `PrivacyInfo.xcprivacy` | the app extensions' plist, entitlements and privacy manifest, and the Mac system extension's entitlements |
| `MorkeTunnelMac/main.swift` | the macOS system extension's executable host: it starts NetworkExtension's system-extension mode and the XPC service the Mac app reaches the extension through |
| `macOS/MorkeTunnel-macOS-Info.plist` | the macOS system extension's bundle configuration |
| `MorkeShared/` | the module shared by each app and its extension, including the App Group, Keychain access, the Mac configuration cache and XPC interface, and diagnostics |
| `LICENSE` | the GNU GPL v3 text, verbatim and alone — nothing added before or after it |
| `COPYING-SCOPE.md` | what that licence covers and what it does not: the perimeter, the dual-licensed module, the sing-box naming term, and the `-only` / `-or-later` label question |
| `BUILD.md` | how to build libbox from the pinned commit and patch, compare the engine digests and configure the three extension targets |
| `MANIFEST.md` | the rule that decides what belongs in this repository, and the resolved file list with digests |
| `singbox-fork/` | our modification to sing-box, as a patch against the upstream tag, plus the digest checker BUILD.md § 2.3 builds and runs (`libbox-digest/`, a Rust crate) |

## What is *not* here, and why

This is the tunnel extension, not the product. Deliberately absent, because none
of it is compiled into the extension and none of it is therefore covered by
§ 5(c):

- the iOS, tvOS and macOS client applications, their UI and their state management;
- authentication, the paywall and StoreKit purchase handling, App Attest,
  TLS public-key pinning, device-session management, the entitlement gate;
- the server node list and the app's code for fetching the configuration;
- the Morke backend service itself;
- the Morke name, logo, icons and artwork, which are trademarks and are not
  licensed by `LICENSE` or by [`COPYING-SCOPE.md`](COPYING-SCOPE.md) at all.

**The copyleft boundary is set by linking, not by repository layout.** This
repository exists to make § 6 satisfiable and § 5(c) legible. Splitting the
source did not create the boundary and does not move it.

### One module is dual-licensed

On each platform the GPL extension and the closed-source client both link
`MorkeShared/`, our own code. As the copyright holder we license it
twice: to you under the GPL, unconditionally, and to ourselves under our own
terms for the closed half. The first grant is not narrowed by the second. Every
file in `MorkeShared/` says so in its own header, and
[`COPYING-SCOPE.md`](COPYING-SCOPE.md) says so again.

## Reading the sources

Some log messages carry task numbers from the Morke tree. The tasks themselves
are outside this repository. For the differences between platforms, start with
`PacketTunnelProvider.startTunnel` and [BUILD.md](BUILD.md) §§ 3–4. The iOS and
tvOS extensions read their configuration from the shared Keychain. On the Mac
the app sends it over XPC and the system extension keeps its own cache.

## Component licences

The app lists the linked components under **Licences**. These are some of
the notices there for the trimmed engine.

| Component | Licence |
|---|---|
| `sagernet/sing-box` | GPL-3.0-or-later, plus the naming clause below |
| `sagernet/sing`, `sing-tun`, `sing-vmess`, `sing-mux`, `sing-snell` | GPL-3.0-or-later |
| `sagernet/gvisor` | Apache-2.0, MIT and BSD-3-Clause |
| `sagernet/smux` | MIT |
| `metacubex/utls`, `sagernet/gomobile` | BSD-3-Clause |

The trim leaves out, among others, `sing-quic`, `sing-shadowsocks`,
`sing-shadowsocks2`, `sing-shadowtls`, `cronet-go`, `sing-anytls`, `quic-go`,
`wireguard-go` and `tailscale`. A module can still be
linked after its protocol has been removed from the registry. For example,
`sing-snell` is used elsewhere in sing-box. To see the Go dependencies for
the iOS device slice, run this in the patched tree from [BUILD.md](BUILD.md)
§ 2 with the tags from `cmd/internal/build_libbox/main.go`.

```sh
GOOS=ios GOARCH=arm64 CGO_ENABLED=1 GOFLAGS=-mod=readonly GOWORK=off \
  go list -deps -tags "with_gvisor,with_utls,badlinkname,tfogo_checklinkname0,grpcnotrace,with_low_memory" \
  -f '{{with .Module}}{{with .Replace}}{{.Path}} {{.Dir}}{{else}}{{.Path}} {{.Dir}}{{end}}{{end}}' \
  ./experimental/libbox | sort -u
```

Each line is a module and its directory; its notices are the top-level files
there named `LICENSE`, `LICENCE`, `COPYING` or `NOTICE`, in any case, alone or
followed by `.`, `_` or `-` and a suffix. Two more are
linked: the gobind glue (`go list -m -f '{{.Dir}}' github.com/sagernet/gomobile`)
and the Go standard library (`$(go env GOROOT)/LICENSE`, or the folder above it in a
Homebrew Go).

You can also look for a module path in a library. For example, with `WORK`
from [BUILD.md](BUILD.md) § 2.1, the following counts lines that mention
`sing` without also counting `sing-box`.

```sh
strings -a "$WORK/Libbox.xcframework/ios-arm64/Libbox.framework/Libbox" \
  | grep -cE 'github\.com/sagernet/sing([^A-Za-z0-9_-]|$)'
```

The sing-box licence appends a term we reproduce because § 4 requires notices to
be kept intact: *"no derivative work may use the name or imply association with
this application without prior consent."* It is a § 7(e)-style declining of
trademark rights and it restricts none of the freedoms the GPL grants.

## Provenance, and what it does not prove

Each App Store submission and each Mac release tags this repository with the
exact `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` of the build, as
`v<MARKETING_VERSION>-<CURRENT_PROJECT_VERSION>`, so the § 6(d) directions next to
the object code resolve to the source that produced it. The three extension
targets share the app's version and build number. [BUILD.md](BUILD.md) records the engine pin and the
settings for each target.

The tag identifies the source we used. It cannot prove which binary you
downloaded. We make no claim of a bit-for-bit match. Two checks you can make
independently are worth spelling out.

1. **Compare the engine digests.** Start with sing-box commit
   `a713aee3058f97f3facc98e85244a3e73c82dca1` (tag `v1.14.6`), apply
   `singbox-fork/0001-morke-trim.patch` and follow [BUILD.md](BUILD.md) § 2.
   The checker in `singbox-fork/libbox-digest/` blanks archive member dates and
   zeroes padding in the symbol index before hashing. The values in § 2.3
   describe the five static libraries after that step.
2. **Look for a control-plane client.** The tunnel and shared sources contain
   no `URLSession` or API base URL. The engine includes an HTTP client for remote
   rule-sets, with an Apple implementation that uses `NSURLSession`. That
   explains why the name can occur in a binary. See [BUILD.md](BUILD.md) § 5.

## A note on the Apple Team ID

The literal Team ID `VM3XX8889Q` appears in two source files.
`MorkeShared/SharedKeychain.swift` holds it as a documented fallback Keychain
access-group prefix, used only when the runtime value cannot be resolved, and
`MorkeShared/TunnelControl.swift` holds it as `teamIdentifier`, the team the macOS
system extension's code-signing requirement names when it accepts a connection
from the app. It is published knowingly. It is not a secret: it is recoverable
from any signed Apple binary and from the provisioning profile, and it authorises
nothing on its own. If you rebuild this extension under your own signing
identity, change those constants, the identifiers, the signing settings and
entitlements together. See [BUILD.md](BUILD.md) §§ 3–4.

## Contributing — pull requests are not the route here

**This repository is a publication target, not a development repository.** It is
regenerated by export from the closed Morke tree at every release, so anything
merged here would be silently overwritten by the next export. That is why pull
requests are closed: not to keep you out, but because merging one would quietly
lose your work.

**Open an issue instead.** A patch, a diff or a plain description in an issue is
welcome and is the form we can actually act on — we apply it upstream, and it
reaches you in the next release's export with your authorship recorded there.

One thing to know before you write a patch, because it cannot be repaired
afterwards:

- **`MorkeTunnel/` and `MorkeTunnelMac/` — ordinary GPL.** These files belong
  to the extensions. A change here is simply GPL code in a GPL work.
- **`MorkeShared/` — needs a copyright assignment or an explicit dual-licence
  grant.** This module is dual-licensed *only because a single party holds all of
  its copyright*. Someone else's GPL-licensed code landing in it could no longer
  ship inside the closed client, and the dual position `COPYING-SCOPE.md` describes would
  quietly become false. Better said before you write it than after.

Your GPL rights do not depend on any of this. § 6 gives you the source and § 2
lets you fork and modify it however you like; the paragraphs above are about what
we can take *back* upstream, not about what you may do.

Support questions about the Morke application belong with the application, not
with this repository.
