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

#import "ExtensionPlatformInterface.h"
#import <os/log.h>
@import Network;

#include <stdatomic.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <sys/ioctl.h>
#include <sys/sockio.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <string.h>
#include <errno.h>

#include "MorkeDefaultInterface.h"
#include "MorkeTunnelNetHelpers.h"

#ifndef IPV6_BOUND_IF
#define IPV6_BOUND_IF 125
#endif

#if TARGET_OS_OSX
static const bool kMorkeBridgeCanLead = true;
#else
static const bool kMorkeBridgeCanLead = false;
#endif

static os_log_t MorkeTunnelLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        log = os_log_create("tech.twodice.morke", "tunnel");
    });
    return log;
}

#if TARGET_OS_OSX
static BOOL MorkeIsTailscaleRange(LibboxRoutePrefix *rp, int family) {
    if (family == AF_INET) {
        struct in_addr got;
        struct in_addr want;
        if ([rp prefix] != 10) return NO;
        if (inet_pton(AF_INET, [[rp address] UTF8String], &got) != 1) return NO;
        if (inet_pton(AF_INET, "100.64.0.0", &want) != 1) return NO;
        return got.s_addr == want.s_addr;
    }
    struct in6_addr got6;
    struct in6_addr want6;
    if ([rp prefix] != 48) return NO;
    if (inet_pton(AF_INET6, [[rp address] UTF8String], &got6) != 1) return NO;
    if (inet_pton(AF_INET6, "fd7a:115c:a1e0::", &want6) != 1) return NO;
    return memcmp(&got6, &want6, sizeof(got6)) == 0;
}

#endif

static NSArray<NEIPv4Route *> *MorkeIncludedIPv4Routes(bool claimsHalves) {
    MorkeIncludedRoute claimed[MORKE_MAX_INCLUDED_ROUTES];
    size_t count = morke_included_routes(AF_INET, claimsHalves, claimed);
    NSMutableArray<NEIPv4Route *> *routes = [NSMutableArray arrayWithCapacity:count];
    for (size_t i = 0; i < count; i++) {
        [routes addObject:claimed[i].prefix == 0
            ? [NEIPv4Route defaultRoute]
            : [[NEIPv4Route alloc] initWithDestinationAddress:@(claimed[i].address)
                                                   subnetMask:@(claimed[i].ipv4_mask)]];
    }
    return routes;
}

static NSArray<NEIPv6Route *> *MorkeIncludedIPv6Routes(bool claimsHalves) {
    MorkeIncludedRoute claimed[MORKE_MAX_INCLUDED_ROUTES];
    size_t count = morke_included_routes(AF_INET6, claimsHalves, claimed);
    NSMutableArray<NEIPv6Route *> *routes = [NSMutableArray arrayWithCapacity:count];
    for (size_t i = 0; i < count; i++) {
        [routes addObject:claimed[i].prefix == 0
            ? [NEIPv6Route defaultRoute]
            : [[NEIPv6Route alloc] initWithDestinationAddress:@(claimed[i].address)
                                          networkPrefixLength:@(claimed[i].prefix)]];
    }
    return routes;
}

#define kMorkeTunnelErrorDomain @"SingBoxTunnel"

@interface EXTStringIterator : NSObject <LibboxStringIterator>
@property (nonatomic, strong) NSArray<NSString *> *items;
@property (nonatomic)         NSInteger            cursor;
- (instancetype)initWithStrings:(NSArray<NSString *> *)strings;
@end

@implementation EXTStringIterator
- (instancetype)initWithStrings:(NSArray<NSString *> *)strings {
    self = [super init];
    if (self) { _items = strings ?: @[]; _cursor = 0; }
    return self;
}
- (BOOL)hasNext { return _cursor < (NSInteger)_items.count; }
- (int32_t)len  { return (int32_t)_items.count; }
- (NSString *)next {
    if (_cursor >= (NSInteger)_items.count) { return @""; }
    return _items[_cursor++];
}
@end

