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

#include "item_serial.h"

#include "common/database.h"
#include "common/earth_time.h"
#include "common/logging.h"
#include "common/scheduler/scheduler.h"
#include "common/settings.h"

#include "entities/char_entity.h"
#include "items/item.h"
#include "map_session.h"

#include <magic_enum/magic_enum.hpp>

#include <mutex>
#include <string>

namespace
{

constexpr uint64 SerialsPerBlock = 1000;

std::mutex serialMutex;
uint64     nextSerial = 0;
uint64     blockEnd   = 0;

// AUTO_INCREMENT values survive a rollback, so a block reserved inside a failed transaction is never handed out again
auto reserveBlock() -> bool
{
    if (!db::preparedStmt("INSERT INTO item_serial_blocks(reserved_at) VALUES (UNIX_TIMESTAMP())"))
    {
        return false;
    }

    const auto rset = db::preparedStmt("SELECT LAST_INSERT_ID() AS block");
    if (!rset || !rset->next())
    {
        return false;
    }

    const auto block = rset->get<uint64>("block");
    if (block == 0)
    {
        return false;
    }

    nextSerial = block * SerialsPerBlock;
    blockEnd   = nextSerial + SerialsPerBlock;

    return true;
}

auto nextFreeSerial() -> uint64
{
    const auto lock = std::lock_guard<std::mutex>{ serialMutex };

    if (nextSerial == blockEnd && !reserveBlock())
    {
        return 0;
    }

    return nextSerial++;
}

void recordMint(const uint64 serial, const xi::items::MintRecord& record, Scheduler* scheduler)
{
    const auto insert = [serial, record, date = earth_time::timestamp()]()
    {
        constexpr auto query = db::Query("INSERT INTO audit_item_mint(serial, parent, itemid, quantity, charid, zoneid, origin, date) VALUES (?, ?, ?, ?, ?, ?, ?, ?)");

        const auto origin = std::string{ magic_enum::enum_name(record.origin) };
        if (!db::preparedStmt(query, serial, record.parent, record.itemId, record.quantity, record.charId, record.zoneId, origin, date))
        {
            ShowErrorFmt("Failed to log item serial {} (item: {}, quantity: {}, char: {}, origin: {})", serial, record.itemId, record.quantity, record.charId, origin);
        }
    };

    if (scheduler)
    {
        scheduler->postToWorkerThread(insert);
        return;
    }

    insert();
}

} // namespace

namespace xi::items
{

auto mintSerial(const MintRecord& record, Scheduler* scheduler) -> uint64
{
    const auto serial = nextFreeSerial();
    if (serial == 0)
    {
        ShowErrorFmt("mintSerial: no serial block could be reserved for item {} of char {}", record.itemId, record.charId);
        return 0;
    }

    if (settings::get<bool>("map.AUDIT_ITEM_SERIALS"))
    {
        recordMint(serial, record, scheduler);
    }

    return serial;
}

auto mintSerial(const CCharEntity* PChar, const uint16 itemId, const uint32 quantity, const ItemOrigin origin, const uint64 parent) -> uint64
{
    const auto record = MintRecord{
        .charId   = PChar->id,
        .zoneId   = static_cast<uint16>(PChar->getZone()),
        .itemId   = itemId,
        .quantity = quantity,
        .origin   = origin,
        .parent   = parent,
    };

    const auto scheduler = [PChar]() -> Scheduler*
    {
        if (PChar->PSession == nullptr)
        {
            return nullptr;
        }

        return PChar->PSession->scheduler;
    }();

    return mintSerial(record, scheduler);
}

auto movedSerial(const CCharEntity* PChar, const CItem& source, const uint32 quantity) -> uint64
{
    if (source.isType(ITEM_CURRENCY))
    {
        return 0;
    }

    if (quantity >= source.getQuantity())
    {
        return source.serial();
    }

    return mintSerial(PChar, source.getID(), quantity, ItemOrigin::Split, source.serial());
}

} // namespace xi::items
