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

#include "MorkeTunnelNetHelpers.h"

#include <string.h>
#include <net/if.h>
#include <netinet/in.h>

bool morke_is_physical_interface(const char *name, unsigned int flags) {
    if (flags & IFF_LOOPBACK)              return false;
    if (!(flags & IFF_UP))                 return false;
    if (strncmp(name, "utun",   4) == 0)   return false;
    if (strncmp(name, "awdl",   4) == 0)   return false;
    if (strncmp(name, "llw",    3) == 0)   return false;
    if (strncmp(name, "anpi",   4) == 0)   return false;
    if (strncmp(name, "stf",    3) == 0)   return false;
    if (strncmp(name, "gif",    3) == 0)   return false;
    if (strncmp(name, "bridge", 6) == 0)   return false;
    if (strncmp(name, "ipsec",  5) == 0)   return false;
    return true;
}

bool morke_is_bridge_interface(const char *name, unsigned int flags) {
    if (flags & IFF_LOOPBACK) return false;
    if (!(flags & IFF_UP))    return false;
    return strncmp(name, "bridge", 6) == 0;
}

int32_t morke_interface_type_for_name(const char *name) {
    if (strncmp(name, "en",     2) == 0) return MorkeInterfaceTypeWIFI;
    if (strncmp(name, "pdp_ip", 6) == 0) return MorkeInterfaceTypeCellular;
    if (strncmp(name, "rmnet",  5) == 0) return MorkeInterfaceTypeCellular;
    return MorkeInterfaceTypeOther;
}

int morke_ipv4_netmask_prefix(const struct sockaddr *netmask) {
    int prefix = 0;
    if (netmask && netmask->sa_family == AF_INET) {
        const struct sockaddr_in *m = (const struct sockaddr_in *)netmask;
        const uint8_t *mb = (const uint8_t *)&m->sin_addr;
        size_t mlen = netmask->sa_len;
        uint32_t mask = 0;
        for (int i = 0; i < 4 && (size_t)(4 + i) < mlen; i++) {
            mask |= (uint32_t)mb[i] << (24 - 8 * i);
        }
        while (mask & 0x80000000U) { prefix++; mask <<= 1; }
    }
    return prefix;
}

int morke_ipv6_netmask_prefix(const struct sockaddr *netmask) {
    int prefix = 0;
    if (netmask && netmask->sa_family == AF_INET6) {
        size_t mlen = netmask->sa_len;
        const uint8_t *maskBytes = (const uint8_t *)netmask + 8;
        for (int i = 0; i < 16 && (size_t)(8 + i) < mlen; i++) {
            uint8_t byte = maskBytes[i];
            while (byte & 0x80U) { prefix++; byte <<= 1; }
            if (byte != 0) break;
        }
    }
    return prefix;
}

bool morke_ipv6_is_link_local(const struct sockaddr *addr) {
    if (!addr || addr->sa_family != AF_INET6 || addr->sa_len < 10) return false;
    const uint8_t *addrBytes = (const uint8_t *)addr + 8;
    return addrBytes[0] == 0xfe && (addrBytes[1] & 0xc0) == 0x80;
}

uint64_t morke_counter_delta(uint64_t previous, uint64_t current) {
    return current >= previous ? current - previous : current;
}

bool morke_stop_is_kill_switch_block(bool include_all_networks, long stop_reason) {
    if (!include_all_networks) return false;
    switch (stop_reason) {
        case 2:
        case 3:
        case 4:
        case 7:
        case 14:
        case 17:
            return true;
        default:
            return false;
    }
}

bool morke_claims_default_halves(bool include_all_networks, bool enforce_routes) {
    return enforce_routes && !include_all_networks;
}

size_t morke_included_routes(int family, bool claims_halves,
                             MorkeIncludedRoute routes[MORKE_MAX_INCLUDED_ROUTES]) {
    static const MorkeIncludedRoute v4[MORKE_MAX_INCLUDED_ROUTES] = {
        { "0.0.0.0",   "0.0.0.0",   0 },
        { "0.0.0.0",   "128.0.0.0", 1 },
        { "128.0.0.0", "128.0.0.0", 1 },
    };
    static const MorkeIncludedRoute v6[MORKE_MAX_INCLUDED_ROUTES] = {
        { "::",     NULL, 0 },
        { "::",     NULL, 1 },
        { "8000::", NULL, 1 },
    };
    if (family != AF_INET && family != AF_INET6) return 0;
    size_t count = claims_halves ? MORKE_MAX_INCLUDED_ROUTES : 1;
    memcpy(routes, family == AF_INET ? v4 : v6, count * sizeof(routes[0]));
    return count;
}
