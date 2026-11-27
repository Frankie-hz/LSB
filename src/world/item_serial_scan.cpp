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

#include "item_serial_scan.h"

#include "common/cbasetypes.h"
#include "common/database.h"
#include "common/earth_time.h"
#include "common/logging.h"

namespace itemserials
{

void ScanForCollisions()
{
    const auto scannedAt = earth_time::timestamp();

    // Outbox rows already sent are receipts of the inbox row they mirror, and sold listings are history
    const auto insert = db::preparedStmt(
        "INSERT INTO item_serial_collisions(serial, place, charid, container, slot, itemid, quantity, first_seen, last_seen) "
        "SELECT live.serial, live.place, live.charid, live.container, live.slot, live.itemid, live.quantity, ?, ? "
        "FROM ("
        "    SELECT serial, 'inventory' AS place, charid, location AS container, slot, itemId AS itemid, quantity "
        "    FROM char_inventory WHERE serial != 0 "
        "    UNION ALL "
        "    SELECT serial, 'delivery_box', charid, box, slot, itemid, quantity "
        "    FROM delivery_box WHERE serial != 0 AND (box = 1 OR sent = 0) "
        "    UNION ALL "
        "    SELECT ah.serial, 'auction_house', ah.seller, 0, ah.id, ah.itemid, IF(ah.stack = 1, ib.stackSize, 1) "
        "    FROM auction_house ah INNER JOIN item_basic ib ON ib.itemid = ah.itemid WHERE ah.serial != 0 AND ah.sale = 0"
        ") AS live "
        "INNER JOIN ("
        "    SELECT serial FROM ("
        "        SELECT serial FROM char_inventory WHERE serial != 0 "
        "        UNION ALL "
        "        SELECT serial FROM delivery_box WHERE serial != 0 AND (box = 1 OR sent = 0) "
        "        UNION ALL "
        "        SELECT serial FROM auction_house WHERE serial != 0 AND sale = 0"
        "    ) AS held GROUP BY serial HAVING COUNT(*) > 1"
        ") AS copies ON copies.serial = live.serial "
        "ON DUPLICATE KEY UPDATE itemid = VALUES(itemid), quantity = VALUES(quantity), last_seen = VALUES(last_seen)",
        scannedAt,
        scannedAt);

    if (!insert)
    {
        ShowErrorFmt("Item serial scan failed");
        return;
    }

    const auto found = db::preparedStmt("SELECT COUNT(DISTINCT serial) AS serials FROM item_serial_collisions WHERE last_seen = ?", scannedAt);
    if (!found || !found->next())
    {
        ShowErrorFmt("Item serial scan could not count its results");
        return;
    }

    const auto serials = found->get<uint32>("serials");
    if (serials == 0)
    {
        ShowInfoFmt("Item serial scan found no serial held in more than one place");
        return;
    }

    ShowWarningFmt("Item serial scan found {} serials held in more than one place, see item_serial_collisions", serials);
}

} // namespace itemserials
