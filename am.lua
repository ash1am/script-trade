local Cfg = getgenv().AdoptMeTradeBotConfig or getgenv().Config
if not Cfg or type(Cfg) ~= "table" then return end

-- Simpan log terakhir supaya bisa dilihat dari web
local RemoteLog = {}
local _rawPrint, _rawWarn = print, warn
local function pushLog(prefix, ...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    table.insert(RemoteLog, os.date("%H:%M:%S") .. " " .. prefix .. table.concat(parts, " "))
    while #RemoteLog > 40 do table.remove(RemoteLog, 1) end
end
local function print(...) pushLog("", ...) _rawPrint(...) end
local function warn(...) pushLog("! ", ...) _rawWarn(...) end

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

local function upsertStatusMessage()
    local webhookUrl = Cfg.Webhook or Cfg.DiscordWebhook
    if type(webhookUrl) ~= "string" or webhookUrl == "" or not httpRequest then return end
    webhookUrl = webhookUrl:gsub("%?.*$", "")

    local env = getgenv()
    local msgKey = "AdoptMeWebhookMsg_" .. LocalPlayer.Name
    local cntKey = "AdoptMeTradeCount_" .. LocalPlayer.Name
    local hisKey = "AdoptMeTradeHistory_" .. LocalPlayer.Name
    local history = env[hisKey] or {}

    local histText = #history > 0 and table.concat(history, "\n") or "Belum ada trade."
    if #histText > 1000 then histText = histText:sub(1, 1000) end

    local embed = {
        title = "Trade Bot - " .. LocalPlayer.Name,
        description = "Bot aktif. Pesan ini diperbarui otomatis.",
        color = 65416,
        fields = {
            { name = "Total Trade Selesai", value = tostring(env[cntKey] or 0), inline = true },
            { name = "Riwayat Terakhir", value = histText, inline = false },
        },
        footer = { text = "Adopt Me Trade Hub Automator" },
        timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ")
    }
    local headers = { ["Content-Type"] = "application/json" }

    pcall(function()
        local msgId = env[msgKey]
        if msgId then
            local r = httpRequest({
                Url = webhookUrl .. "/messages/" .. msgId,
                Method = "PATCH",
                Headers = headers,
                Body = HttpService:JSONEncode({ embeds = { embed } })
            })
            local code = r and r.StatusCode
            if code and code >= 200 and code < 300 then return end
            env[msgKey] = nil
        end
        local r = httpRequest({
            Url = webhookUrl .. "?wait=true",
            Method = "POST",
            Headers = headers,
            Body = HttpService:JSONEncode({
                username = "Trade Hub Automator",
                embeds = { embed }
            })
        })
        if r and r.Body then
            local ok, data = pcall(function() return HttpService:JSONDecode(r.Body) end)
            if ok and type(data) == "table" and data.id then
                env[msgKey] = tostring(data.id)
            end
        end
    end)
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

    local env = getgenv()
    local cntKey = "AdoptMeTradeCount_" .. LocalPlayer.Name
    local hisKey = "AdoptMeTradeHistory_" .. LocalPlayer.Name
    env[cntKey] = (env[cntKey] or 0) + 1
    local history = env[hisKey] or {}
    local entry = string.format("#%d %s: %s -> %s", env[cntKey], os.date("%H:%M"), table.concat(youList, ", "), table.concat(themList, ", "))
    if #entry > 190 then entry = entry:sub(1, 190) .. "..." end
    table.insert(history, entry)
    while #history > 5 do table.remove(history, 1) end
    env[hisKey] = history

    upsertStatusMessage()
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
    upsertStatusMessage()
    local lastRefresh = 0
    local lastPostAt = 0

    while getgenv().AdoptMeTradeBotSession == mySession do
        task.wait(2)
        if getgenv().AdoptMeTradeBotSession ~= mySession then break end

        if tick() - lastRefresh > 30 then
            lastRefresh = tick()
            pcall(function() TradeHubHelper.refresh_async() end)
        end

        local activeRules = getActiveRules()
        if #activeRules == 0 or Cfg.Paused then continue end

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
        if Cfg.AutoAccept ~= false then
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

------------------------------------------------------------------
-- TRADE LANGSUNG (auto accept & auto send) + KONTROL DARI WEB
------------------------------------------------------------------
do
    local API = ReplicatedStorage:WaitForChild("API")
    local reqReceived = API:WaitForChild("TradeAPI/TradeRequestReceived")
    local acceptRequest = API:WaitForChild("TradeAPI/AcceptOrDeclineTradeRequest")
    local sendReq = API:WaitForChild("TradeAPI/SendTradeRequest")
    local addItem = API:WaitForChild("TradeAPI/AddItemToOffer")
    local acceptNeg = API:WaitForChild("TradeAPI/AcceptNegotiation")
    local confirmTrade = API:WaitForChild("TradeAPI/ConfirmTrade")

    getgenv().AdoptMeDirectTradeSession = (getgenv().AdoptMeDirectTradeSession or 0) + 1
    local dtSession = getgenv().AdoptMeDirectTradeSession
    local function alive() return getgenv().AdoptMeDirectTradeSession == dtSession end
    local me = LocalPlayer.Name
    local inTrade = false
    local sendStatus = nil
    local sendQueue = {}

    local function runAcceptLoop(rounds)
        for _ = 1, rounds do
            if not alive() then return end
            acceptNeg:FireServer()
            task.wait(0.5)
            confirmTrade:FireServer()
            task.wait(2.5)
        end
    end

    local function listToArray(x)
        if type(x) == "string" then
            local out = {}
            for part in x:gmatch("[^,%s]+") do table.insert(out, part) end
            return out
        end
        if type(x) ~= "table" then return {} end
        local out = {}
        for _, v in pairs(x) do table.insert(out, v) end
        return out
    end

    -- AUTO ACCEPT (setting dibaca ulang setiap ada permintaan) ------
    local function allowed(name)
        local AA = Cfg.AutoAcceptTrade
        local wl = listToArray(type(AA) == "table" and AA.Whitelist or nil)
        if #wl == 0 then return true end
        for _, n in ipairs(wl) do
            if tostring(n):lower() == name:lower() then return true end
        end
        return false
    end

    reqReceived.OnClientEvent:Connect(function(plr)
        if not alive() or inTrade then return end
        local AA = Cfg.AutoAcceptTrade
        if type(AA) ~= "table" or not AA.Enabled then return end
        local name = typeof(plr) == "Instance" and plr.Name or tostring(plr)
        if not allowed(name) then
            print("[AutoAccept] diabaikan:", name)
            return
        end
        inTrade = true
        print("[AutoAccept] menerima trade dari", name)
        task.spawn(function()
            task.wait(0.5)
            pcall(function() acceptRequest:InvokeServer(plr, true) end)
            task.wait(3)
            runAcceptLoop(20)
            inTrade = false
            print("[AutoAccept] selesai")
        end)
    end)

    -- AUTO SEND ----------------------------------------------------
    local function listedUids()
        local listed = {}
        pcall(function()
            for k, v in pairs(TradeHubHelper.get_escrowed_items() or {}) do
                if type(v) == "string" then listed[v] = true
                elseif type(v) == "table" and (v.unique_id or v.id) then listed[v.unique_id or v.id] = true
                elseif type(k) == "string" then listed[k] = true end
            end
            for _, l in pairs(TradeHubHelper.get_my_listings() or {}) do
                for _, it in ipairs(l.lister_items or l.items or {}) do
                    local uid = type(it) == "table" and (it.unique_id or it.id or it.item_unique_id) or it
                    if uid then listed[uid] = true end
                end
            end
        end)
        return listed
    end

    local function collect(items)
        local inv = (ClientData.get_data()[me] or {}).inventory or {}
        local used = listedUids()
        local result = {}
        for _, req in ipairs(listToArray(items)) do
            local want = tostring(req.Name or ""):lower()
            for _ = 1, (tonumber(req.Amount) or 1) do
                local found
                for _, cat in ipairs({ "pets", "toys", "food", "transport" }) do
                    for uid, it in pairs(inv[cat] or {}) do
                        if not used[uid] then
                            local db = ItemDB[cat] and ItemDB[cat][it.id]
                            if (db and db.name or it.id):lower() == want
                                and matchesCriteria(it.properties, req.Version or "Any", req.Potion or "Any") then
                                found = uid
                                break
                            end
                        end
                    end
                    if found then break end
                end
                if not found then return nil, req.Name end
                used[found] = true
                table.insert(result, found)
            end
        end
        return result
    end

    local function runSend(job)
        local total = tonumber(job.Repeat) or 1
        local done = 0
        for i = 1, total do
            if not alive() then break end
            while inTrade and alive() do task.wait(1) end
            sendStatus = { id = job.id, status = string.format("berjalan %d/%d", i, total) }
            local target = Players:FindFirstChild(tostring(job.Target or ""))
            if not target then
                print("[AutoSend] pemain tidak ada di server:", tostring(job.Target))
                sendStatus = { id = job.id, status = "gagal: pemain tidak ada di server" }
                return
            end
            local uids, missing = collect(job.Items)
            if not uids then
                print("[AutoSend] stok tidak cukup untuk:", tostring(missing))
                sendStatus = { id = job.id, status = "gagal: stok tidak cukup untuk " .. tostring(missing) }
                return
            end
            inTrade = true
            print(string.format("[AutoSend] trade %d/%d ke %s", i, total, target.Name))
            sendReq:FireServer(target)
            task.wait(tonumber(job.WaitAfterRequest) or 8)
            for _, uid in ipairs(uids) do
                addItem:FireServer(uid)
                task.wait(0.6)
            end
            runAcceptLoop(15)
            inTrade = false
            done = done + 1
            if i < total then task.wait(tonumber(job.Cooldown) or 20) end
        end
        sendStatus = { id = job.id, status = string.format("selesai (%d trade dicoba)", done) }
        print("[AutoSend] selesai")
    end

    task.spawn(function()
        while alive() do
            local job = table.remove(sendQueue, 1)
            if job then
                local ok, err = pcall(runSend, job)
                if not ok then
                    inTrade = false
                    sendStatus = { id = job.id, status = "error: " .. tostring(err) }
                    warn("[AutoSend] error:", tostring(err))
                end
            else
                task.wait(1)
            end
        end
    end)

    local AS = Cfg.AutoSendTrade
    if type(AS) == "table" and AS.Enabled then
        task.delay(5, function()
            table.insert(sendQueue, {
                id = "config", Target = AS.Target, Items = AS.Items, Repeat = AS.Repeat,
                Cooldown = AS.Cooldown, WaitAfterRequest = AS.WaitAfterRequest,
            })
        end)
    end

    -- KONTROL DARI WEB (Firebase Realtime Database) ----------------
    local R = Cfg.Remote
    if type(R) == "table" and type(R.Url) == "string" and R.Url ~= ""
        and type(R.Key) == "string" and #R.Key >= 32 then
        if not httpRequest then
            warn("[Remote] executor tidak mendukung request HTTP, kontrol web tidak aktif")
        else
            local base = R.Url:gsub("/+$", "") .. "/" .. R.Key
            local function call(method, path, body)
                local ok, res = pcall(function()
                    return httpRequest({
                        Url = base .. path .. ".json",
                        Method = method,
                        Headers = { ["Content-Type"] = "application/json" },
                        Body = body ~= nil and HttpService:JSONEncode(body) or nil,
                    })
                end)
                if not ok or type(res) ~= "table" then return false end
                local code = tonumber(res.StatusCode) or 0
                if code < 200 or code >= 300 then return false end
                if type(res.Body) == "string" and res.Body ~= "" and res.Body ~= "null" then
                    local ok2, data = pcall(function() return HttpService:JSONDecode(res.Body) end)
                    if ok2 then return true, data end
                end
                return true, nil
            end

            local function variantOf(p)
                p = p or {}
                local v = p.mega_neon and "Mega" or (p.neon and "Neon" or "Regular")
                local po = (p.fly and p.ride) and "FR" or (p.fly and "Fly") or (p.ride and "Ride") or "None"
                return v, po
            end

            -- Ambil URL gambar item dari Roblox (disimpan supaya tidak diminta ulang)
            local thumbCache = getgenv().AdoptMeThumbCache or {}
            getgenv().AdoptMeThumbCache = thumbCache
            local function resolveThumbs(ids)
                local need = {}
                for id in pairs(ids) do
                    if thumbCache[id] == nil then table.insert(need, id) end
                end
                for i = 1, #need, 100 do
                    local chunk = {}
                    for j = i, math.min(i + 99, #need) do table.insert(chunk, need[j]) end
                    pcall(function()
                        local r = httpRequest({
                            Url = "https://thumbnails.roblox.com/v1/assets?assetIds=" .. table.concat(chunk, ",")
                                .. "&returnPolicy=PlaceHolder&size=150x150&format=Png&isCircular=false",
                            Method = "GET",
                        })
                        local data = HttpService:JSONDecode(r.Body).data or {}
                        for _, d in ipairs(data) do
                            if d.imageUrl and d.state == "Completed" then
                                thumbCache[tostring(d.targetId)] = d.imageUrl
                            end
                        end
                    end)
                    for _, id in ipairs(chunk) do
                        if thumbCache[id] == nil then thumbCache[id] = false end
                    end
                end
            end

            local function imageIdOf(db)
                if type(db) ~= "table" then return nil end
                for _, k in ipairs({ "image", "icon", "thumbnail", "image_id", "icon_image" }) do
                    local v = db[k]
                    if v ~= nil then
                        local id = tostring(v):match("(%d+)")
                        if id then return id end
                    end
                end
                return nil
            end

            local function buildInventory()
                local inv = (ClientData.get_data()[me] or {}).inventory or {}
                local listed = listedUids()
                local groups, order, imgIds = {}, {}, {}
                for cat, items in pairs(inv) do
                    if type(items) == "table" then
                        for uid, it in pairs(items) do
                            if type(it) == "table" and it.id then
                                local db = ItemDB[cat] and ItemDB[cat][it.id]
                                local name = (type(db) == "table" and db.name) or tostring(it.id)
                                local v, po = variantOf(it.properties)
                                local key = tostring(cat) .. "|" .. name .. "|" .. v .. "|" .. po
                                local g = groups[key]
                                if not g then
                                    local imgId = imageIdOf(db)
                                    if imgId then imgIds[imgId] = true end
                                    g = {
                                        n = name, c = tostring(cat), v = v, p = po, k = 0, f = 0,
                                        r = type(db) == "table" and db.rarity and tostring(db.rarity) or nil,
                                        e = (type(db) == "table" and (db.is_egg or db.egg)) and true
                                            or (name:lower():find("egg$") ~= nil),
                                        img = imgId,
                                        a = { 0, 0, 0, 0, 0, 0 },
                                    }
                                    groups[key] = g
                                    table.insert(order, g)
                                end
                                g.k = g.k + 1
                                if not listed[uid] then g.f = g.f + 1 end
                                local age = tonumber(type(it.properties) == "table" and it.properties.age)
                                if age and age >= 1 and age <= 6 then g.a[age] = g.a[age] + 1 end
                            end
                        end
                    end
                end
                pcall(resolveThumbs, imgIds)
                for _, g in ipairs(order) do
                    g.u = g.img and thumbCache[g.img] or nil
                    g.img = nil
                end
                table.sort(order, function(x, y)
                    if x.c ~= y.c then return x.c < y.c end
                    if x.k ~= y.k then return x.k > y.k end
                    return x.n < y.n
                end)
                return order
            end

            local function snapshot()
                return {
                    YOU = Cfg.YOU, THEM = Cfg.THEM,
                    AutoAccept = Cfg.AutoAccept ~= false,
                    Paused = Cfg.Paused == true,
                    AutoAcceptTrade = Cfg.AutoAcceptTrade or { Enabled = false },
                    Webhook = type(Cfg.Webhook) == "string" and Cfg.Webhook or "",
                }
            end

            local lastRev = nil
            local lastCmd = nil
            local okc, cmd = call("GET", "/bots/" .. me .. "/commands/send")
            if okc and type(cmd) == "table" then lastCmd = cmd.id end

            task.spawn(function()
                local lastPush = 0
                while alive() do
                    local okg, conf = call("GET", "/bots/" .. me .. "/config")
                    if okg and type(conf) == "table" and conf.rev ~= nil and conf.rev ~= lastRev then
                        lastRev = conf.rev
                        for _, k in ipairs({ "YOU", "THEM", "AutoAccept", "Paused", "AutoAcceptTrade", "Webhook" }) do
                            if conf[k] ~= nil then Cfg[k] = conf[k] end
                        end
                        print("[Remote] setting dari web diterapkan")
                        lastPush = 0
                    end

                    local oks, c = call("GET", "/bots/" .. me .. "/commands/send")
                    if oks and type(c) == "table" and c.id ~= nil and c.id ~= lastCmd then
                        lastCmd = c.id
                        print("[Remote] perintah kirim trade ke", tostring(c.Target))
                        sendStatus = { id = c.id, status = "antre" }
                        table.insert(sendQueue, c)
                        lastPush = 0
                    end

                    if tick() - lastPush > 15 then
                        lastPush = tick()
                        local listings = 0
                        pcall(function()
                            for _ in pairs(TradeHubHelper.get_my_listings() or {}) do listings = listings + 1 end
                        end)
                        local okInv, inventory = pcall(buildInventory)
                        local now = os.time()
                        call("PUT", "/bots/" .. me .. "/state", {
                            lastSeen = now,
                            listings = listings,
                            hubTrades = getgenv()["AdoptMeTradeCount_" .. me] or 0,
                            appliedRev = lastRev,
                            inTrade = inTrade,
                            send = sendStatus,
                            config = snapshot(),
                            inventory = okInv and inventory or {},
                            log = RemoteLog,
                        })
                        call("PUT", "/index/" .. me, now)
                    end

                    task.wait(tonumber(R.Interval) or 3)
                end
            end)
            print("[Remote] kontrol web aktif")
        end
    end
end
