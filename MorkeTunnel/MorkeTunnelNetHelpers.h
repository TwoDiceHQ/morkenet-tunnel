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

#ifndef MORKE_TUNNEL_NET_HELPERS_H
#define MORKE_TUNNEL_NET_HELPERS_H

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <sys/socket.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    MorkeInterfaceTypeOther    = 0,
    MorkeInterfaceTypeWIFI     = 1,
    MorkeInterfaceTypeCellular = 2,
} MorkeInterfaceType;

bool morke_is_physical_interface(const char *name, unsigned int flags);

bool morke_is_bridge_interface(const char *name, unsigned int flags);

int32_t morke_interface_type_for_name(const char *name);

int morke_ipv4_netmask_prefix(const struct sockaddr *netmask);

int morke_ipv6_netmask_prefix(const struct sockaddr *netmask);

bool morke_ipv6_is_link_local(const struct sockaddr *addr);

uint64_t morke_counter_delta(uint64_t previous, uint64_t current);

bool morke_stop_is_kill_switch_block(bool include_all_networks, long stop_reason);

#define MORKE_MAX_INCLUDED_ROUTES 3

typedef struct {
    const char *address;
    const char *ipv4_mask;
    int         prefix;
} MorkeIncludedRoute;

bool morke_claims_default_halves(bool include_all_networks, bool enforce_routes);

size_t morke_included_routes(int family, bool claims_halves,
                             MorkeIncludedRoute routes[MORKE_MAX_INCLUDED_ROUTES]);

#ifdef __cplusplus
}
#endif

#endif