@interface EXTNetworkInterfaceIterator : NSObject <LibboxNetworkInterfaceIterator>
@property (nonatomic, strong) NSArray<LibboxNetworkInterface *> *interfaces;
@property (nonatomic)         NSInteger                          cursor;
- (instancetype)initWithInterfaces:(NSArray<LibboxNetworkInterface *> *)interfaces;
@end

@implementation EXTNetworkInterfaceIterator
- (instancetype)initWithInterfaces:(NSArray<LibboxNetworkInterface *> *)interfaces {
    self = [super init];
    if (self) { _interfaces = interfaces ?: @[]; _cursor = 0; }
    return self;
}
- (BOOL)hasNext { return _cursor < (NSInteger)_interfaces.count; }
- (LibboxNetworkInterface *)next {
    if (_cursor >= (NSInteger)_interfaces.count) {
        LibboxNetworkInterface *empty = [[LibboxNetworkInterface alloc] init];
        empty.name      = @"";
        empty.addresses = [[EXTStringIterator alloc] initWithStrings:@[]];
        return empty;
    }
    return _interfaces[_cursor++];
}
@end

@interface ExtensionPlatformInterface () {
    _Atomic int32_t _currentIfaceIndex;

    nw_path_monitor_t _pathMonitor;
    BOOL              _pathMonitorTornDown;
}
@property (nonatomic, weak)   NEPacketTunnelProvider               *provider;
@property (atomic, strong)    id<LibboxInterfaceUpdateListener>     interfaceListener;
@property (nonatomic, strong) dispatch_queue_t                      monitorQueue;
@property (atomic, copy)      NSString                             *myInterfaceName;
@property (nonatomic, copy)   BOOL                                (^admitsSettings)(void);
@end

@implementation ExtensionPlatformInterface

+ (void)load {
    os_log(MorkeTunnelLog(), "singbox: image +load");
}

- (instancetype)initWithProvider:(NEPacketTunnelProvider *)provider
                  admitsSettings:(BOOL (^)(void))admitsSettings {
    self = [super init];
    if (self) {
        _provider     = provider;
        _admitsSettings = [admitsSettings copy];
        _monitorQueue = dispatch_queue_create("tech.twodice.morke.tunnel.monitor",
                                              DISPATCH_QUEUE_SERIAL);
        atomic_init(&_currentIfaceIndex, 0);
    }
    return self;
}

- (void)tearDownPathMonitor {
    dispatch_sync(self.monitorQueue, ^{
        self->_pathMonitorTornDown = YES;
        if (self->_pathMonitor) {
            nw_path_monitor_cancel(self->_pathMonitor);
            self->_pathMonitor = nil;
        }
        self.interfaceListener = nil;
    });
}

- (void)reset {
    [self tearDownPathMonitor];
}

- (BOOL)openTun:(id<LibboxTunOptions>)options
          ret0_:(int32_t *)ret0_
          error:(NSError **)error {
    if (!options || !ret0_) {
        if (error) {
            *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:10
                                     userInfo:@{NSLocalizedDescriptionKey:
                                                    @"nil TUN options or return pointer"}];
        }
        return NO;
    }
    NEPacketTunnelProvider *provider = self.provider;
    if (!provider) {
        if (error) {
            *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:11
                                     userInfo:@{NSLocalizedDescriptionKey:
                                                    @"provider already deallocated"}];
        }
        return NO;
    }

    NEPacketTunnelNetworkSettings *settings =
        [[NEPacketTunnelNetworkSettings alloc] initWithTunnelRemoteAddress:@"127.0.0.1"];
    settings.MTU = @([options getMTU]);
#if TARGET_OS_TV
    bool claimsHalves = false;
#else
    NEVPNProtocol *profile = provider.protocolConfiguration;
    bool claimsHalves = morke_claims_default_halves(profile.includeAllNetworks, profile.enforceRoutes);
#endif
#if TARGET_OS_OSX
    BOOL allowsExcludedRoutes = !profile.includeAllNetworks && !profile.enforceRoutes;
