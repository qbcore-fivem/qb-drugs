QBCore = exports['qb-core']:GetCoreObject({ 'Functions', 'Commands' })
sharedItems = exports['qb-core']:GetShared('Items')
local Deliveries = {}
local MaxDeliveryAmount = 3
local DeliveryTimeLimit = 310

-- Functions
local function isNearCoords(src, coords)
    return #(GetEntityCoords(GetPlayerPed(src)) - vector3(coords.x, coords.y, coords.z)) <= 5.0
end

local function isDeliveryLocation(coords)
    if type(coords) ~= 'vector3' then return false end
    for _, location in pairs(Config.DeliveryLocations) do
        if #(coords - location.coords) < 1.0 then return true end
    end
    return false
end

exports('GetDealers', function()
    return Config.Dealers
end)

-- Callbacks
QBCore.Functions.CreateCallback('qb-drugs:server:RequestConfig', function(_, cb)
    cb(Config.Dealers)
end)

-- Events
RegisterNetEvent('qb-drugs:server:updateDealerItems', function(itemData, amount, dealer)
    local src = source
    local Player = exports['qb-core']:GetPlayer(src)
    if not Player or type(itemData) ~= 'table' or math.type(amount) ~= 'integer' or amount < 1 then return end
    local dealerData = Config.Dealers[dealer]
    local product = dealerData and dealerData.products[itemData.slot]
    if not product or not isNearCoords(src, dealerData.coords) then return end
    if product.amount - 1 >= 0 then
        product.amount = product.amount - amount
        TriggerClientEvent('qb-drugs:client:setDealerItems', -1, itemData, amount, dealer)
    elseif exports['qb-inventory']:RemoveItem(src, product.name, amount, false, 'qb-drugs:server:updateDealerItems') then
        Player.AddMoney('cash', amount * product.price, 'qb-drugs:server:updateDealerItems')
        TriggerClientEvent('QBCore:Notify', src, Lang:t('error.item_unavailable'), 'error')
    end
end)

RegisterNetEvent('qb-drugs:server:giveDeliveryItems', function(deliveryData)
    local src = source
    local Player = exports['qb-core']:GetPlayer(src)
    if not Player or type(deliveryData) ~= 'table' then return end
    if Deliveries[src] then return TriggerClientEvent('QBCore:Notify', src, Lang:t('error.pending_delivery'), 'error') end
    local amount = deliveryData.amount
    if math.type(amount) ~= 'integer' or amount < 1 or amount > MaxDeliveryAmount then return end
    local itemData = Config.DeliveryItems[deliveryData.item]
    if not itemData or Player.GetRep('dealer') < itemData.minrep then return end
    local dealerData = Config.Dealers[deliveryData.dealer]
    if not dealerData or not isNearCoords(src, dealerData.coords) or not isDeliveryLocation(deliveryData.coords) then return end
    Deliveries[src] = { coords = deliveryData.coords, amount = amount, dealer = deliveryData.dealer, itemData = itemData }
    exports['qb-inventory']:AddItem(src, itemData.item, amount, false, false, 'qb-drugs:server:giveDeliveryItems')
    TriggerClientEvent('qb-inventory:client:ItemBox', src, sharedItems[itemData.item], 'add')
end)

RegisterNetEvent('qb-drugs:server:startDelivery', function()
    local delivery = Deliveries[source]
    if not delivery or delivery.startedAt then return end
    delivery.startedAt = os.time()
end)

