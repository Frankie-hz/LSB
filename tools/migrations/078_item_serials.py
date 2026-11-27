import mariadb

serial_tables = [
    "char_inventory",
    "delivery_box",
    "auction_house",
    "audit_trade",
    "audit_bazaar",
    "audit_dbox",
    "audit_vendor",
]


def migration_name():
    return "Adding item serials"


def check_preconditions(cur):
    return


def tables_without_serial(cur):
    missing = []
    for table in serial_tables:
        cur.execute("SHOW COLUMNS FROM " + table + " WHERE Field = 'serial';")
        if not cur.fetchone():
            missing.append(table)
    return missing


def needs_to_run(cur):
    return len(tables_without_serial(cur)) > 0


def migrate(cur, db):
    try:
        for table in tables_without_serial(cur):
            cur.execute(
                "ALTER TABLE " + table + " "
                "ADD COLUMN serial bigint(20) unsigned NOT NULL DEFAULT 0, "
                "ADD INDEX serial (serial);"
            )

        # Existing items take serials from the first unreserved block, then every block they used is reserved
        cur.execute(
            "SELECT @serial := (COALESCE(MAX(block), 0) + 1) * 1000 - 1 FROM item_serial_blocks;"
        )
        cur.execute(
            "UPDATE char_inventory SET serial = (@serial := @serial + 1) "
            "WHERE serial = 0 AND itemId != 65535;"
        )
        cur.execute(
            "UPDATE delivery_box SET serial = (@serial := @serial + 1) "
            "WHERE serial = 0 AND itemid != 65535 AND (box = 1 OR sent = 0);"
        )
        cur.execute(
            "UPDATE auction_house SET serial = (@serial := @serial + 1) "
            "WHERE serial = 0 AND sale = 0;"
        )
        cur.execute(
            "INSERT IGNORE INTO item_serial_blocks (block, reserved_at) "
            "VALUES (FLOOR(@serial / 1000), UNIX_TIMESTAMP());"
        )
        db.commit()
    except mariadb.Error as err:
        print("Something went wrong: {}".format(err))
