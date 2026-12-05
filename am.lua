local Cfg = getgenv().AdoptMeTradeBotConfig or getgenv().Config
if not Cfg or type(Cfg) ~= "table" then return end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer

local LegacyLoad = require(ReplicatedStorage.new.modules.LegacyLoad)
local ClientData = LegacyLoad("ClientData")
local ItemDB = require(ReplicatedStorage.ClientDB.ItemDB)
local TradeHubNet = require(ReplicatedStorage.new.modules.TradeHub.TradeHubNet)
local TradeHubHelper = require(ReplicatedStorage.new.modules.TradeHub.TradeHubHelperClient)

local httpRequest = (syn and syn.request or http_request or request or (http and http.request))

local function notify(title, text)
    pcall(function()
        local UIManager = LegacyLoad("UIManager")
        if UIManager and UIManager.apps and UIManager.apps.ToastApp then
            UIManager.apps.ToastApp:show_toast({
                title = title or "Trade Bot",
                text = text or "",
                length = 4
            })
        end
    end)
    print(string.format("[%s] %s", title, text))
end

local function sendDiscordWebhook(embed)
    local webhookUrl = Cfg.Webhook or Cfg.DiscordWebhook
    if not webhookUrl or webhookUrl == "" or type(webhookUrl) ~= "string" then return end
    if not httpRequest then return end

    pcall(function()
        local payload = {
            username = "Trade Hub Automator",
            avatar_url = "https://tr.rbxcdn.com/f04c0850027f31526484379ba92a95c4/150/150/Image/Webp",
            embeds = { embed }
        }
        httpRequest({
            Url = webhookUrl,
            Method = "POST",
            Headers = {
                ["Content-Type"] = "application/json"
            },
            Body = HttpService:JSONEncode(payload)
        })
    end)
end

local function getItemDisplayName(kind, props)
    props = props or {}
    local name = kind
    for cat, tbl in pairs(ItemDB) do
        if type(tbl) == "table" and tbl[kind] and tbl[kind].name then
            name = tbl[kind].name
            break
        end
    end
    if kind == "trade_hub_open_offer" then
        return "Bebas (Open Offer)"
    end
    local tags = {}
    if props.mega_neon then table.insert(tags, "Mega Neon")
    elseif props.neon then table.insert(tags, "Neon") end
    if props.fly and props.ride then table.insert(tags, "FR")
    elseif props.fly then table.insert(tags, "Fly")
    elseif props.ride then table.insert(tags, "Ride") end
    
    if #tags > 0 then
        return string.format("%s (%s)", name, table.concat(tags, " "))
    end
    return name
end

local function notifyDiscordTradeSuccess(listerItems, responderItems, mySession)
    local youList = {}
    for _, it in ipairs(listerItems or {}) do
        table.insert(youList, getItemDisplayName(it.kind or it.id, it.properties))
    end
    local themList = {}
    for _, it in ipairs(responderItems or {}) do
        table.insert(themList, getItemDisplayName(it.kind or it.id, it.properties))
    end

    local embed = {
        title = "Barter Berhasil Diterima!",
        description = string.format("Akun **%s** berhasil menyelesaikan transaksi di Trade Hub.", LocalPlayer.Name),
        color = 65416,
        fields = {
            {
                name = "Item Kamu (YOU):",
                value = #youList > 0 and table.concat(youList, "\n") or "-",
                inline = true
            },
            {
                name = "Item Diterima (THEM):",
                value = #themList > 0 and table.concat(themList, "\n") or "-",
                inline = true
            }
        },
        footer = {
            text = "Adopt Me Trade Hub Automator | Sesi #" .. tostring(mySession)
        },
        timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ")
    }
    sendDiscordWebhook(embed)
end