#endif
    if (claimsHalves && [options getAutoRoute]) {
        os_log(MorkeTunnelLog(),
               "[sing-box] openTun: the profile enforces routes, each default route claimed also as its two halves (T-CFG-84)");
    }

    NSMutableArray<NSString *> *v4Addrs = [NSMutableArray array];
    NSMutableArray<NSString *> *v4Masks = [NSMutableArray array];
    id<LibboxRoutePrefixIterator> iter4 = [options getInet4Address];
    while (iter4 && [iter4 hasNext]) {
        LibboxRoutePrefix *rp = [iter4 next];
        if (rp) {
            [v4Addrs addObject:[rp address]];
            [v4Masks addObject:[rp mask]];
        }
    }
    if (v4Addrs.count > 0) {
        NEIPv4Settings *ipv4 = [[NEIPv4Settings alloc] initWithAddresses:v4Addrs
                                                             subnetMasks:v4Masks];
        if ([options getAutoRoute]) {
            ipv4.includedRoutes = MorkeIncludedIPv4Routes(claimsHalves);
        }
#if TARGET_OS_OSX
        NSMutableArray<NEIPv4Route *> *v4Excluded = [NSMutableArray array];
        NSUInteger v4Dropped = 0;
        id<LibboxRoutePrefixIterator> exclude4 = [options getInet4RouteExcludeAddress];
        while (exclude4 && [exclude4 hasNext]) {
            LibboxRoutePrefix *rp = [exclude4 next];
            if (!rp) continue;
            if (MorkeIsTailscaleRange(rp, AF_INET)) {
                [v4Excluded addObject:[[NEIPv4Route alloc] initWithDestinationAddress:[rp address]
                                                                          subnetMask:[rp mask]]];
            } else {
                v4Dropped += 1;
            }
        }
        if (v4Dropped > 0) {
            os_log_error(MorkeTunnelLog(),
                         "[sing-box] openTun: %lu IPv4 route exclusion(s) dropped, not Tailscale's range (T-MAC-29)",
                         (unsigned long)v4Dropped);
        }
        if (v4Excluded.count > 0 && allowsExcludedRoutes) {
            ipv4.excludedRoutes = v4Excluded;
            os_log(MorkeTunnelLog(), "[sing-box] openTun: %lu IPv4 route(s) excluded from the tunnel (T-MAC-29)",
                   (unsigned long)v4Excluded.count);
        } else if (v4Excluded.count > 0) {
            os_log_error(MorkeTunnelLog(),
                         "[sing-box] openTun: IPv4 route exclusions ignored, includeAllNetworks or enforceRoutes is on (T-MAC-29)");
        }
#endif
        settings.IPv4Settings = ipv4;
    }

    NSMutableArray<NSString *> *v6Addrs    = [NSMutableArray array];
    NSMutableArray<NSNumber *> *v6Prefixes = [NSMutableArray array];
    id<LibboxRoutePrefixIterator> iter6 = [options getInet6Address];
    while (iter6 && [iter6 hasNext]) {
        LibboxRoutePrefix *rp = [iter6 next];
        if (rp) {
            [v6Addrs    addObject:[rp address]];
            [v6Prefixes addObject:@([rp prefix])];
        }
    }
    if (v6Addrs.count > 0) {
        NEIPv6Settings *ipv6 = [[NEIPv6Settings alloc] initWithAddresses:v6Addrs
                                                    networkPrefixLengths:v6Prefixes];
        if ([options getAutoRoute]) {
            ipv6.includedRoutes = MorkeIncludedIPv6Routes(claimsHalves);
        }
#if TARGET_OS_OSX
        NSMutableArray<NEIPv6Route *> *v6Excluded = [NSMutableArray array];
        NSUInteger v6Dropped = 0;
        id<LibboxRoutePrefixIterator> exclude6 = [options getInet6RouteExcludeAddress];
        while (exclude6 && [exclude6 hasNext]) {
            LibboxRoutePrefix *rp = [exclude6 next];
            if (!rp) continue;
            if (MorkeIsTailscaleRange(rp, AF_INET6)) {
                [v6Excluded addObject:[[NEIPv6Route alloc] initWithDestinationAddress:[rp address]
                                                                  networkPrefixLength:@([rp prefix])]];
            } else {
                v6Dropped += 1;
            }
        }
        if (v6Dropped > 0) {
            os_log_error(MorkeTunnelLog(),
                         "[sing-box] openTun: %lu IPv6 route exclusion(s) dropped, not Tailscale's range (T-MAC-29)",
                         (unsigned long)v6Dropped);
        }
        if (v6Excluded.count > 0 && allowsExcludedRoutes) {
            ipv6.excludedRoutes = v6Excluded;
            os_log(MorkeTunnelLog(), "[sing-box] openTun: %lu IPv6 route(s) excluded from the tunnel (T-MAC-29)",
                   (unsigned long)v6Excluded.count);
        } else if (v6Excluded.count > 0) {
            os_log_error(MorkeTunnelLog(),
                         "[sing-box] openTun: IPv6 route exclusions ignored, includeAllNetworks or enforceRoutes is on (T-MAC-29)");
        }
#endif
        settings.IPv6Settings = ipv6;
    } else if (v4Addrs.count > 0) {
        os_log_error(MorkeTunnelLog(),
                     "[sing-box] openTun: IPv4-only config, no IPv6Settings claimed — potential v6 leak on dual-stack (T-REL-2)");
    }

    NSError *dnsErr = nil;
    id<LibboxStringIterator> dnsIter = [options getDNSServerAddress:&dnsErr];
    NSMutableArray<NSString *> *dnsServers = [NSMutableArray array];
    if (!dnsErr && dnsIter) {
        while ([dnsIter hasNext]) {
            [dnsServers addObject:[dnsIter next]];
        }
    }
    if (dnsServers.count > 0) {
        NEDNSSettings *dns = [[NEDNSSettings alloc] initWithServers:dnsServers];
        dns.matchDomains = @[@""];
        settings.DNSSettings = dns;
    } else if ([options getAutoRoute]) {
        os_log_error(MorkeTunnelLog(),
                     "[sing-box] openTun: no usable DNS under auto_route — aborting start (dnsErr: %{public}@)",
                     dnsErr ? dnsErr.localizedDescription : @"nil (zero servers)");
        if (error) {
            *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:14
                                     userInfo:@{NSLocalizedDescriptionKey:
                                                    @"no usable DNS servers under auto_route"}];
        }
        return NO;
    }

    if (!self.admitsSettings()) {
        os_log(MorkeTunnelLog(), "[sing-box] openTun: a stop came first, the tunnel settings are not asked for (T-CFG-86)");
        if (error) {
            *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:15
                                     userInfo:@{NSLocalizedDescriptionKey:
                                                    @"the tunnel is stopping"}];
        }
        return NO;
    }

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSError *settingsError = nil;
    [provider setTunnelNetworkSettings:settings completionHandler:^(NSError *e) {
        settingsError = e;
        dispatch_semaphore_signal(sem);
    }];
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC))) != 0) {
        os_log_error(MorkeTunnelLog(), "[sing-box] setTunnelNetworkSettings timed out after 10 s");
        if (error) {
            *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:13
                                     userInfo:@{NSLocalizedDescriptionKey:
                                                    @"setTunnelNetworkSettings timed out"}];
        }
        return NO;
    }
    if (settingsError) {
        os_log_error(MorkeTunnelLog(), "[sing-box] setTunnelNetworkSettings failed: %{public}@",
                     settingsError.localizedDescription);
        if (error) { *error = settingsError; }
        return NO;
    }

    NSNumber *fdNum = nil;
    @try {
        fdNum = [provider.packetFlow valueForKeyPath:@"socket.fileDescriptor"];
    } @catch (NSException *exception) {
        os_log_error(MorkeTunnelLog(), "[sing-box] packetFlow fd KVO read failed: %{public}@",
                     exception.name);
        fdNum = nil;
    }
    int32_t fd = (fdNum != nil) ? [fdNum intValue] : -1;
    if (fd >= 0) {
        *ret0_ = fd;
        return YES;
    }
    fd = LibboxGetTunnelFileDescriptor();
    if (fd >= 0) {
        *ret0_ = fd;
        return YES;
    }
    if (error) {
        *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:12
                                 userInfo:@{NSLocalizedDescriptionKey:
                                                @"failed to obtain TUN file descriptor"}];
    }
    return NO;
}

