---@diagnostic disable: undefined-field
local ffi = require('ffi')

ffi.cdef [[
    typedef struct {
        uint16_t id : 9;
        uint16_t size : 7;
        uint16_t sync;
        uint8_t  Command;
        int8_t   BoxNo;
        int8_t   PostWorkNo;
        int8_t   ItemWorkNo;
        int32_t  ItemStacks;
        int8_t   Result;
        int8_t   ResParam1;
        int8_t   ResParam2;
        int8_t   ResParam3;
        uint8_t  TargetName[16];
    } SERIAL_TEST_PBX;

    typedef struct {
        uint16_t id : 9;
        uint16_t size : 7;
        uint16_t sync;
        uint8_t  Command;
        int8_t   AucWorkIndex;
        int8_t   Result;
        int8_t   ResultStatus;
        uint32_t Price;
        uint16_t ItemField;
        uint16_t padding00;
        uint32_t ItemStacks;
        uint8_t  Parcel[40];
    } SERIAL_TEST_AUC;
]]

local pbxCommand =
{
    SET        = 0x02,
    SEND       = 0x03,
    RECV       = 0x06,
    GET        = 0x0A,
    OPEN_SEND  = 0x0D,
    OPEN_RECV  = 0x0E,
    CLOSE      = 0x0F,
}

local aucCommand =
{
    INFO       = 0x05,
    LOT_IN     = 0x0B,
    LOT_CANCEL = 0x0C,
    BID        = 0x0E,
}

local function findItem(player, itemId)
    local item = player:findItem(itemId, xi.inv.INVENTORY)
    assert(item, 'item ' .. tostring(itemId) .. ' not in inventory')

    return item
end

local function serialsOf(player, itemId)
    local serials = {}
    for _, item in ipairs(player:findItems(itemId, xi.inv.INVENTORY)) do
        table.insert(serials, item:getSerial())
    end

    return serials
end

local function sendPbx(player, command, fields)
    local packet = ffi.new('SERIAL_TEST_PBX')
    packet.Command    = command
    packet.BoxNo      = fields.box or -1
    packet.PostWorkNo = fields.post or -1
    packet.ItemWorkNo = fields.item or -1
    packet.ItemStacks = fields.stacks or -1

    if fields.target then
        ffi.copy(packet.TargetName, fields.target)
    end

    player.packets:send(0x04D, packet, ffi.sizeof(packet))
end

local function sendAuc(player, command, fields)
    local packet = ffi.new('SERIAL_TEST_AUC')
    packet.Command      = command
    packet.AucWorkIndex = fields.index or -1
    packet.Price        = fields.price or 0
    packet.ItemField    = fields.itemField or 0
    packet.ItemStacks   = fields.stacks or 0

    player.packets:send(0x04E, packet, ffi.sizeof(packet))
end