local function notifyDiscordListingPosted(uniques, responderDemands)
    local data = ClientData.get_data()[LocalPlayer.Name]
    local inventory = data and data.inventory or {}
    local youList = {}
    for _, uid in ipairs(uniques) do
        for cat, items in pairs(inventory) do
            if items[uid] then
                local it = items[uid]
                table.insert(youList, getItemDisplayName(it.id, it.properties))
                break
            end
        end
    end
    local themList = {}
    for _, it in ipairs(responderDemands) do
        table.insert(themList, getItemDisplayName(it.kind, it.properties))
    end

    local embed = {
        title = "Listing Baru Terpasang!",
        description = string.format("Akun **%s** memasang postingan baru di Trade Hub.", LocalPlayer.Name),
        color = 41727,
        fields = {
            {
                name = "Item Dijual (YOU):",
                value = #youList > 0 and table.concat(youList, "\n") or "-",
                inline = true
            },
            {
                name = "Permintaan (THEM):",
                value = #themList > 0 and table.concat(themList, "\n") or "-",
                inline = true
            }
        },
        footer = { text = "Adopt Me Trade Hub Automator" },
        timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ")
    }
    sendDiscordWebhook(embed)
end

local function notifyDiscordListingRemoved(listerItems, reason)
    local youList = {}
    for _, it in ipairs(listerItems or {}) do
        table.insert(youList, getItemDisplayName(it.kind or it.id, it.properties))
    end
    local embed = {
        title = "Listing Dicabut Otomatis",
        description = string.format("Listing akun **%s** dicabut: %s", LocalPlayer.Name, reason or "Tidak sesuai konfigurasi aktif"),
        color = 16746496,
        fields = {
            {
                name = "Item yang Dicabut:",
                value = #youList > 0 and table.concat(youList, "\n") or "-",
                inline = false
            }
        },
        footer = { text = "Adopt Me Trade Hub Automator" },
        timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ")
    }
    sendDiscordWebhook(embed)
end

local function matchesCriteria(props, targetVersion, targetPotion)
    props = props or {}
    local isMega = props.mega_neon == true
    local isNeon = (not isMega) and (props.neon == true)
    local isRide = props.ride == true
    local isFly = props.fly == true

    local v = (targetVersion or "Regular"):lower()
    local p = (targetPotion or "None"):lower()

    local vOk = false
    if v == "any" then vOk = true
    elseif v == "mega" and isMega then vOk = true
    elseif v == "neon" and isNeon then vOk = true
    elseif v == "regular" and (not isMega and not isNeon) then vOk = true end

    local pOk = false
    if p == "any" then pOk = true
    elseif p == "none" and (not isRide and not isFly) then pOk = true
    elseif p == "ride" and (isRide and not isFly) then pOk = true
    elseif p == "fly" and (isFly and not isRide) then pOk = true
    elseif (p == "fr" or p == "flyride") and (isRide and isFly) then pOk = true end

    return vOk and pOk
end

local lastWhy = ""
local function kindName(kind)
    for _, tbl in pairs(ItemDB) do
        if type(tbl) == "table" and tbl[kind] and tbl[kind].name then
            return tostring(tbl[kind].name):lower()
        end
    end
    return tostring(kind):lower()
end

local lastDbg = {}
local function dbgThrottle(key, msg, secs)
    if tick() - (lastDbg[key] or 0) > (secs or 20) then
        lastDbg[key] = tick()
        print("[TradeBot] " .. msg)
    end
end

local function normalizeItemEntry(entry)
    if not entry or type(entry) ~= "table" then return nil end
    local name = entry.Name or entry.ItemName or entry.name or entry.item_name or entry.kind or entry.id
    if not name then return nil end
    local amt = tonumber(entry.Amount or entry.amount or entry.count or entry.Count) or 1
    return {
        Name = tostring(name),
        Amount = math.max(1, math.floor(amt)),
        Potion = entry.Potion or entry.potion or "Any",
        Version = entry.Version or entry.version or "Any"
    }
end

