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

#import <Foundation/Foundation.h>
#import <NetworkExtension/NetworkExtension.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability"
@import Libbox;
#pragma clang diagnostic pop

NS_ASSUME_NONNULL_BEGIN

@interface ExtensionPlatformInterface : NSObject <LibboxPlatformInterface, LibboxCommandServerHandler>

- (instancetype)initWithProvider:(NEPacketTunnelProvider *)provider
                  admitsSettings:(BOOL (^)(void))admitsSettings NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)reset;

@end

NS_ASSUME_NONNULL_END

#include "MorkeTunnelNetHelpers.h"