describe('Item serials', function()
    ---@type CClientEntityPair
    local p1
    ---@type CClientEntityPair
    local p2

    local crystal = xi.item.WIND_CRYSTAL
    local dagger  = xi.item.BRONZE_DAGGER

    before_each(function()
        p1 = xi.test.world:spawnPlayer({ zone = xi.zone.BASTOK_MINES })
        p2 = xi.test.world:spawnPlayer({ zone = xi.zone.BASTOK_MINES })

        p2:setPos(p1:getXPos(), p1:getYPos(), p1:getZPos())
    end)

    describe('minting', function()
        it('gives every new stack its own serial', function()
            p1:addItem(dagger)
            p1:addItem(dagger)

            local serials = serialsOf(p1, dagger)
            assert(#serials == 2, 'daggers found: ' .. tostring(#serials))
            assert(serials[1] ~= 0 and serials[2] ~= 0, 'a new stack has no serial')
            assert(serials[1] ~= serials[2], 'two new stacks share serial ' .. tostring(serials[1]))
        end)

        it('leaves gil without a serial', function()
            p1:addGil(100)

            local gil = p1:findItem(xi.item.GIL, xi.inv.INVENTORY)
            assert(gil, 'gil is missing')
            assert(gil:getSerial() == 0, 'gil has serial ' .. tostring(gil:getSerial()))
        end)
    end)

    describe('player trades', function()
        local function trade(itemId, quantity)
            p1.actions:tradeRequest(p2)
            p2.actions:tradeAccept()
            p1.actions:tradeOffer(1, findItem(p1, itemId):getSlotID(), itemId, quantity)
            p1.actions:tradeMake()
            p2.actions:tradeMake()
        end

        it('keep the serial of a stack traded whole', function()
            p1:addItem(dagger)
            local serial = findItem(p1, dagger):getSerial()

            trade(dagger, 1)

            p1.assert.no:hasItem(dagger)
            assert(findItem(p2, dagger):getSerial() == serial, 'received serial ' .. tostring(findItem(p2, dagger):getSerial()) .. ', sent ' .. tostring(serial))
        end)

        it('give the traded part of a stack a new serial', function()
            p1:addItem(crystal, 12)
            local serial = findItem(p1, crystal):getSerial()

            trade(crystal, 5)

            local received = findItem(p2, crystal):getSerial()
            assert(findItem(p1, crystal):getSerial() == serial, 'the remainder lost its serial')
            assert(received ~= 0 and received ~= serial, 'received serial ' .. tostring(received) .. ', source ' .. tostring(serial))
        end)
    end)

    describe('bazaar purchases', function()
        local price = 100

        local function list(quantity)
            p1:addItem(crystal, quantity)

            local item = findItem(p1, crystal)
            p1.actions:bazaarPrice(item:getSlotID(), price)
            p2.actions:bazaarOpen(p1)
            p2:addGil(price * 20)

            return item:getSlotID(), item:getSerial()
        end

        it('keep the serial of a stack bought whole', function()
            local slot, serial = list(4)

            p2.actions:bazaarBuy(slot, 4)

            assert(p2:getItemCount(crystal) == 4, 'buyer received: ' .. tostring(p2:getItemCount(crystal)))
            assert(findItem(p2, crystal):getSerial() == serial, 'bought serial ' .. tostring(findItem(p2, crystal):getSerial()) .. ', listed ' .. tostring(serial))
        end)

        it('give the bought part of a stack a new serial', function()
            local slot, serial = list(12)

            p2.actions:bazaarBuy(slot, 4)

            local bought = findItem(p2, crystal):getSerial()
            assert(findItem(p1, crystal):getSerial() == serial, 'the remainder lost its serial')
            assert(bought ~= 0 and bought ~= serial, 'bought serial ' .. tostring(bought) .. ', listed ' .. tostring(serial))
        end)
    end)

    describe('inventory moves', function()
        it('give the split-off part of a stack a new serial', function()
            p1:addItem(crystal, 12)
            local item   = findItem(p1, crystal)
            local serial = item:getSerial()

            p1.actions:moveItem(xi.inv.INVENTORY, item:getSlotID(), xi.inv.INVENTORY, 5)

            local serials = serialsOf(p1, crystal)
            assert(#serials == 2, 'stacks after the split: ' .. tostring(#serials))

            local kept = 0
            for _, held in ipairs(serials) do
                assert(held ~= 0, 'a stack has no serial after the split')

                if held == serial then
                    kept = kept + 1
                end
            end

            assert(kept == 1, 'stacks holding the original serial: ' .. tostring(kept))
        end)

        it('keep the serial of the stack a merge lands on', function()
            p1:addItem(crystal, 5)
            p1:addItem(crystal, 5)

            local before = serialsOf(p1, crystal)

            p1.actions:sortContainer(xi.inv.INVENTORY)

            local after = serialsOf(p1, crystal)
            assert(#after == 1, 'stacks after sorting: ' .. tostring(#after))
            assert(after[1] == before[1] or after[1] == before[2], 'merged stack took serial ' .. tostring(after[1]))
        end)
    end)

    describe('delivery box', function()
        local function deliver(itemId, quantity)
            p1:setGMLevel(1)
            p2:setGMLevel(1)

            sendPbx(p1, pbxCommand.OPEN_SEND, {})
            sendPbx(p1, pbxCommand.SET, { box = 2, post = 0, item = findItem(p1, itemId):getSlotID(), stacks = quantity, target = p2:getName() })
            sendPbx(p1, pbxCommand.SEND, { box = 2, post = 0 })
            sendPbx(p1, pbxCommand.CLOSE, {})

            sendPbx(p2, pbxCommand.OPEN_RECV, {})
            sendPbx(p2, pbxCommand.RECV, { box = 1, post = 0, item = 1 })
            sendPbx(p2, pbxCommand.GET, { box = 1, post = 0 })
            sendPbx(p2, pbxCommand.CLOSE, {})
        end

        it('keeps the serial of a stack sent whole', function()
            p1:addItem(dagger)
            local serial = findItem(p1, dagger):getSerial()

            deliver(dagger, 1)

            p1.assert.no:hasItem(dagger)
            assert(findItem(p2, dagger):getSerial() == serial, 'delivered serial ' .. tostring(findItem(p2, dagger):getSerial()) .. ', sent ' .. tostring(serial))
        end)

        it('gives the sent part of a stack a new serial', function()
            p1:addItem(crystal, 12)
            local serial = findItem(p1, crystal):getSerial()

            deliver(crystal, 5)

            local delivered = findItem(p2, crystal):getSerial()
            assert(findItem(p1, crystal):getSerial() == serial, 'the remainder lost its serial')
            assert(delivered ~= 0 and delivered ~= serial, 'delivered serial ' .. tostring(delivered) .. ', source ' .. tostring(serial))
        end)
    end)

    describe('auction house', function()
        -- one gil undercuts any listing already in the database, so the bid lands on ours
        local price = 1

        local function listSingle(itemId)
            p1:addGil(10000)
            sendAuc(p1, aucCommand.LOT_IN, { index = 0, price = price, itemField = findItem(p1, itemId):getSlotID(), stacks = 1 })
        end

        it('gives a single listed from a stack its own serial and carries it to the buyer', function()
            p1:addItem(crystal, 12)
            local serial = findItem(p1, crystal):getSerial()

            listSingle(crystal)

            assert(p1:getItemCount(crystal) == 11, 'seller kept: ' .. tostring(p1:getItemCount(crystal)))
            assert(findItem(p1, crystal):getSerial() == serial, 'the remainder lost its serial')

            p2:addGil(1000)
            sendAuc(p2, aucCommand.BID, { index = 0, price = price, itemField = crystal, stacks = 1 })

            local bought = findItem(p2, crystal):getSerial()
            assert(bought ~= 0 and bought ~= serial, 'bought serial ' .. tostring(bought) .. ', source ' .. tostring(serial))
        end)

        it('returns a cancelled listing with the serial it was listed with', function()
            p1:addItem(dagger)
            local serial = findItem(p1, dagger):getSerial()

            listSingle(dagger)
            p1.assert.no:hasItem(dagger)

            -- the sales status window loads the listings a cancel picks from
            sendAuc(p1, aucCommand.INFO, {})
            sendAuc(p1, aucCommand.LOT_CANCEL, { index = 0 })

            assert(findItem(p1, dagger):getSerial() == serial, 'returned serial ' .. tostring(findItem(p1, dagger):getSerial()) .. ', listed ' .. tostring(serial))
        end)
    end)
end)