RegisterNetEvent('qb-drugs:server:successDelivery', function()
    local src = source
    local Player = exports['qb-core']:GetPlayer(src)
    local deliveryData = Deliveries[src]
    if not Player or not deliveryData or not deliveryData.startedAt or not isNearCoords(src, deliveryData.coords) then return end
    Deliveries[src] = nil
    local item = deliveryData.itemData.item
    local itemAmount = deliveryData.amount
    local payout = deliveryData.itemData.payout * itemAmount
    local inTime = os.time() - deliveryData.startedAt <= DeliveryTimeLimit
    local copsOnline = QBCore.Functions.GetDutyCount('police')
    local invItem = Player.GetItemByName(item)
    if inTime then
        if invItem and invItem.amount >= itemAmount then -- on time correct amount
            if not exports['qb-inventory']:RemoveItem(src, item, itemAmount, false, 'qb-drugs:server:successDelivery') then return end
            if copsOnline > 0 then
                local copModifier = copsOnline * Config.PoliceDeliveryModifier
                if Config.UseMarkedBills then
                    local info = { worth = math.floor(payout * copModifier) }
                    exports['qb-inventory']:AddItem(src, 'markedbills', 1, false, info, 'qb-drugs:server:successDelivery')
                else
                    Player.AddMoney('cash', math.floor(payout * copModifier), 'qb-drugs:server:successDelivery')
                end
            else
                if Config.UseMarkedBills then
                    local info = { worth = payout }
                    exports['qb-inventory']:AddItem(src, 'markedbills', 1, false, info, 'qb-drugs:server:successDelivery')
                else
                    Player.AddMoney('cash', payout, 'qb-drugs:server:successDelivery')
                end
            end
            TriggerClientEvent('qb-inventory:client:ItemBox', src, sharedItems[item], 'remove')
            TriggerClientEvent('QBCore:Notify', src, Lang:t('success.order_delivered'), 'success')
            SetTimeout(math.random(5000, 10000), function()
                TriggerClientEvent('qb-drugs:client:sendDeliveryMail', src, 'perfect', deliveryData)
                Player.AddRep('dealer', Config.DeliveryRepGain)
            end)
        else
            TriggerClientEvent('QBCore:Notify', src, Lang:t('error.order_not_right'), 'error') -- on time incorrect amount
            if invItem and exports['qb-inventory']:RemoveItem(src, item, invItem.amount, false, 'qb-drugs:server:successDelivery') then
                local modifiedPayout = deliveryData.itemData.payout * invItem.amount
                TriggerClientEvent('qb-inventory:client:ItemBox', src, sharedItems[item], 'remove')
                Player.AddMoney('cash', math.floor(modifiedPayout / Config.WrongAmountFee), 'qb-drugs:server:successDelivery')
            end
            SetTimeout(math.random(5000, 10000), function()
                TriggerClientEvent('qb-drugs:client:sendDeliveryMail', src, 'bad', deliveryData)
                Player.RemoveRep('dealer', Config.DeliveryRepLoss)
            end)
        end
    else
        if invItem and invItem.amount >= itemAmount then -- late correct amount
            TriggerClientEvent('QBCore:Notify', src, Lang:t('error.too_late'), 'error')
            if not exports['qb-inventory']:RemoveItem(src, item, itemAmount, false, 'qb-drugs:server:successDelivery') then return end
            Player.AddMoney('cash', math.floor(payout / Config.OverdueDeliveryFee), 'qb-drugs:server:successDelivery')
            TriggerClientEvent('qb-inventory:client:ItemBox', src, sharedItems[item], 'remove')
            SetTimeout(math.random(5000, 10000), function()
                TriggerClientEvent('qb-drugs:client:sendDeliveryMail', src, 'late', deliveryData)
                Player.RemoveRep('dealer', Config.DeliveryRepLoss)
            end)
        else
            if invItem and exports['qb-inventory']:RemoveItem(src, item, invItem.amount, false, 'qb-drugs:server:successDelivery') then -- late incorrect amount
                local modifiedPayout = deliveryData.itemData.payout * invItem.amount
                TriggerClientEvent('QBCore:Notify', src, Lang:t('error.too_late'), 'error')
                Player.AddMoney('cash', math.floor(modifiedPayout / Config.OverdueDeliveryFee), 'qb-drugs:server:successDelivery')
                TriggerClientEvent('qb-inventory:client:ItemBox', src, sharedItems[item], 'remove')
                SetTimeout(math.random(5000, 10000), function()
                    TriggerClientEvent('qb-drugs:client:sendDeliveryMail', src, 'late', deliveryData)
                    Player.RemoveRep('dealer', Config.DeliveryRepLoss)
                end)
            end
        end
    end
end)