- (BOOL)usePlatformAutoDetectInterfaceControl { return NO; }

- (BOOL)autoDetectInterfaceControl:(int32_t)fd error:(NSError **)error {
    int32_t ifindex = atomic_load(&_currentIfaceIndex);
    if (ifindex <= 0) return YES;

    uint32_t uindex = (uint32_t)ifindex;

    if (setsockopt((int)fd, IPPROTO_IP, IP_BOUND_IF, &uindex, sizeof(uindex)) != 0) {
        os_log_error(MorkeTunnelLog(), "[sing-box] IP_BOUND_IF ifindex=%u: %{public}s", uindex, strerror(errno));
    }
    if (setsockopt((int)fd, IPPROTO_IPV6, IPV6_BOUND_IF, &uindex, sizeof(uindex)) != 0) {
        os_log_error(MorkeTunnelLog(), "[sing-box] IPV6_BOUND_IF ifindex=%u: %{public}s", uindex, strerror(errno));
    }
    return YES;
}

- (BOOL)usePlatformShell { return NO; }
- (BOOL)checkPlatformShell:(NSError **)error { return YES; }

- (nullable LibboxConnectionOwner *)findConnectionOwner:(int32_t)ipProtocol
                                          sourceAddress:(nullable NSString *)sourceAddress
                                             sourcePort:(int32_t)sourcePort
                                     destinationAddress:(nullable NSString *)destinationAddress
                                        destinationPort:(int32_t)destinationPort
                                                  error:(NSError **)error {
    return nil;
}

