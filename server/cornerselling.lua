local StolenDrugs = {}
local MaxBagAmount = 15

local function getAvailableDrugs(source)
    local AvailableDrugs = {}
    local Player = exports['qb-core']:GetPlayer(source)

    if not Player then return nil end

    for k in pairs(Config.DrugsPrice) do
        local item = Player.GetItemByName(k)

        if item then
            AvailableDrugs[#AvailableDrugs + 1] = {
                item = item.name,
                amount = item.amount,
                label = sharedItems[item.name]['label']
            }
        end
    end
    return table.type(AvailableDrugs) ~= 'empty' and AvailableDrugs or nil
end

local function getOfferedDrug(availableDrugs, drugType, amount)
    local drug = availableDrugs[drugType]
    if not drug or math.type(amount) ~= 'integer' or amount < 1 or amount > MaxBagAmount then return nil end
    return drug.item
end

QBCore.Functions.CreateCallback('qb-drugs:server:cornerselling:getAvailableDrugs', function(source, cb)
    cb(getAvailableDrugs(source))
end)

RegisterNetEvent('qb-drugs:server:giveStealItems', function(drugType, amount)
    local src = source
    local Player = exports['qb-core']:GetPlayer(src)
    if not Player or not StolenDrugs[src] then return end
    for k, v in pairs(StolenDrugs[src]) do
        if drugType == v.item and amount == v.amount then
            table.remove(StolenDrugs[src], k)
            exports['qb-inventory']:AddItem(src, drugType, amount, false, false, 'qb-drugs:server:giveStealItems')
            break
        end
    end
end)

RegisterNetEvent('qb-drugs:server:sellCornerDrugs', function(drugType, amount, price)
    local src = source
    local Player = exports['qb-core']:GetPlayer(src)
    local availableDrugs = getAvailableDrugs(src)
    if not availableDrugs or not Player then return end
    local item = getOfferedDrug(availableDrugs, drugType, amount)
    if not item or math.type(price) ~= 'integer' or price < 1 or price > Config.DrugsPrice[item].max * amount then return end
    if exports['qb-inventory']:RemoveItem(src, item, amount, false, 'qb-drugs:server:sellCornerDrugs') then
        TriggerClientEvent('QBCore:Notify', src, Lang:t('success.offer_accepted'), 'success')
        Player.AddMoney('cash', price, 'qb-drugs:server:sellCornerDrugs')
        TriggerClientEvent('qb-inventory:client:ItemBox', src, sharedItems[item], 'remove')
        TriggerClientEvent('qb-drugs:client:refreshAvailableDrugs', src, getAvailableDrugs(src))
    else
        TriggerClientEvent('qb-drugs:client:cornerselling', src)
    end
end)

RegisterNetEvent('qb-drugs:server:robCornerDrugs', function(drugType, amount)
    local src = source
    local Player = exports['qb-core']:GetPlayer(src)
    local availableDrugs = getAvailableDrugs(src)
    if not availableDrugs or not Player then return end
    local item = getOfferedDrug(availableDrugs, drugType, amount)
    if not item or not exports['qb-inventory']:RemoveItem(src, item, amount, false, 'qb-drugs:server:robCornerDrugs') then return end
    StolenDrugs[src] = StolenDrugs[src] or {}
    table.insert(StolenDrugs[src], { item = item, amount = amount })
    TriggerClientEvent('qb-inventory:client:ItemBox', src, sharedItems[item], 'remove')
    TriggerClientEvent('qb-drugs:client:refreshAvailableDrugs', src, getAvailableDrugs(src))
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(src)
    StolenDrugs[src] = nil
end)
