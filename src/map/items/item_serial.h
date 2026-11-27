/*
===========================================================================

  Copyright (c) 2026 LandSandBoat Dev Teams

  This program is free software: you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation, either version 3 of the License, or
  (at your option) any later version.

  This program is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with this program.  If not, see http://www.gnu.org/licenses/

===========================================================================
*/

#pragma once

#include "common/cbasetypes.h"

class CCharEntity;
class CItem;
class Scheduler;

namespace xi::items
{

// Where a stack that needed a serial came from, recorded in audit_item_mint
enum class ItemOrigin : uint8
{
    Unknown,
    Script,
    Loot,
    Shop,
    Synthesis,
    Fishing,
    Gardening,
    Linkshell,
    Storage,
    DeliveryBox,
    AuctionHouse,
    Trade,
    Bazaar,
    Split,
};

struct MintRecord
{
    uint32     charId{};
    uint16     zoneId{};
    uint16     itemId{};
    uint32     quantity{};
    ItemOrigin origin{ ItemOrigin::Unknown };
    uint64     parent{};
};

// Unique across every map process, zero when no serial block could be reserved
auto mintSerial(const MintRecord& record, Scheduler* scheduler) -> uint64;

// For a stack the character is about to receive
auto mintSerial(const CCharEntity* PChar, uint16 itemId, uint32 quantity, ItemOrigin origin, uint64 parent = 0) -> uint64;

// The stack's own serial when all of it moves, a split from it when only part does
auto movedSerial(const CCharEntity* PChar, const CItem& source, uint32 quantity) -> uint64;

} // namespace xi::items