- (BOOL)startDefaultInterfaceMonitor:(id<LibboxInterfaceUpdateListener>)listener
                               error:(NSError **)error {
    self.interfaceListener = listener;
    __weak typeof(self) weakSelf = self;
    nw_path_monitor_t monitor = nw_path_monitor_create();
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        nw_path_status_t status = nw_path_get_status(path);
        __block MorkeDefaultInterface choice = morke_no_default_interface();
        nw_path_enumerate_interfaces(path, ^bool(nw_interface_t iface) {
            return !morke_take_default_interface(status,
                                                 nw_interface_get_name(iface),
                                                 nw_interface_get_index(iface),
                                                 kMorkeBridgeCanLead,
                                                 &choice);
        });

        NSString *name  = [NSString stringWithUTF8String:choice.name] ?: @"";
        int32_t   index = choice.index;
        BOOL      found = index != MORKE_NO_INTERFACE_INDEX;
        if (atomic_exchange(&strongSelf->_currentIfaceIndex, index) != index) {
            if (found) {
                os_log(MorkeTunnelLog(), "[sing-box] default interface: %{public}s, index %d",
                       choice.name, index);
            } else {
                os_log(MorkeTunnelLog(), "[sing-box] default interface: none, path status %d", (int)status);
            }
        }

        BOOL isExpensive   = found && nw_path_is_expensive(path);
        BOOL isConstrained = found && nw_path_is_constrained(path);
        [strongSelf.interfaceListener updateDefaultInterface:name
                                             interfaceIndex:index
                                                isExpensive:isExpensive
                                             isConstrained:isConstrained];
    });
    nw_path_monitor_set_queue(monitor, self.monitorQueue);
    nw_path_monitor_start(monitor);
    dispatch_sync(self.monitorQueue, ^{
        if (self->_pathMonitorTornDown) {
            nw_path_monitor_cancel(monitor);
            self.interfaceListener = nil;
            return;
        }
        self->_pathMonitor = monitor;
    });
    return YES;
}

