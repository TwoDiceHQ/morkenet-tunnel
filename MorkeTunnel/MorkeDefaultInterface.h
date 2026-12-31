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

#ifndef MORKE_DEFAULT_INTERFACE_H
#define MORKE_DEFAULT_INTERFACE_H

#include <Network/Network.h>
#include <net/if.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "MorkeTunnelNetHelpers.h"

#define MORKE_NO_INTERFACE_INDEX (-1)

typedef struct {
    char    name[IFNAMSIZ];
    int32_t index;
} MorkeDefaultInterface;

static inline MorkeDefaultInterface morke_no_default_interface(void) {
    MorkeDefaultInterface none = { "", MORKE_NO_INTERFACE_INDEX };
    return none;
}

static inline bool morke_path_offers_interfaces(nw_path_status_t status) {
    return status == nw_path_status_satisfied || status == nw_path_status_satisfiable;
}

static inline bool morke_take_default_interface(nw_path_status_t status,
                                                const char *name,
                                                uint32_t index,
                                                bool bridge_can_lead,
                                                MorkeDefaultInterface *choice) {
    if (!morke_path_offers_interfaces(status)) return false;
    if (!name || name[0] == '\0' || strlen(name) >= IFNAMSIZ) return false;
    if (index == 0 || index > INT32_MAX) return false;
    if (!morke_is_physical_interface(name, IFF_UP)
        && !(bridge_can_lead && morke_is_bridge_interface(name, IFF_UP))) return false;
    strlcpy(choice->name, name, sizeof(choice->name));
    choice->index = (int32_t)index;
    return true;
}

static inline bool morke_engine_lists_interface(const char *name,
                                                unsigned int flags,
                                                uint32_t index,
                                                int32_t default_index) {
    if (morke_is_physical_interface(name, flags)) return true;
    if (default_index <= 0 || index != (uint32_t)default_index) return false;
    return morke_is_bridge_interface(name, flags);
}

#endif