RegisterNetEvent('qb-drugs:server:dealerShop', function(currentDealer)
    local src = source
    local Player = exports['qb-core']:GetPlayer(src)
    if not Player then return end
    local playerPed = GetPlayerPed(src)
    local playerCoords = GetEntityCoords(playerPed)
    local dealerData = Config.Dealers[currentDealer]
    if not dealerData then return end
    local dist = #(playerCoords - vector3(dealerData.coords.x, dealerData.coords.y, dealerData.coords.z))
    if dist > 5.0 then return end
    local curRep = Player.GetRep('dealer')
    local repItems = {}
    for k in pairs(dealerData.products) do
        if curRep >= dealerData['products'][k].minrep then
            repItems[#repItems + 1] = dealerData['products'][k]
        end
    end
    exports['qb-inventory']:CreateShop({
        name = dealerData.name,
        label = dealerData.name,
        slots = #repItems,
        coords = dealerData.coords,
        items = repItems,
    })
    exports['qb-inventory']:OpenShop(src, dealerData.name)
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(src)
    Deliveries[src] = nil
end)

-- Commands

QBCore.Commands.Add('newdealer', Lang:t('info.newdealer_command_desc'), { {
    name = Lang:t('info.newdealer_command_help1_name'),
    help = Lang:t('info.newdealer_command_help1_help')
}, {
    name = Lang:t('info.newdealer_command_help2_name'),
    help = Lang:t('info.newdealer_command_help2_help')
}, {
    name = Lang:t('info.newdealer_command_help3_name'),
    help = Lang:t('info.newdealer_command_help3_help')
} }, true, function(source, args)
    local ped = GetPlayerPed(source)
    local coords = GetEntityCoords(ped)
    local Player = exports['qb-core']:GetPlayer(source)
    if not Player then return end
    local dealerName = args[1]
    local minTime = tonumber(args[2])
    local maxTime = tonumber(args[3])
    local time = json.encode({ min = minTime, max = maxTime })
    local pos = json.encode({ x = coords.x, y = coords.y, z = coords.z })
    local result = MySQL.scalar.await('SELECT name FROM dealers WHERE name = ?', { dealerName })
    if result then return TriggerClientEvent('QBCore:Notify', source, Lang:t('error.dealer_already_exists'), 'error') end
    MySQL.insert('INSERT INTO dealers (name, coords, time, createdby) VALUES (?, ?, ?, ?)', { dealerName, pos, time, Player.PlayerData.citizenid }, function()
        Config.Dealers[dealerName] = {
            ['name'] = dealerName,
            ['coords'] = {
                ['x'] = coords.x,
                ['y'] = coords.y,
                ['z'] = coords.z
            },
            ['time'] = {
                ['min'] = minTime,
                ['max'] = maxTime
            },
            ['products'] = Config.Products
        }
        TriggerClientEvent('qb-drugs:client:RefreshDealers', -1, Config.Dealers)
    end)
end, 'admin')

QBCore.Commands.Add('deletedealer', Lang:t('info.deletedealer_command_desc'), { {
    name = Lang:t('info.deletedealer_command_help1_name'),
    help = Lang:t('info.deletedealer_command_help1_help')
} }, true, function(source, args)
    local dealerName = args[1]
    local result = MySQL.scalar.await('SELECT * FROM dealers WHERE name = ?', { dealerName })
    if result then
        MySQL.query('DELETE FROM dealers WHERE name = ?', { dealerName })
        Config.Dealers[dealerName] = nil
        TriggerClientEvent('qb-drugs:client:RefreshDealers', -1, Config.Dealers)
        TriggerClientEvent('QBCore:Notify', source, Lang:t('success.dealer_deleted', { dealerName = dealerName }), 'success')
    else
        TriggerClientEvent('QBCore:Notify', source, Lang:t('error.dealer_not_exists_command', { dealerName = dealerName }), 'error')
    end
end, 'admin')

QBCore.Commands.Add('dealers', Lang:t('info.dealers_command_desc'), {}, false, function(source, _)
    local DealersText = ''
    if Config.Dealers ~= nil and next(Config.Dealers) ~= nil then
        for _, v in pairs(Config.Dealers) do
            DealersText = DealersText .. Lang:t('info.list_dealers_name_prefix') .. v['name'] .. '<br>'
        end
        TriggerClientEvent('chat:addMessage', source, {
            template = '<div class="chat-message advert"><div class="chat-message-body"><strong>' .. Lang:t('info.list_dealers_title') .. '</strong><br><br> ' .. DealersText .. '</div></div>',
            args = {}
        })
    else
        TriggerClientEvent('QBCore:Notify', source, Lang:t('error.no_dealers'), 'error')
    end
end, 'admin')

QBCore.Commands.Add('dealergoto', Lang:t('info.dealergoto_command_desc'), { {
    name = Lang:t('info.dealergoto_command_help1_name'),
    help = Lang:t('info.dealergoto_command_help1_help')
} }, true, function(source, args)
    local DealerName = tostring(args[1])
    if Config.Dealers[DealerName] then
        local ped = GetPlayerPed(source)
        SetEntityCoords(ped, Config.Dealers[DealerName]['coords']['x'], Config.Dealers[DealerName]['coords']['y'], Config.Dealers[DealerName]['coords']['z'])
        TriggerClientEvent('QBCore:Notify', source, Lang:t('success.teleported_to_dealer', { dealerName = DealerName }), 'success')
    else
        TriggerClientEvent('QBCore:Notify', source, Lang:t('error.dealer_not_exists'), 'error')
    end
end, 'admin')

CreateThread(function()
    Wait(500)
    local dealers = MySQL.query.await('SELECT * FROM dealers', {})
    if dealers[1] then
        for _, v in pairs(dealers) do
            local coords = json.decode(v.coords)
            local time = json.decode(v.time)

            Config.Dealers[v.name] = {
                ['name'] = v.name,
                ['coords'] = {
                    ['x'] = coords.x,
                    ['y'] = coords.y,
                    ['z'] = coords.z
                },
                ['time'] = {
                    ['min'] = time.min,
                    ['max'] = time.max
                },
                ['products'] = Config.Products
            }
        end
    end
    TriggerClientEvent('qb-drugs:client:RefreshDealers', -1, Config.Dealers)
end)