- (BOOL)closeDefaultInterfaceMonitor:(id<LibboxInterfaceUpdateListener>)listener
                               error:(NSError **)error {
    [self tearDownPathMonitor];
    return YES;
}

- (nullable id<LibboxNetworkInterfaceIterator>)getInterfaces:(NSError **)error {
    struct ifaddrs *addrs = NULL;
    if (getifaddrs(&addrs) != 0) {
        os_log_error(MorkeTunnelLog(), "[sing-box] getInterfaces: getifaddrs failed: %{public}s", strerror(errno));
        return [[EXTNetworkInterfaceIterator alloc] initWithInterfaces:@[]];
    }

    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *addrsByName =
        [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *flagsByName = [NSMutableDictionary dictionary];

    NSString *myTUN = self.myInterfaceName;
    int32_t defaultIndex = atomic_load(&_currentIfaceIndex);

    for (struct ifaddrs *ifa = addrs; ifa != NULL; ifa = ifa->ifa_next) {
        if (!ifa->ifa_name) continue;
        const char   *cname = ifa->ifa_name;
        unsigned int  flags = ifa->ifa_flags;

        uint32_t bridgeIndex = morke_is_bridge_interface(cname, flags) ? if_nametoindex(cname) : 0;
        if (!morke_engine_lists_interface(cname, flags, bridgeIndex, defaultIndex)) continue;

        NSString *name = [NSString stringWithUTF8String:cname];
        if (myTUN.length && [name isEqualToString:myTUN]) continue;

        if (flagsByName[name] == nil) flagsByName[name] = @(flags);
        if (!addrsByName[name]) addrsByName[name]  = [NSMutableArray array];

        if (!ifa->ifa_addr) continue;
        int af = ifa->ifa_addr->sa_family;

        if (af == AF_INET) {
            char buf[INET_ADDRSTRLEN];
            struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
            if (!inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) continue;

            int prefix = morke_ipv4_netmask_prefix(ifa->ifa_netmask);
            [addrsByName[name] addObject:[NSString stringWithFormat:@"%s/%d", buf, prefix]];

        } else if (af == AF_INET6) {
            const uint8_t *addrBytes = (const uint8_t *)ifa->ifa_addr + 8;
            if (morke_ipv6_is_link_local(ifa->ifa_addr)) continue;

            char buf[INET6_ADDRSTRLEN];
            if (!inet_ntop(AF_INET6, addrBytes, buf, sizeof(buf))) continue;

            int prefix = morke_ipv6_netmask_prefix(ifa->ifa_netmask);
            [addrsByName[name] addObject:[NSString stringWithFormat:@"%s/%d", buf, prefix]];
        }
    }
    freeifaddrs(addrs);

    NSMutableArray<LibboxNetworkInterface *> *result = [NSMutableArray array];
    int sockfd = socket(AF_INET, SOCK_DGRAM, 0);

    for (NSString *name in addrsByName) {
        const char *cname = name.UTF8String;

        LibboxNetworkInterface *iface = [[LibboxNetworkInterface alloc] init];
        iface.name  = name;
        iface.index = (int32_t)if_nametoindex(cname);
        iface.flags = [flagsByName[name] intValue];
        switch (morke_interface_type_for_name(cname)) {
            case MorkeInterfaceTypeWIFI:     iface.type = LibboxInterfaceTypeWIFI;     break;
            case MorkeInterfaceTypeCellular: iface.type = LibboxInterfaceTypeCellular; break;
            default:                         iface.type = LibboxInterfaceTypeOther;    break;
        }

        if (sockfd >= 0) {
            struct ifreq ifr;
            memset(&ifr, 0, sizeof(ifr));
            strncpy(ifr.ifr_name, cname, IFNAMSIZ - 1);
            iface.mtu = (ioctl(sockfd, SIOCGIFMTU, &ifr) == 0) ? ifr.ifr_mtu : 1500;
        } else {
            iface.mtu = 1500;
        }

        iface.addresses = [[EXTStringIterator alloc] initWithStrings:addrsByName[name]];
        [result addObject:iface];
    }
    if (sockfd >= 0) close(sockfd);

    os_log(MorkeTunnelLog(), "[sing-box] getInterfaces: %lu interface(s)", (unsigned long)result.count);
    return [[EXTNetworkInterfaceIterator alloc] initWithInterfaces:result];
}

- (BOOL)startNeighborMonitor:(id<LibboxNeighborUpdateListener>)listener
                       error:(NSError **)error {
    return YES;
}

- (BOOL)closeNeighborMonitor:(id<LibboxNeighborUpdateListener>)listener
                       error:(NSError **)error {
    return YES;
}

- (void)registerMyInterface:(NSString *)name {
    self.myInterfaceName = name;
}

- (BOOL)underNetworkExtension { return YES; }

- (BOOL)includeAllNetworks {
#if TARGET_OS_TV
    return NO;
#else
    return self.provider.protocolConfiguration.includeAllNetworks;
#endif
}

- (void)clearDNSCache {}
- (nullable LibboxWIFIState *)readWIFIState { return nil; }

- (BOOL)sendNotification:(LibboxNotification *)notification error:(NSError **)error {
    return YES;
}
- (BOOL)cancelNotification:(nullable NSString *)identifier typeID:(int32_t)typeID error:(NSError **)error {
    return YES;
}
- (nullable id<LibboxLocalDNSTransport>)localDNSTransport { return nil; }

- (BOOL)usePlatformBridge { return NO; }

- (nullable id<LibboxBridgeSession>)createBridge:(nullable LibboxBridgeOptions *)options
                                           error:(NSError **)error {
    if (error) {
        *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:22
                                 userInfo:@{NSLocalizedDescriptionKey:
                                                @"L3 bridge not supported"}];
    }
    return nil;
}