local function expandRuleList(rulePart)
    local list = {}
    if not rulePart or type(rulePart) ~= "table" then return list end

    local singleName = rulePart.Name or rulePart.ItemName or rulePart.name or rulePart.item_name or rulePart.kind or rulePart.id
    if singleName then
        local norm = normalizeItemEntry(rulePart)
        if norm then
            for _ = 1, norm.Amount do
                table.insert(list, {
                    Name = norm.Name,
                    Amount = 1,
                    Potion = norm.Potion,
                    Version = norm.Version
                })
            end
        end
    elseif #rulePart > 0 then
        for _, it in ipairs(rulePart) do
            local norm = normalizeItemEntry(it)
            if norm then
                for _ = 1, norm.Amount do
                    table.insert(list, {
                        Name = norm.Name,
                        Amount = 1,
                        Potion = norm.Potion,
                        Version = norm.Version
                    })
                end
            end
        end
    end

    while #list > 18 do
        table.remove(list)
    end

    return list
end

local function findMultipleItemsInBag(rule)
    local reqList = expandRuleList(rule)
    if #reqList == 0 then return nil end

    local data = ClientData.get_data()[LocalPlayer.Name]
    local inventory = data and data.inventory or {}

    local alreadyListed = {}
    local escrowed = TradeHubHelper.get_escrowed_items() or {}
    if type(escrowed) == "table" then
        for k, v in pairs(escrowed) do
            if type(v) == "string" then alreadyListed[v] = true
            elseif type(v) == "table" and (v.unique_id or v.id) then alreadyListed[v.unique_id or v.id] = true
            elseif type(k) == "string" then alreadyListed[k] = true end
        end
    end
    local myListings = TradeHubHelper.get_my_listings() or {}
    for _, lData in pairs(myListings) do
        local items = lData.lister_items or lData.items or {}
        for _, it in ipairs(items) do
            local uid = type(it) == "table" and (it.unique_id or it.id or it.item_unique_id) or it
            if uid then alreadyListed[uid] = true end
        end
    end

    local usedUniques = {}
    local resultUniques = {}

    for _, req in ipairs(reqList) do
        local targetName = req.Name:lower():gsub("^%s+", ""):gsub("%s+$", "")
        local found = false

        local categories = { "pets", "toys", "food", "transport" }
        for _, cat in ipairs(categories) do
            for uId, it in pairs(inventory[cat] or {}) do
                if not alreadyListed[uId] and not usedUniques[uId] then
                    local db = ItemDB[cat] and ItemDB[cat][it.id]
                    local petName = (db and db.name or it.id):lower()

                    if petName == targetName then
                        if matchesCriteria(it.properties, req.Version, req.Potion) then
                            usedUniques[uId] = true
                            table.insert(resultUniques, uId)
                            found = true
                            break
                        end
                    end
                end
            end
            if found then break end
        end

        if not found then
            dbgThrottle("bag" .. req.Name, string.format("Stok bebas tidak cukup untuk '%s' (butuh total %d item YOU; item yang sedang terpasang di listing tidak dihitung).", req.Name, #reqList), 30)
            return nil
        end
    end

    return resultUniques
end

local function resolveSingleDemand(ruleItem)
    local targetName = ruleItem.Name:lower():gsub("^%s+", ""):gsub("%s+$", "")
    if targetName == "open offer" or targetName == "bebas" or targetName == "trade_hub_open_offer" or targetName == "offer" or targetName == "any" or targetName == "adds" then
        return { kind = "trade_hub_open_offer", properties = {} }
    end

    local foundId = nil
    for cat, tbl in pairs(ItemDB) do
        if type(tbl) == "table" then
            for id, entry in pairs(tbl) do
                if entry.name and entry.name:lower() == targetName then
                    foundId = id
                    break
                end
            end
        end
        if foundId then break end
    end

    if not foundId then foundId = targetName:gsub(" ", "_") end

    local v = (ruleItem.Version or "Regular"):lower()
    local p = (ruleItem.Potion or "Any"):lower()
    local props = {}
    if v == "mega" then
        props.mega_neon = true
        props.neon = true
    elseif v == "neon" then
        props.neon = true
    end

    if p == "ride" or p == "fr" or p == "flyride" then props.ride = true end
    if p == "fly" or p == "fr" or p == "flyride" then props.fly = true end

    return { kind = foundId, properties = props }
end

local function resolveDemandList(rule)
    local reqList = expandRuleList(rule)
    local items = {}
    for _, it in ipairs(reqList) do
        local targetName = it.Name:lower():gsub("^%s+", ""):gsub("%s+$", "")
        if targetName ~= "offer" and targetName ~= "adds" and targetName ~= "any" then
            table.insert(items, resolveSingleDemand(it))
        end
    end
    if #items == 0 then
        table.insert(items, { kind = "trade_hub_open_offer", properties = {} })
    end
    return items
end

local function checkOfferMatches(counterItems, rule)
    if not counterItems or #counterItems == 0 then return false end

    local reqList = expandRuleList(rule)
    if #reqList == 0 then return false end

    local specificItems = {}
    local wildcardCount = 0

    for _, req in ipairs(reqList) do
        local targetName = req.Name:lower():gsub("^%s+", ""):gsub("%s+$", "")
        if targetName == "open offer" or targetName == "bebas" or targetName == "trade_hub_open_offer" then
            -- Open Offer bersifat opsional: tidak wajib ada item tambahan
        elseif targetName == "offer" or targetName == "wildcard" or targetName == "adds" or targetName == "any" then
            wildcardCount = wildcardCount + 1
        else
            table.insert(specificItems, req)
        end
    end

    local usedCounterIdx = {}
    for _, req in ipairs(specificItems) do
        local targetName = req.Name:lower():gsub("^%s+", ""):gsub("%s+$", "")
        local matchedThis = false
        for idx, it in ipairs(counterItems) do
            if not usedCounterIdx[idx] then
                local itKind = it.kind or it.id
                local db = ItemDB.pets and ItemDB.pets[itKind] or ItemDB.toys and ItemDB.toys[itKind] or ItemDB.food and ItemDB.food[itKind]
                local name = (db and db.name or itKind):lower()

                if name == targetName then
                    if matchesCriteria(it.properties, req.Version, req.Potion) then
                        usedCounterIdx[idx] = true
                        matchedThis = true
                        break
                    end
                end
            end
        end
        if not matchedThis then
            return false
        end
    end

    local remainingUnused = 0
    for idx = 1, #counterItems do
        if not usedCounterIdx[idx] then
            remainingUnused = remainingUnused + 1
        end
    end

    if remainingUnused < wildcardCount then
        return false
    end

    return true
end

local function doesListingMatchRule(lData, rule)
    if not lData or not rule or not rule.YOU or not rule.THEM then return false end
    local lister = lData.lister_items or lData.items or {}
    local responder = lData.responder_items or {}

    local youList = expandRuleList(rule.YOU)
    if #lister ~= #youList then lastWhy = string.format("jumlah item YOU beda (listing %d, config %d)", #lister, #youList) return false end

    local usedLister = {}
    for _, req in ipairs(youList) do
        local reqName = req.Name:lower():gsub("^%s+", ""):gsub("%s+$", "")
        local found = false
        for idx, it in ipairs(lister) do
            if not usedLister[idx] then
                local itKind = it.kind or it.id
                local db = (it.category and ItemDB[it.category] and ItemDB[it.category][itKind])
                if not db then
                    for cat, tbl in pairs(ItemDB) do
                        if type(tbl) == "table" and tbl[itKind] then
                            db = tbl[itKind]
                            break
                        end
                    end
                end
                local itName = (db and db.name or itKind):lower()

                if itName == reqName then
                    if matchesCriteria(it.properties, req.Version, req.Potion) then
                        usedLister[idx] = true
                        found = true
                        break
                    end
                end
            end
        end
        if not found then lastWhy = "item YOU tidak cocok: " .. reqName return false end
    end

    local resolvedDemand = resolveDemandList(rule.THEM)
    if #responder ~= #resolvedDemand then lastWhy = string.format("jumlah item THEM beda (listing %d, config %d)", #responder, #resolvedDemand) return false end

    local usedResp = {}
    for _, dem in ipairs(resolvedDemand) do
        local foundDem = false
        for idx, resp in ipairs(responder) do
            if not usedResp[idx] then
                local respKind = resp and (resp.kind or resp.id)
                if respKind and (respKind == dem.kind or kindName(respKind) == kindName(dem.kind)) then
                    usedResp[idx] = true
                    foundDem = true
                    break
                end
            end
        end
        if not foundDem then lastWhy = "item THEM tidak cocok: " .. tostring(dem.kind) return false end
    end

    return true
end

local function getActiveRules()
    local rules = {}
    if Cfg.Slots and type(Cfg.Slots) == "table" and #Cfg.Slots > 0 then
        for i = 1, math.min(#Cfg.Slots, 3) do
            local s = Cfg.Slots[i]
            if s and (s.YOU or s.Give) and (s.THEM or s.Demand) then
                table.insert(rules, {
                    slot = i,
                    YOU = s.YOU or s.Give,
                    THEM = s.THEM or s.Demand
                })
            end
        end
    else
        local singleYou = Cfg.YOU or Cfg.Give
        local singleThem = Cfg.THEM or Cfg.Demand
        if singleYou and singleThem then
            for i = 1, 3 do
                table.insert(rules, {
                    slot = i,
                    YOU = singleYou,
                    THEM = singleThem
                })
            end
        end
    end
    return rules
end

local mySession = (getgenv().AdoptMeTradeBotSession or 0) + 1
getgenv().AdoptMeTradeBotSession = mySession

task.spawn(function()
    notify("Trade Bot", string.format("Engine aktif! Memulai sesi #%d...", mySession))
    print(string.format("[TradeBot] Sesi #%d aktif. Membaca konfigurasi...", mySession))
    local lastRefresh = 0
    local lastPostAt = 0
    local shouldAutoAccept = (Cfg.AutoAccept ~= false)

    while getgenv().AdoptMeTradeBotSession == mySession do
        task.wait(2)
        if getgenv().AdoptMeTradeBotSession ~= mySession then break end

        if tick() - lastRefresh > 30 then
            lastRefresh = tick()
            pcall(function() TradeHubHelper.refresh_async() end)
        end

        local activeRules = getActiveRules()
        if #activeRules == 0 then break end

        local myListings = TradeHubHelper.get_my_listings() or {}
        local activeCount = 0
        for _ in pairs(myListings) do activeCount = activeCount + 1 end

        -- Pasangkan listing aktif dengan active rules (1-to-1 matching)
        local matchedListings = {}
        local ruleSatisfied = {}

        for rIdx, r in ipairs(activeRules) do
            ruleSatisfied[rIdx] = false
            for lId, lData in pairs(myListings) do
                if not matchedListings[lId] and doesListingMatchRule(lData, r) then
                    matchedListings[lId] = true
                    ruleSatisfied[rIdx] = true
                    break
                end
            end
        end

        -- 1. Auto Remove: Cabut listing lama jika tidak cocok dengan active rules
        local removedAny = false
        for lId, lData in pairs(myListings) do
            if not matchedListings[lId] then
                doesListingMatchRule(lData, activeRules[1])
                print("[TradeBot] Mencabut listing, alasan: " .. tostring(lastWhy))
                notify("Auto Remove", "Mencabut listing yang tidak cocok dengan config...")
                local delOk = pcall(function()
                    if TradeHubHelper.delete_listing_async then
                        TradeHubHelper.delete_listing_async(lId)
                    else
                        TradeHubNet.delete_listing_async:invoke_server_async({ listing_id = lId })
                    end
                end)
                if delOk then
                    -- (notif Discord listing dicabut dimatikan)
                    removedAny = true
                    task.wait(4)
                    pcall(function() TradeHubHelper.refresh_async() end)
                    break
                end
            end
        end

        if removedAny then
            -- Lewati siklus ini untuk memperbarui listing di loop berikutnya
            continue
        end

        if getgenv().AdoptMeTradeBotSession ~= mySession then break end

        -- 2. Auto Accept Tawaran Masuk
        if shouldAutoAccept then
            for lId, lData in pairs(myListings) do
                local matchedThemRule = nil
                for _, r in ipairs(activeRules) do
                    if doesListingMatchRule(lData, r) then
                        matchedThemRule = r.THEM
                        break
                    end
                end
                if not matchedThemRule and #activeRules > 0 then
                    matchedThemRule = activeRules[1].THEM
                end

                local counters = lData.counters
                if counters and type(counters) == "table" and matchedThemRule then
                    for cId, cData in pairs(counters) do
                        local offered = cData.responder_items or cData.items or {}
                        local isMatch = checkOfferMatches(offered, matchedThemRule)
                        do
                            local parts = {}
                            for _, o in ipairs(offered) do
                                local p = o.properties or {}
                                table.insert(parts, string.format("%s[neon=%s mega=%s fly=%s ride=%s]",
                                    tostring(o.kind or o.id), tostring(p.neon), tostring(p.mega_neon), tostring(p.fly), tostring(p.ride)))
                            end
                            dbgThrottle("ctr" .. tostring(cId), "Tawaran masuk: " .. table.concat(parts, ", ") .. " -> cocok=" .. tostring(isMatch), 15)
                        end
                        if isMatch then
                            notify("Match!", "Tawaran cocok! Menerima barter otomatis...")
                            local ok, accRes = pcall(function()
                                return TradeHubNet.accept_counter_async:invoke_server_async({
                                    listing_id = lId,
                                    counter_id = cId
                                })
                            end)
                            print("[TradeBot] Hasil accept:", ok, tostring(accRes))
                            if not ok then warn("[TradeBot] Gagal accept:", tostring(accRes)) end
                            if ok then
                                notify("Sukses!", "Barter berhasil diterima!")
                                notifyDiscordTradeSuccess(lData.lister_items, offered, mySession)
                                task.wait(3)
                                pcall(function() TradeHubHelper.refresh_async() end)
                                break
                            end
                        end
                    end
                end
            end
        end

        if getgenv().AdoptMeTradeBotSession ~= mySession then break end

        -- 3. Auto Create Listing per Slot
        if activeCount < 3 and tick() - lastPostAt > 6 then
            for rIdx, r in ipairs(activeRules) do
                if not ruleSatisfied[rIdx] and activeCount < 3 then
                    local uniques = findMultipleItemsInBag(r.YOU)
                    if uniques and #uniques > 0 then
                        local responderItems = resolveDemandList(r.THEM)
                        notify("Pasang Listing", string.format("Memasang Slot %d ke Trade Hub...", r.slot or rIdx))

                        local ok, res = pcall(function()
                            return TradeHubNet.post_listing_async:invoke_server_async({
                                lister_items_uniques = uniques,
                                responder_items = responderItems,
                                auto_accept = false
                            })
                        end)

                        if ok then
                            notify("Berhasil!", string.format("Slot %d terpasang di Trade Hub.", r.slot or rIdx))
                            -- (notif Discord listing terpasang dimatikan)
                            activeCount = activeCount + 1
                            lastPostAt = tick()
                            task.wait(5)
                            pcall(function() TradeHubHelper.refresh_async() end)
                            break
                        else
                            local errStr = tostring(res)
                            warn("[TradeBot] Gagal post listing:", errStr)
                            if errStr:find("RateLimited") or errStr:find("rate limit") then
                                notify("Rate Limit", "Server sibuk. Cooldown 8 detik...")
                                task.wait(8)
                            else
                                task.wait(5)
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    print(string.format("[TradeBot] Sesi #%d dihentikan secara bersih.", mySession))
end)
