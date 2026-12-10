local Cfg = getgenv().AdoptMeTradeBotConfig or getgenv().Config
-- Beberapa executor perlu identitas thread 2 supaya boleh memuat modul game
do
    local setid = setthreadidentity or setidentity or (syn and syn.set_thread_identity)
    if setid then pcall(setid, 2) end
end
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
                            if errStr:find("TradeRestrictionViolated") or errStr:find("entry requirements") then
                                Cfg.Paused = true
                                notify("Trade Hub", "Akun ini belum memenuhi syarat Trade Hub. Bot Trade Hub dijeda.")
                                warn("[TradeBot] Akun belum memenuhi syarat Trade Hub, bot Trade Hub dijeda")
                            elseif errStr:find("RateLimited") or errStr:find("rate limit") then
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
    local declineTrade = API:FindFirstChild("TradeAPI/DeclineTrade")

    getgenv().AdoptMeDirectTradeSession = (getgenv().AdoptMeDirectTradeSession or 0) + 1
    local dtSession = getgenv().AdoptMeDirectTradeSession
    local function alive() return getgenv().AdoptMeDirectTradeSession == dtSession end
    local me = LocalPlayer.Name
    local inTrade = false
    local sendStatus = nil
    local sendQueue = {}
    local currentJob = nil

    -- PERFORMA: reduce graphics, sembunyikan aset, FPS cap, matikan render 3D --
    local applyPerf
    do
        local RunService = game:GetService("RunService")
        local Lighting = game:GetService("Lighting")
        local reduced, hidden = false, false

        local function isMine(o)
            local ch = LocalPlayer.Character
            return ch ~= nil and o:IsDescendantOf(ch)
        end

        local function reduceObj(o)
            if o:IsA("ParticleEmitter") or o:IsA("Trail") or o:IsA("Beam") or o:IsA("Smoke")
                or o:IsA("Fire") or o:IsA("Sparkles") then
                o.Enabled = false
            elseif o:IsA("Decal") or o:IsA("Texture") then
                if not isMine(o) then o.Transparency = 1 end
            elseif o:IsA("BasePart") then
                o.CastShadow = false
                o.Reflectance = 0
                if not isMine(o) then o.Material = Enum.Material.SmoothPlastic end
            elseif o:IsA("PointLight") or o:IsA("SpotLight") or o:IsA("SurfaceLight") then
                o.Enabled = false
            end
        end

        local function hideObj(o)
            if isMine(o) then return end
            if o:IsA("BasePart") then
                o.Transparency = 1
                o.CastShadow = false
            elseif o:IsA("Decal") or o:IsA("Texture") then
                o.Transparency = 1
            elseif o:IsA("SurfaceGui") or o:IsA("BillboardGui") then
                o.Enabled = false
            elseif o:IsA("ParticleEmitter") or o:IsA("Trail") or o:IsA("Beam") then
                o.Enabled = false
            end
        end

        local function sweep(fn)
            task.spawn(function()
                local list = workspace:GetDescendants()
                for i, o in ipairs(list) do
                    if not alive() then return end
                    pcall(fn, o)
                    if i % 600 == 0 then task.wait() end
                end
            end)
        end

        applyPerf = function()
            if Cfg.ReduceGraphics and not reduced then
                reduced = true
                pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
                pcall(function()
                    local ugs = UserSettings():GetService("UserGameSettings")
                    ugs.SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1
                end)
                pcall(function()
                    Lighting.GlobalShadows = false
                    Lighting.FogEnd = 1e9
                    for _, e in ipairs(Lighting:GetChildren()) do
                        if e:IsA("PostEffect") then e.Enabled = false
                        elseif e:IsA("Atmosphere") then e.Density = 0; e.Haze = 0; e.Glare = 0 end
                    end
                end)
                pcall(function()
                    local t = workspace.Terrain
                    t.WaterWaveSize = 0
                    t.WaterWaveSpeed = 0
                    t.WaterReflectance = 0
                    t.Decoration = false
                    for _, c in ipairs(t:GetChildren()) do
                        if c:IsA("Clouds") then c.Enabled = false end
                    end
                end)
                sweep(reduceObj)
                workspace.DescendantAdded:Connect(function(o)
                    if alive() then pcall(reduceObj, o) end
                end)
                print("[Performa] Reduce graphics aktif")
            end
            if Cfg.HideAssets and not hidden then
                hidden = true
                sweep(hideObj)
                workspace.DescendantAdded:Connect(function(o)
                    if alive() then task.defer(function() pcall(hideObj, o) end) end
                end)
                print("[Performa] Aset game disembunyikan")
            end
            pcall(function() RunService:Set3dRenderingEnabled(not Cfg.Disable3D) end)
            local cap = tonumber(Cfg.FpsCap)
            if setfpscap and cap and cap > 0 then pcall(setfpscap, cap) end
        end
        task.defer(function() pcall(applyPerf) end)
    end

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
        if #x > 0 then
            for _, v in ipairs(x) do table.insert(out, v) end
            return out
        end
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
    -- Pet yang sedang di pet pen (struktur data dibaca fleksibel)
    local penDebugDone = false
    local function penActive()
        local set, n = {}, 0
        pcall(function()
            local ipm = (ClientData.get_data()[me] or {}).idle_progression_manager or {}
            for k, v in pairs(ipm.active_pets or {}) do
                local uid
                if type(k) == "string" and k:find("^%d+_") then uid = k
                elseif type(v) == "string" then uid = v
                elseif type(v) == "table" then uid = v.unique or v.unique_id or v.pet_unique or v.item_unique end
                if uid and not set[uid] then set[uid] = true; n = n + 1 end
                if not penDebugDone then
                    penDebugDone = true
                    print("[PetPen] contoh data pen:", tostring(k), type(v) == "table" and HttpService:JSONEncode(v):sub(1, 200) or tostring(v))
                end
            end
        end)
        return set, n
    end

    local function listedUids()
        local listed = {}
        for uid in pairs(penActive()) do listed[uid] = true end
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
        local result, rowOf = {}, {}
        for rowIdx, req in ipairs(listToArray(items)) do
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
                rowOf[#result] = rowIdx
            end
        end
        return result, nil, rowOf
    end

    local function isPresent(uid)
        local inv = (ClientData.get_data()[me] or {}).inventory or {}
        for _, items in pairs(inv) do
            if type(items) == "table" and items[uid] ~= nil then return true end
        end
        return false
    end

    -- Satu trade: kirim permintaan, taruh item, Accept/Confirm sampai item keluar dari tas
    local function tradeOnce(target, uids, job)
        sendReq:FireServer(target)
        task.wait(tonumber(job.WaitAfterRequest) or 8)
        for _, uid in ipairs(uids) do
            addItem:FireServer(uid)
            task.wait(0.4)
        end
        for _ = 1, 20 do
            if not alive() or job._stop then break end
            acceptNeg:FireServer()
            task.wait(0.5)
            confirmTrade:FireServer()
            task.wait(2)
            local left = 0
            for _, uid in ipairs(uids) do if isPresent(uid) then left = left + 1 end end
            if left == 0 then break end
        end
        task.wait(1.5)
        local gone = {}
        for k, uid in ipairs(uids) do gone[k] = not isPresent(uid) end
        local anyGone = false
        for _, g in ipairs(gone) do if g then anyGone = true break end end
        if not anyGone and declineTrade then pcall(function() declineTrade:FireServer() end) end
        return gone
    end

    -- Job: { Targets = {...}, Items = { {Name, Version, Potion, Amount = total per akun} }, PerTrade, Cooldown }
    local function runSend(job)
        local targets = listToArray(job.Targets)
        local legacy = #targets == 0
        if legacy and job.Target then targets = { tostring(job.Target) } end
        local rows = {}
        for _, it in ipairs(listToArray(job.Items)) do
            local per = tonumber(it.Amount) or 1
            if legacy then per = per * (tonumber(job.Repeat) or 1) end
            table.insert(rows, { Name = it.Name, Version = it.Version or "Any", Potion = it.Potion or "Any", Amount = math.max(0, math.floor(per)) })
        end
        local perTrade = math.clamp(tonumber(job.PerTrade) or 18, 1, 18)
        local cooldown = math.max(3, tonumber(job.Cooldown) or 10)
        local totalPer = 0
        for _, r in ipairs(rows) do totalPer = totalPer + r.Amount end

        local progress = {}
        for _, t in ipairs(targets) do progress[t] = { sent = 0, total = totalPer, state = "antre" } end
        local function setStatus(txt)
            sendStatus = { id = job.id, status = txt, progress = progress }
        end
        setStatus("mulai")

        for ti, tname in ipairs(targets) do
            if not alive() or job._stop then break end
            local p = progress[tname]
            p.state = "berjalan"
            local remain = {}
            for i, r in ipairs(rows) do remain[i] = r.Amount end
            local fails = 0
            while alive() and not job._stop do
                local left = 0
                for _, v in ipairs(remain) do left = left + v end
                if left <= 0 then break end

                local target = Players:FindFirstChild(tname)
                local waited = 0
                while not target and waited < 30 and alive() and not job._stop do
                    setStatus(string.format("menunggu %s masuk server…", tname))
                    task.wait(3)
                    waited = waited + 3
                    target = Players:FindFirstChild(tname)
                end
                if not target then p.state = "dilewati: tidak ada di server" break end

                local batch, rowOfBatch = {}, {}
                local room = perTrade
                for i, r in ipairs(rows) do
                    if room <= 0 then break end
                    local n = math.min(room, remain[i])
                    if n > 0 then
                        table.insert(batch, { Name = r.Name, Version = r.Version, Potion = r.Potion, Amount = n })
                        rowOfBatch[#batch] = i
                        room = room - n
                    end
                end
                local uids, missing, rowOf = collect(batch)
                if not uids then
                    p.state = "berhenti: stok " .. tostring(missing) .. " habis"
                    setStatus("berhenti: stok " .. tostring(missing) .. " habis")
                    print("[AutoSend] stok habis:", tostring(missing))
                    return
                end

                while inTrade and alive() do task.wait(1) end
                inTrade = true
                currentJob = job
                setStatus(string.format("trade ke %s (%d/%d)", tname, p.sent, p.total))
                print(string.format("[AutoSend] trade ke %s: %d item (%d/%d)", tname, #uids, p.sent, p.total))
                local ok, gone = pcall(tradeOnce, target, uids, job)
                inTrade = false
                local delivered = 0
                if ok then
                    for k, g in ipairs(gone) do
                        if g then
                            delivered = delivered + 1
                            local ri = rowOfBatch[rowOf[k]]
                            remain[ri] = math.max(0, remain[ri] - 1)
                        end
                    end
                end
                p.sent = p.sent + delivered
                if delivered > 0 then
                    fails = 0
                else
                    fails = fails + 1
                    print(string.format("[AutoSend] trade ke %s tidak selesai (%d/3)", tname, fails))
                    if fails >= 3 then p.state = "dilewati: trade tidak diterima 3x" break end
                end
                setStatus(string.format("%s: %d/%d", tname, p.sent, p.total))
                if not job._stop then task.wait(cooldown) end
            end
            if p.sent >= p.total then p.state = "selesai"
            elseif job._stop and p.state == "berjalan" then p.state = "dihentikan" end
        end
        currentJob = nil
        local sum, all = 0, 0
        for _, p in pairs(progress) do sum = sum + p.sent; all = all + p.total end
        setStatus(string.format("%s (%d/%d item terkirim)", job._stop and "dihentikan" or "selesai", sum, all))
        print("[AutoSend] selesai")
    end

    local function stopSending()
        for i = #sendQueue, 1, -1 do table.remove(sendQueue, i) end
        if currentJob then currentJob._stop = true end
    end

    task.spawn(function()
        while alive() do
            local job = table.remove(sendQueue, 1)
            if job then
                currentJob = job
                local ok, err = pcall(runSend, job)
                currentJob = nil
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

    -- AUTO PET PEN ------------------------------------------------
    do
        local addPetRemote = API:FindFirstChild("IdleProgressionAPI/AddPet")
        local removePetRemote = API:FindFirstChild("IdleProgressionAPI/RemovePet")
        local function petName(it)
            local db = ItemDB.pets and ItemDB.pets[it.id]
            return tostring(db and db.name or it.id)
        end
        local function equippedPets()
            local set = {}
            pcall(function()
                local em = (ClientData.get_data()[me] or {}).equip_manager or {}
                for k, v in pairs(em.pets or {}) do
                    if type(v) == "table" then
                        local u = v.unique or v.unique_id or v.id
                        if u then set[u] = true end
                    elseif type(v) == "string" then set[v] = true
                    elseif type(k) == "string" then set[k] = true end
                end
            end)
            return set
        end
        local function candidates(P)
            local pets = ((ClientData.get_data()[me] or {}).inventory or {}).pets or {}
            local skip = listedUids()
            for u in pairs(equippedPets()) do skip[u] = true end
            local wants, hasWants = {}, false
            for i, n in ipairs(listToArray(P.Pets)) do wants[tostring(n):lower()] = i; hasWants = true end
            local excl = {}
            for _, n in ipairs(listToArray(P.Exclude)) do excl[tostring(n):lower()] = true end
            local list = {}
            for uid, it in pairs(pets) do
                if type(it) == "table" and not skip[uid] then
                    local low = petName(it):lower()
                    local age = tonumber(type(it.properties) == "table" and it.properties.age) or 1
                    local isEgg = low:find("egg") ~= nil
                    local ok = not excl[low] and (not hasWants or wants[low] ~= nil)
                    if isEgg then ok = false end -- telur tidak pernah dimasukkan
                    if ok and not isEgg and age >= 6 then ok = false end
                    if ok then
                        table.insert(list, { uid = uid, name = petName(it), pri = wants[low] or 999, age = age })
                    end
                end
            end
            table.sort(list, function(a, b)
                if a.pri ~= b.pri then return a.pri < b.pri end
                return a.age > b.age
            end)
            return list
        end

        local commitRemote = API:FindFirstChild("IdleProgressionAPI/CommitAllProgression")
        task.spawn(function()
            local nextAddAt, nextCommitAt = 0, 0
            while alive() do
                local P = Cfg.AutoPetPen
                if type(P) == "table" and P.Enabled and addPetRemote and removePetRemote then
                    pcall(function()
                        local pets = ((ClientData.get_data()[me] or {}).inventory or {}).pets or {}
                        -- ambil XP dari pet pen secara berkala
                        if commitRemote and tick() >= nextCommitAt then
                            nextCommitAt = tick() + 300
                            commitRemote:FireServer(true)
                        end
                        -- keluarkan pet yang sudah full grown
                        for uid in pairs((penActive())) do
                            local it = pets[uid]
                            if type(it) == "table" then
                                local age = tonumber(type(it.properties) == "table" and it.properties.age) or 1
                                if age >= 6 and not petName(it):lower():find("egg") then
                                    removePetRemote:FireServer(uid)
                                    print("[PetPen] keluarkan (full grown):", petName(it))
                                    nextAddAt = 0
                                    task.wait(1.5)
                                end
                            end
                        end
                        -- isi slot kosong
                        local _, n = penActive()
                        local maxSlots = tonumber(P.MaxSlots) or 8
                        if n < maxSlots and tick() >= nextAddAt then
                            for _, c in ipairs(candidates(P)) do
                                if n >= maxSlots or not alive() then break end
                                addPetRemote:FireServer(c.uid)
                                task.wait(1.5)
                                local _, n2 = penActive()
                                if n2 > n then
                                    n = n2
                                    print("[PetPen] masukkan:", c.name)
                                else
                                    -- pen penuh atau pet ditolak: coba lagi 5 menit lagi
                                    nextAddAt = tick() + 300
                                    break
                                end
                            end
                        end
                    end)
                end
                task.wait(math.max(10, tonumber(type(P) == "table" and P.Interval) or 30))
            end
        end)
    end


    -- AUTO TASK ---------------------------------------------------
    do
        local R = function(n) return API:FindFirstChild(n) end
        local equipR, unequipR = R("ToolAPI/Equip"), R("ToolAPI/Unequip")
        local useToolR = R("ToolAPI/ServerUseTool")
        local createObjR = R("PetObjectAPI/CreatePetObject")
        local grabR = R("PetObjectAPI/GrabPetObject")
        local consumeR = R("PetAPI/ConsumeFoodObject")
        local petMeR = R("AilmentsAPI/ProgressPetMeAilment")
        local activateR = R("HousingAPI/ActivateFurniture")
        local exitFurnR = R("PetAPI/ExitFurnitureUseStates")
        local buyR = R("ShopAPI/BuyItem")
        local prepR = R("LocationAPI/PrepareStreamedInterior")
        local doorR = R("AdoptAPI/SendPassiveDoorEnter")
        local setLocR = R("LocationAPI/SetLocation")
        local subR = R("HousingAPI/SubscribeToHouse")
        local where = nil -- "home" / "main" / nil (belum tahu)
        local EQUIP_OPTS = { equip_as_last = false, use_sound_delay = true }

        local LOCATIONS = {
            camping = Vector3.new(-388.3, 27.4, -1511.1),
            beach_party = Vector3.new(-552.7, 29.8, -1459.0),
            ice_skating = Vector3.new(-267.1, 27.4, -1662.3),
        }
        local DRINKS = { "water", "tea", "lemonade", "milk", "juice", "soda", "smoothie", "coffee", "hot cocoa", "cocoa" }

        local function data() return ClientData.get_data()[me] or {} end
        local function nameOf(cat, id)
            local db = ItemDB[cat] and ItemDB[cat][id]
            return tostring(db and db.name or id)
        end
        local function ailmentsOf(uid)
            local list = {}
            local a = ((data().ailments_manager or {}).ailments or {})[uid]
            if type(a) == "table" then
                for key, v in pairs(a) do
                    list[#list + 1] = type(v) == "table" and tostring(v.kind or key) or tostring(key)
                end
            end
            return list
        end
        local function hasAilment(uid, kind)
            for _, k in ipairs(ailmentsOf(uid)) do if k == kind then return true end end
            return false
        end
        local function equippedPetUid()
            local em = (data().equip_manager or {}).pets or {}
            for k, v in pairs(em) do
                if type(v) == "table" then
                    local u = v.unique or v.unique_id or v.id
                    if u then return u end
                elseif type(v) == "string" then return v
                elseif type(k) == "string" and k:find("^%d+_") then return k end
            end
            return nil
        end
        local function isEggName(n) return n:lower():find("egg") ~= nil end
        local function isDrink(n)
            n = n:lower()
            for _, d in ipairs(DRINKS) do if n:find(d, 1, true) then return true end end
            return false
        end

        local SUPPORTED = { pet_me = true, hungry = true, thirsty = true, camping = true, beach_party = true, ice_skating = true,
            sleepy = true, dirty = true, toilet = true }
        local FURN = { sleepy = { "bed", "sleepingbag" }, dirty = { "shower", "bathtub", "tub" }, toilet = { "toilet" } }

        local function pickPet(T)
            local pets = (data().inventory or {}).pets or {}
            local skip = listedUids()
            local wants, hasWants = {}, false
            for i, n in ipairs(listToArray(T.Pets)) do wants[tostring(n):lower()] = i; hasWants = true end
            local best, bestScore
            for uid, it in pairs(pets) do
                if type(it) == "table" and not skip[uid] then
                    local nm = nameOf("pets", it.id)
                    local low = nm:lower()
                    if not isEggName(nm) and (not hasWants or wants[low]) then
                        local doable = 0
                        for _, k in ipairs(ailmentsOf(uid)) do if SUPPORTED[k] then doable = doable + 1 end end
                        local score = doable * 100 - (wants[low] or 50)
                        if not bestScore or score > bestScore then best, bestScore = uid, score end
                    end
                end
            end
            return best
        end

        local function findPetModel(uid)
            for _, w in pairs(data().pet_char_wrappers or {}) do
                if type(w) == "table" then
                    local match = w.pet_unique == uid or w.unique == uid or w.pet_id == uid
                    if match then
                        for _, v in pairs(w) do
                            if typeof(v) == "Instance" and v:IsA("Model") then return v end
                        end
                    end
                end
            end
            local it = ((data().inventory or {}).pets or {})[uid]
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not it or not hrp then return nil end
            local nm = nameOf("pets", it.id)
            local best, bestD
            for _, m in ipairs(workspace:GetDescendants()) do
                if m:IsA("Model") and m.Name == nm and m.PrimaryPart then
                    local d = (m.PrimaryPart.Position - hrp.Position).Magnitude
                    if not bestD or d < bestD then best, bestD = m, d end
                end
            end
            return best
        end

        local function goHome()
            if not doorR then return end
            pcall(function()
                doorR:FireServer("housing", "MainDoor", { house_owner = LocalPlayer, start_transparency = 1, studs_ahead_of_door = 4 })
                if subR then subR:FireServer(LocalPlayer) end
                if setLocR then setLocR:FireServer("housing", LocalPlayer) end
            end)
            where = "home"
            print("[AutoTask] pulang ke rumah")
            task.wait(7)
        end
        local function goMain()
            if not doorR then return end
            pcall(function()
                if prepR then prepR:InvokeServer("MainMap!Winter26", "MainDoor") end
                doorR:FireServer("MainMap", "MainDoor", {})
                if setLocR then setLocR:FireServer("MainMap", nil, "Winter26") end
            end)
            where = "main"
            print("[AutoTask] pergi ke map utama")
            task.wait(7)
        end

        local furnLogged = false
        local function findFurniture(kind)
            local words = FURN[kind]
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not words or not hrp then return nil end
            local best, bestD, seen = nil, nil, {}
            for _, m in ipairs(workspace:GetDescendants()) do
                if m:IsA("Model") and m.Name:match("^f%-%d+$") then
                    local inner = m:FindFirstChildWhichIsA("Model")
                    local kname = (inner and inner.Name or m:GetAttribute("furniture_kind") or ""):lower()
                    if #seen < 30 then seen[#seen + 1] = m.Name .. "=" .. kname end
                    for _, w in ipairs(words) do
                        if kname:find(w, 1, true) then
                            local use = m:FindFirstChild("UseBlock", true) or m:FindFirstChild("Seat1", true)
                            if use and use:IsA("BasePart") then
                                local d = (use.Position - hrp.Position).Magnitude
                                if not bestD or d < bestD then best, bestD = { id = m.Name, part = use, kind = kname }, d end
                            end
                            break
                        end
                    end
                end
            end
            if not furnLogged and #seen > 0 then
                furnLogged = true
                print("[AutoTask] furnitur terdeteksi:", table.concat(seen, ", "))
            end
            return best
        end

        local function useFurniture(petUid, kind)
            local f = findFurniture(kind)
            if not f and where ~= "home" then goHome(); f = findFurniture(kind) end
            if not f then
                print("[AutoTask] tidak ada furnitur untuk", kind)
                return false
            end
            local petModel = findPetModel(petUid)
            local ok, err = pcall(function()
                activateR:InvokeServer(LocalPlayer, f.id, f.part.Name, { cframe = f.part.CFrame }, petModel)
            end)
            print("[AutoTask]", kind, "-> pakai", f.kind, f.id, ok and "" or tostring(err))
            local t = 0
            while alive() and t < 45 and hasAilment(petUid, kind) do task.wait(2); t = t + 2 end
            if exitFurnR then pcall(function() exitFurnR:InvokeServer(petUid) end) end
            return not hasAilment(petUid, kind)
        end

        local function pickFood(kind, T)
            local foods = (data().inventory or {}).food or {}
            local listName = kind == "thirsty" and T.FoodThirsty or T.FoodHungry
            local prefs = {}
            for i, n in ipairs(listToArray(listName)) do prefs[tostring(n):lower()] = i end
            local hasPrefs = next(prefs) ~= nil
            local pick, pickPri
            for fuid, it in pairs(foods) do
                if type(it) == "table" then
                    local nm = nameOf("food", it.id)
                    local low = nm:lower()
                    if not low:find("potion") then
                        local ok
                        if hasPrefs then ok = prefs[low] ~= nil
                        else ok = (kind == "thirsty") == isDrink(nm) end
                        if ok then
                            local pri = prefs[low] or 99
                            if not pickPri or pri < pickPri then pick, pickPri = fuid, pri end
                        end
                    end
                end
            end
            return pick
        end

        local function feed(petUid, kind, T)
            local pick = pickFood(kind, T)
            if not pick and kind == "thirsty" and buyR and T.BuyWater ~= false then
                pcall(function() buyR:InvokeServer("food", "water", { buy_count = 1 }) end)
                print("[AutoTask] beli water")
                task.wait(1.5)
                pick = pickFood(kind, T)
            end
            if not pick then
                print("[AutoTask] tidak ada makanan/minuman untuk", kind)
                return false
            end
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local spawnCf = hrp and (hrp.CFrame * CFrame.new(0, -2, -3)) or nil
            local ok, obj = pcall(function()
                return createObjR:InvokeServer("__Enum_PetObjectCreatorType_2",
                    { additional_consume_uniques = {}, spawn_cframe = spawnCf, pet_unique = petUid, unique_id = pick })
            end)
            if not ok or typeof(obj) ~= "Instance" then
                print("[AutoTask] gagal membuat objek makanan:", tostring(obj))
                return false
            end
            task.wait(0.3)
            pcall(function() consumeR:FireServer(obj, petUid) end)
            print("[AutoTask]", kind, "-> memberi", tostring(obj.Name))
            return true
        end

        local function goTo(petUid, kind)
            local pos = LOCATIONS[kind]
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not pos or not hrp then return false end
            if where ~= "main" then
                goMain()
                hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if not hrp then return false end
            end
            local back = hrp.CFrame
            hrp.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
            print("[AutoTask]", kind, "-> pergi ke lokasi")
            local t = 0
            while alive() and t < 60 and hasAilment(petUid, kind) do task.wait(2); t = t + 2 end
            if Cfg.AutoTask and Cfg.AutoTask.ReturnAfter and hrp.Parent then hrp.CFrame = back end
            return not hasAilment(petUid, kind)
        end

        task.spawn(function()
            while alive() do
                local T = Cfg.AutoTask
                if type(T) == "table" and T.Enabled and equipR then
                    pcall(function()
                        local cur = equippedPetUid()
                        local curOk = false
                        if cur then
                            local it = ((data().inventory or {}).pets or {})[cur]
                            curOk = it and not isEggName(nameOf("pets", it.id))
                        end
                        local doable = {}
                        if curOk then
                            for _, k in ipairs(ailmentsOf(cur)) do if SUPPORTED[k] then doable[#doable + 1] = k end end
                        end
                        if not curOk or #doable == 0 then
                            local nxt = pickPet(T)
                            if nxt and nxt ~= cur then
                                if cur then pcall(function() unequipR:InvokeServer(cur, EQUIP_OPTS) end) task.wait(1) end
                                pcall(function() equipR:InvokeServer(nxt, EQUIP_OPTS) end)
                                print("[AutoTask] equip pet:", nameOf("pets", (((data().inventory or {}).pets or {})[nxt] or {}).id))
                                task.wait(3)
                                cur = nxt
                                doable = {}
                                for _, k in ipairs(ailmentsOf(cur)) do if SUPPORTED[k] then doable[#doable + 1] = k end end
                            end
                        end
                        for _, kind in ipairs(doable) do
                            if not alive() or not (Cfg.AutoTask and Cfg.AutoTask.Enabled) then break end
                            if kind == "pet_me" and petMeR then
                                for _ = 1, 6 do
                                    if not hasAilment(cur, "pet_me") then break end
                                    petMeR:FireServer(cur)
                                    task.wait(1)
                                end
                                print("[AutoTask] pet_me selesai")
                            elseif kind == "hungry" or kind == "thirsty" then
                                feed(cur, kind, T)
                                task.wait(4)
                            elseif FURN[kind] and activateR then
                                useFurniture(cur, kind)
                            elseif LOCATIONS[kind] and T.Locations ~= false then
                                goTo(cur, kind)
                            end
                            task.wait(1)
                        end
                    end)
                end
                task.wait(5)
            end
        end)
    end

    -- AUTO CLAIM (selalu aktif): gaji & hadiah login --------------
    do
        local payR = API:FindFirstChild("PayAPI/Collect")
        local loginR = API:FindFirstChild("LootBoxAPI/ClaimLoginHandouts")
        task.spawn(function()
            local nextLogin = 0
            task.wait(10)
            while alive() do
                if payR then pcall(function() payR:FireServer() end) end
                if loginR and tick() >= nextLogin then
                    nextLogin = tick() + 1800
                    pcall(function() loginR:FireServer() end)
                    print("[AutoClaim] cek hadiah login")
                end
                task.wait(60)
            end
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
                    ReduceGraphics = Cfg.ReduceGraphics == true,
                    HideAssets = Cfg.HideAssets == true,
                    Disable3D = Cfg.Disable3D == true,
                    FpsCap = tonumber(Cfg.FpsCap) or 0,
                    AutoPetPen = Cfg.AutoPetPen or { Enabled = false },
                    AutoTask = Cfg.AutoTask or { Enabled = false },
                }
            end

            local lastRev = nil
            local lastCmd = nil
            local okc, cmd = call("GET", "/bots/" .. me .. "/commands/send")
            if okc and type(cmd) == "table" then lastCmd = cmd.id end
            local lastStop = nil
            local okst, st0 = call("GET", "/bots/" .. me .. "/commands/stop")
            if okst and type(st0) == "table" then lastStop = st0.id end

            task.spawn(function()
                local lastPush = 0
                while alive() do
                    local okg, conf = call("GET", "/bots/" .. me .. "/config")
                    if okg and type(conf) == "table" and conf.rev ~= nil and conf.rev ~= lastRev then
                        lastRev = conf.rev
                        for _, k in ipairs({ "YOU", "THEM", "AutoAccept", "Paused", "AutoAcceptTrade", "Webhook", "ReduceGraphics", "HideAssets", "Disable3D", "FpsCap", "AutoPetPen", "AutoTask" }) do
                            if conf[k] ~= nil then Cfg[k] = conf[k] end
                        end
                        pcall(applyPerf)
                        print("[Remote] setting dari web diterapkan")
                        lastPush = 0
                    end

                    local okx, sc = call("GET", "/bots/" .. me .. "/commands/stop")
                    if okx and type(sc) == "table" and sc.id ~= nil and sc.id ~= lastStop then
                        lastStop = sc.id
                        print("[Remote] perintah stop kirim trade")
                        stopSending()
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
                            penCount = select(2, penActive()),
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