- (NSString *)lookupSFTPServer:(NSError **)error { return @""; }

- (nullable LibboxPlatformUser *)lookupUser:(nullable NSString *)username
                                      error:(NSError **)error {
    return nil;
}

- (nullable id<LibboxShellSession>)openShellSession:(nullable LibboxPlatformUser *)user
                                            command:(nullable NSString *)command
                                            environ:(nullable id<LibboxStringIterator>)environ
                                               term:(nullable NSString *)term
                                               rows:(int32_t)rows
                                               cols:(int32_t)cols
                                              error:(NSError **)error {
    if (error) {
        *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:20
                                 userInfo:@{NSLocalizedDescriptionKey:
                                                @"shell sessions not supported on iOS"}];
    }
    return nil;
}

- (NSString *)readSystemSSHHostKey:(NSError **)error { return @""; }
- (NSString *)tailscaleHostname { return @""; }

- (BOOL)serviceStop:(NSError **)error {
    NSError *stopError =
        [NSError errorWithDomain:kMorkeTunnelErrorDomain code:30
                        userInfo:@{NSLocalizedDescriptionKey:
                                       @"sing-box engine requested stop (engine-fatal)"}];
    [self.provider cancelTunnelWithError:stopError];
    return YES;
}

- (BOOL)serviceReload:(NSError **)error { return YES; }

- (BOOL)setSystemProxyEnabled:(BOOL)enabled error:(NSError **)error { return YES; }

- (nullable LibboxSystemProxyStatus *)getSystemProxyStatus:(NSError **)error {
    return [[LibboxSystemProxyStatus alloc] init];
}

- (void)writeDebugMessage:(nullable NSString *)message {
#if DEBUG
    if (message.length > 0) {
        os_log_debug(MorkeTunnelLog(), "[sing-box][dbg] %{private}@", message);
    }
#endif
}

- (BOOL)connectSSHAgent:(int32_t *)ret0_ error:(NSError **)error {
    if (error) {
        *error = [NSError errorWithDomain:kMorkeTunnelErrorDomain code:21
                                 userInfo:@{NSLocalizedDescriptionKey:
                                                @"SSH agent not supported on iOS"}];
    }
    return NO;
}

- (BOOL)triggerNativeCrash:(NSError **)error { return YES; }

@end
