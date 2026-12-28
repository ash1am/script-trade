-- Egg Hub - Tebang Pohon dan Tumbuhkan Telur
-- Alur akun pengirim: tutorial -> masuk private server -> trade points ke akun utama -> pindah public server -> AFK
-- Akun utama (Role = "main"): melapor server ke web, auto-ready saat menerima trade points.
-- Status dikirim ke Firebase untuk halaman trackstat (egg.html).

local SCRIPT_URL = "https://raw.githubusercontent.com/ash1am/script-trade/main/egg.lua"
local CFG_FILE = "egg_hub_config.json"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SG = game:GetService("StarterGui")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local LP = Players.LocalPlayer local fullSeenAt, masterFullUntil, fruitFullUntil = 0, 0, 0
local mainWaitSince = nil -- akun utama sedang menunggu master di server sepi (sejak kapan)
local lastInboxN = -1 -- isi Market > My sales terakhir (dipakai master untuk prioritas)
local lastInboxList = nil -- isi My sales yang belum di-claim, dikelompokkan { {n=nama, c=jumlah} } untuk web Trackstat
local EGG_VER = "28des-panel" -- dilaporkan ke /mains dan /masters supaya ketahuan akun yang masih pakai script lama

if getgenv().EggHubRunning then
    getgenv().EggHubRunning.stop = true
end
local RUN = { stop = false }
getgenv().EggHubRunning = RUN

local function notify(t)
    pcall(function() SG:SetCore("SendNotification", { Title = "Egg Hub", Text = t, Duration = 5 }) end)
end

---------------------------------------------------------------- config (tetap ada setelah teleport)
local function readJson(file)
    if not (isfile and readfile) then return nil end
    local ok, res = pcall(function()
        if not isfile(file) then return nil end
        return HttpService:JSONDecode(readfile(file))
    end)
    return ok and res or nil
end
local function writeJson(file, data)
    if writefile then pcall(writefile, file, HttpService:JSONEncode(data)) end
end

-- setelan per akun (egg_hub_config_<nama>.json), supaya master dan akun utama di satu PC tidak tertukar;
-- file bersama egg_hub_config.json tetap dipakai sebagai cadangan
local CFG_OWN = "egg_hub_config_" .. LP.Name .. ".json"
local C = getgenv().EggHub
if type(C) == "table" then
    writeJson(CFG_OWN, C)
    if C.Role ~= "master" and C.Role ~= "tutorial" and C.Role ~= "live" then writeJson(CFG_FILE, C) end
else
    C = readJson(CFG_OWN) or readJson(CFG_FILE) or {}
    getgenv().EggHub = C
end
local function def(k, v) if C[k] == nil then C[k] = v end end
def("Role", "sender")          -- "sender" atau "main"
def("MainUser", "8ZT4Y6")
def("PrivateLink", "")
def("Points", "all")
def("KeepPoints", 0)
def("Tutorial", true)
def("Remote", {})
def("AcceptFrom", {})
def("JoinMode", "public")      -- "public": tunggu akun utama datang (akun utama berkeliling); "private": coba link
def("Hop", true)
def("MinPoints", 30)           -- akun utama: hanya datangi pengirim dengan points di atas ini               -- akun utama: berkeliling ke server pengirim yang siap          -- akun utama: daftar username yang diterima, kosong = semua

local STATE_FILE = "egg_hub_state_" .. LP.Name .. ".json"
local ST = readJson(STATE_FILE) or {}
local function saveState() writeJson(STATE_FILE, ST) end
-- perbaikan: versi lama bisa menandai "sudah trade" tanpa trade sungguhan
if ST.traded and not ST.tradedAt then ST.traded = false saveState() end

local queueTp = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
if queueTp then
    -- setelah teleport/hop: pakai egg.lua di folder workspace kalau ada, kalau tidak ambil dari GitHub
    pcall(queueTp, 'repeat task.wait() until game:IsLoaded() task.wait(3) '
        .. 'if isfile and isfile("egg.lua") then loadstring(readfile("egg.lua"))() '
        .. 'else loadstring(game:HttpGet("' .. SCRIPT_URL .. '"))() end')
end

---------------------------------------------------------------- panel
local gui = Instance.new("ScreenGui")
gui.Name = "EggHubPanel"
gui.ResetOnSpawn = false
do
    local holder
    pcall(function() holder = gethui and gethui() end)
    if not holder then pcall(function() holder = game:GetService("CoreGui") end) end
    pcall(function()
        local old = holder and holder:FindFirstChild("EggHubPanel")
        if old then old:Destroy() end
    end)
    local ok = pcall(function() gui.Parent = holder end)
    if not ok or not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end
end
local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 340, 0, 240)
frame.Position = UDim2.new(0, 10, 0.3, 0)
frame.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
frame.BackgroundTransparency = 0.1
frame.Active = true
frame.Draggable = true
frame.Parent = gui
local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -70, 0, 26)
title.Position = UDim2.new(0, 8, 0, 0)
title.BackgroundTransparency = 1
title.TextColor3 = Color3.fromRGB(120, 220, 140)
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "Egg Hub"
title.TextTruncate = Enum.TextTruncate.AtEnd
title.Parent = frame
local stopBtn = Instance.new("TextButton")
stopBtn.Size = UDim2.new(0, 56, 0, 22)
stopBtn.Position = UDim2.new(1, -62, 0, 2)
stopBtn.BackgroundColor3 = Color3.fromRGB(170, 50, 50)
stopBtn.TextColor3 = Color3.new(1, 1, 1)
stopBtn.Font = Enum.Font.GothamBold
stopBtn.TextSize = 12
stopBtn.Text = "Stop"
stopBtn.Parent = frame
local label = Instance.new("TextLabel")
label.Size = UDim2.new(1, -16, 1, -32)
label.Position = UDim2.new(0, 8, 0, 28)
label.BackgroundTransparency = 1
label.TextColor3 = Color3.new(1, 1, 1)
label.Font = Enum.Font.Code
label.TextSize = 12
label.TextWrapped = true
label.TextXAlignment = Enum.TextXAlignment.Left
label.TextYAlignment = Enum.TextYAlignment.Top
label.Text = ""
label.Parent = frame
-- 28 Des: panel kecil (bar judul saja) secara bawaan supaya tidak menghalangi layar; tombol +/- untuk buka/tutup.
-- PanelOpen = true di getgenv().EggHub untuk membuka panel penuh sejak awal.
do
local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.new(0, 24, 0, 22)
minBtn.Position = UDim2.new(1, -90, 0, 2)
minBtn.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
minBtn.TextColor3 = Color3.new(1, 1, 1)
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 14
minBtn.Parent = frame
local panelCollapsed = C.PanelOpen ~= true
local function applyPanel()
    if panelCollapsed then
        frame.Size = UDim2.new(0, 220, 0, 26)
        title.Size = UDim2.new(1, -100, 0, 26)
        label.Visible = false
        minBtn.Text = "+"
    else
        frame.Size = UDim2.new(0, 340, 0, 240)
        title.Size = UDim2.new(1, -100, 0, 26)
        label.Visible = true
        minBtn.Text = "-"
    end
end
minBtn.MouseButton1Click:Connect(function() panelCollapsed = not panelCollapsed applyPanel() end)
frame.Position = UDim2.new(0, 10, 0, 70)
applyPanel()
end

local lines, recentLog = {}, {}
local function log(s)
    local line = os.date("%H:%M:%S") .. " " .. s
    table.insert(lines, 1, line)
    while #lines > 12 do table.remove(lines) end
    label.Text = table.concat(lines, "\n")
    table.insert(recentLog, 1, line)
    while #recentLog > 30 do table.remove(recentLog) end
end
stopBtn.MouseButton1Click:Connect(function()
    RUN.stop = true
    title.Text = "Dihentikan"
    title.TextColor3 = Color3.fromRGB(230, 90, 90)
end)
local function alive() return not RUN.stop end

local phase = "mulai"
local function setPhase(p, text)
    phase = p
    title.Text = "Egg Hub: " .. (text or p)
end

---------------------------------------------------------------- helpers game
local function remote(name)
    local eg = RS:FindFirstChild("EggGame")
    local f = eg and eg:FindFirstChild("Remotes")
    local r = f and f:FindFirstChild(name)
    if r then return r end
    for _, d in ipairs(RS:GetDescendants()) do
        if d.Name == name and (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")) then return d end
    end
end
local function hrp()
    local c = LP.Character or LP.CharacterAdded:Wait()
    return c:WaitForChild("HumanoidRootPart", 10)
end
local function posOf(inst)
    if not inst then return nil end
    if inst:IsA("BasePart") then return inst.Position end
    if inst:IsA("Model") then return inst:GetPivot().Position end
    if inst:IsA("Attachment") then return inst.WorldPosition end
    local p = inst:FindFirstAncestorWhichIsA("BasePart")
    return p and p.Position
end
-- Berjalan seperti pemain biasa (pathfinding + lompat), tanpa teleport
local PFS = game:GetService("PathfindingService")
local function moveStep(hum, p, limit)
    local done = false
    local c = hum.MoveToFinished:Connect(function() done = true end)
    hum:MoveTo(p)
    local t1 = tick()
    while not done and tick() - t1 < (limit or 4) do task.wait(0.1) end
    c:Disconnect()
end
local function goTo(pos, timeout, near)
    if not pos then return false end
    near = near or 7
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not (hum and root) then return false end
    timeout = timeout or 45
    local t0 = tick()
    for _ = 1, 3 do
        if (root.Position - pos).Magnitude < near or tick() - t0 > timeout then break end
        local path = PFS:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true })
        local ok = pcall(function() path:ComputeAsync(root.Position, pos) end)
        if ok and path.Status == Enum.PathStatus.Success then
            for _, wp in ipairs(path:GetWaypoints()) do
                if tick() - t0 > timeout or (root.Position - pos).Magnitude < near then break end
                if wp.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
                moveStep(hum, wp.Position, 3)
            end
        else
            moveStep(hum, pos, 8)
        end
    end
    task.wait(0.3 + math.random() * 0.4)
    return (root.Position - pos).Magnitude < 10
end
local function firePrompt(p)
    local reach = math.max(3, math.min((p.MaxActivationDistance or 10) - 2, 6))
    goTo(posOf(p.Parent), 40, reach)
    if fireproximityprompt then
        pcall(fireproximityprompt, p)
    else
        pcall(function()
            p.HoldDuration = 0
            p:InputHoldBegin()
            task.wait(0.05)
            p:InputHoldEnd()
        end)
    end
end
local function waitUntil(fn, timeout)
    local t0 = tick()
    while alive() and tick() - t0 < timeout do
        if fn() then return true end
        task.wait(0.25)
    end
    return false
end
local function isPrivate()
    local ok, id = pcall(function() return game.PrivateServerId end)
    return ok and id ~= nil and id ~= ""
end

---------------------------------------------------------------- statistik (points, cash, tas)
local function numericStats()
    local out = {}
    for k, v in pairs(LP:GetAttributes()) do
        if type(v) == "number" then out[k] = v end
    end
    local ls = LP:FindFirstChild("leaderstats")
    if ls then
        for _, d in ipairs(ls:GetChildren()) do
            if d:IsA("IntValue") or d:IsA("NumberValue") then out[d.Name] = d.Value
            elseif d:IsA("StringValue") then out[d.Name] = tonumber((d.Value:gsub("[^%d%.]", ""))) end
        end
    end
    return out
end
local function pick(stats, words)
    for k, v in pairs(stats) do
        local kl = k:lower()
        for _, w in ipairs(words) do
            if kl:find(w) then return v end
        end
    end
end
local function getPoints()
    local v = LP:GetAttribute("TimePoints")
    if type(v) == "number" then return v end
    return pick(numericStats(), { "point" })
end
local function getCash()
    local v = LP:GetAttribute("CashEarned")
    return type(v) == "number" and math.floor(v) or nil
end

local function readBag()
    -- mencari folder isi tas di dalam objek pemain (bentuk data game belum dipastikan)
    local bag = {}
    for _, folderName in ipairs({ "Eggs", "Pets", "Fruits", "Inventory", "Backpack" }) do
        local f = LP:FindFirstChild(folderName)
        if f then
            for _, it in ipairs(f:GetChildren()) do
                local key = folderName .. ": " .. it.Name
                local n = 1
                if it:IsA("IntValue") or it:IsA("NumberValue") then n = it.Value end
                bag[key] = (bag[key] or 0) + n
            end
        end
    end
    return bag
end

local function debugInfo()
    local kids, attrs = {}, {}
    for _, c in ipairs(LP:GetChildren()) do table.insert(kids, c.Name .. " (" .. c.ClassName .. ")") end
    for k, v in pairs(LP:GetAttributes()) do attrs[k] = tostring(v) end
    return { children = kids, attributes = attrs }
end

---------------------------------------------------------------- Firebase
local httpRequest = (syn and syn.request) or request or http_request or (fluxus and fluxus.request)
local R = C.Remote or {}
local fbOn = type(R.Url) == "string" and R.Url ~= "" and type(R.Key) == "string" and #R.Key >= 32
local base = fbOn and (R.Url:gsub("/+$", "") .. "/" .. R.Key .. "/egg") or nil
-- Delta (Android): request() gagal ("Operation was aborted"), tapi game:HttpGet / game:HttpPost jalan.
-- Mode cadangan: GET lewat HttpGet, tulis lewat HttpPost + ?x-http-method-override=PUT/PATCH/DELETE (didukung REST Firebase).
local useAlt = (httpRequest == nil)
local function decodeBody(s)
    if type(s) == "string" and s ~= "" and s ~= "null" then
        local ok2, data = pcall(function() return HttpService:JSONDecode(s) end)
        if ok2 then return true, data end
    end
    return true, nil
end
local function callAlt(method, path, body)
    local url = base .. path .. ".json"
    local json = body ~= nil and HttpService:JSONEncode(body) or "null"
    local ok, res = pcall(function()
        -- HttpGet di Delta menyimpan cache per alamat: tambah penanda unik supaya data selalu terbaru
        if method == "GET" then return game:HttpGet(url .. "?nc=" .. tostring(os.time()) .. tostring(math.random(1000, 9999))) end
        if method == "POST" then return game:HttpPost(url, json, "application/json") end
        return game:HttpPost(url .. "?x-http-method-override=" .. method, json, "application/json")
    end)
    if not ok then return false end
    if type(res) == "string" and res:find('"error"', 1, true) and res:sub(1, 1) == "{" and res:find("Permission", 1, true) then return false end
    return decodeBody(res)
end
local function call(method, path, body)
    if not fbOn then return false end
    if useAlt then return callAlt(method, path, body) end
    local ok, res = pcall(function()
        return httpRequest({
            Url = base .. path .. ".json",
            Method = method,
            Headers = { ["Content-Type"] = "application/json" },
            Body = body ~= nil and HttpService:JSONEncode(body) or nil,
        })
    end)
    if not ok then
        -- request() tidak bisa dipakai di executor ini: pindah ke HttpGet/HttpPost untuk seterusnya
        useAlt = true
        return callAlt(method, path, body)
    end
    if type(res) ~= "table" then return false end
    local code = tonumber(res.StatusCode) or 0
    if code < 200 or code >= 300 then return false end
    return decodeBody(res.Body)
end
local function fbKey(s) return (tostring(s):gsub("[%.%$#%[%]/]", "_")) end
local ME = fbKey(LP.Name)

local lastTeleportError = nil
local function pushState()
    local now = os.time()
    call("PUT", "/index/" .. ME, now)
    if useAlt then
        -- mode HttpPost (Delta): kirim status ringkas, isi besar (stats/tas/debug) sering gagal terkirim
        local short = {}
        for i = 1, math.min(#recentLog, 8) do
            -- hanya huruf ASCII, maks 90 karakter per baris (HttpPost Delta gagal untuk isi tertentu)
            short[i] = tostring(recentLog[i]):gsub("[^%w%s%.:%-]", " "):sub(1, 90)
        end
        local st = {
            name = LP.Name,
            role = C.Role,
            phase = phase,
            jobId = game.JobId,
            placeId = game.PlaceId,
            players = #Players:GetPlayers(),
            points = getPoints(),
            host = "delta",
            updated = now,
        }
        st.log = short
        if call("PUT", "/bots/" .. ME .. "/state", st) then return end
        st.log = nil -- coba lagi tanpa log
        if call("PUT", "/bots/" .. ME .. "/state", st) then return end
        call("PUT", "/bots/" .. ME .. "/state", { role = C.Role, phase = phase, jobId = game.JobId, host = "delta-min", updated = now })
        return
    end
    call("PUT", "/bots/" .. ME .. "/state", {
        name = LP.Name,
        userId = LP.UserId,
        role = C.Role,
        phase = phase,
        private = isPrivate(),
        jobId = game.JobId,
        placeId = game.PlaceId,
        players = #Players:GetPlayers(),
        points = getPoints(),
        cash = getCash(),
        stats = numericStats(),
        bag = readBag(),
        traded = ST.traded == true,
        tradedAt = ST.tradedAt,
        tutorialDone = ST.tutorialDone == true,
        teleportError = lastTeleportError,
        log = recentLog,
        debug = debugInfo(),
        updated = now,
    })
end
local function addTrade(entry)
    entry.t = os.time()
    call("POST", "/bots/" .. ME .. "/trades", entry)
end

local myItemCount -- diisi di bawah (setelah fungsi pet/buah/telur)
-- isi tas untuk web: pet, buah, telur (dikelompokkan per nama) + pet di kandang
local pushInventory
local lastInvSig, lastInvAt = "", 0
local function cleanName(n)
    n = tostring(n or "?")
    if useAlt then n = n:gsub("[^%w%s%+%%%.%-]", " ") end -- Delta: HttpPost gagal untuk karakter tertentu
    return n:sub(1, 80)
end
pushInventory = function()
    local groups = { pets = {}, fruits = {}, eggs = {} }
    for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
        if holder then
            for _, t in ipairs(holder:GetChildren()) do
                if t:IsA("Tool") then
                    local kind = (t:GetAttribute("PetId") ~= nil and "pets") or (t:GetAttribute("Fruit") ~= nil and "fruits")
                        or (t:GetAttribute("EggId") ~= nil and "eggs") or nil
                    if kind then
                        local n = cleanName(t.Name)
                        groups[kind][n] = (groups[kind][n] or 0) + 1
                    end
                end
            end
        end
    end
    local pen = {}
    pcall(function()
        local list = HttpService:JSONDecode(LP:GetAttribute("PenPets") or "[]")
        for _, p in ipairs(list) do
            local n = cleanName(((p.Mutation and p.Mutation ~= "Normal") and (p.Mutation .. " ") or "") .. tostring(p.Species))
            pen[n] = (pen[n] or 0) + 1
        end
    end)
    local function toList(g)
        local out = {}
        for n, c in pairs(g) do table.insert(out, { n = n, c = c }) end
        table.sort(out, function(x, y) return x.c > y.c or (x.c == y.c and x.n < y.n) end)
        return out
    end
    local inv = { pets = toList(groups.pets), fruits = toList(groups.fruits), eggs = toList(groups.eggs), pen = toList(pen),
        role = C.Role, inbox = lastInboxList or {}, inboxN = lastInboxN }
    local sig = HttpService:JSONEncode(inv)
    if sig == lastInvSig and os.time() - lastInvAt < 120 then return end
    inv.t = os.time()
    if call("PUT", "/inv/" .. ME, inv) then lastInvSig, lastInvAt = sig, os.time() end
end
if fbOn then
    task.spawn(function()
        while alive() do
            pcall(pushState)
            if C.Role == "main" then
                -- daftar kecil untuk akun master: di server mana akun utama ini dan berapa points-nya
                pcall(function()
                    local items = 0
                    if myItemCount then pcall(function() items = myItemCount() end) end
                    local bag = 0
                    for _, h in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
                        if h then for _, t in ipairs(h:GetChildren()) do if t:IsA("Tool") and t:GetAttribute("Fruit") ~= nil then bag = bag + 1 end end end
                    end
                    -- prioritas didatangi master: tas buah penuh dan My sales penuh didahulukan
                    local prio = (bag >= 195 and 2 or (bag >= 180 and 1 or 0)) + (lastInboxN >= 30 and 2 or (lastInboxN >= 20 and 1 or 0))
                    call("PUT", "/mains/" .. ME, { jobId = game.JobId, placeId = game.PlaceId, points = getPoints(),
                        items = items, players = #Players:GetPlayers(), wait = mainWaitSince ~= nil, waitSince = mainWaitSince, updated = os.time(),
                        bag = bag, inbox = lastInboxN, prio = prio, ver = EGG_VER })
                end)
            end
            if C.Role == "main" or C.Role == "master" or C.Role == "live" then pcall(pushInventory) end
            task.wait(15)
        end
    end)
    -- perintah dari web
    task.spawn(function()
        while alive() do
            local ok, cmd = call("GET", "/bots/" .. ME .. "/commands")
            if ok and type(cmd) == "table" then
                call("DELETE", "/bots/" .. ME .. "/commands")
                if cmd.retrade then
                    ST.traded = false
                    saveState()
                    log("Web: trade diulang")
                    RUN.retrade = true
                end
            end
            task.wait(5)
        end
    end)
else
    log("Web nonaktif (Remote.Url/Key belum diisi atau executor tanpa request)")
end

TeleportService.TeleportInitFailed:Connect(function(player, result, msg)
    if player == LP then
        lastTeleportError = tostring(result) .. ": " .. tostring(msg)
        log("Teleport gagal: " .. lastTeleportError)
    end
end)

---------------------------------------------------------------- anti AFK
pcall(function()
    local VU = game:GetService("VirtualUser")
    LP.Idled:Connect(function()
        VU:CaptureController()
        VU:ClickButton2(Vector2.new())
    end)
end)

---------------------------------------------------------------- tutorial
-- 28 Des: tutorial ditulis ulang mengikuti tutorial script SDK W Service (yang sudah matang), dengan API executor.
-- Langkah dikendalikan atribut TutorialStep: Chop/Axe/Tree -> Home -> Feed -> Take -> PlaceEgg -> Hatch -> PlacePet
-- -> Upgrade -> Train. Semua jalan kaki biasa (pathfinding), tanpa teleport. BuyHatchPrompt (Robux) tidak disentuh.
local function tutorialHud() return tonumber(LP:GetAttribute("TutorialHud")) or 0 end
local function tradeUnlocked()
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then
            local r = p.Character:FindFirstChild("HumanoidRootPart")
            local tp = r and r:FindFirstChild("TradePrompt")
            if tp and tp:IsA("ProximityPrompt") and tp.Enabled then return true end
        end
    end
    return false
end
local function tutorialFinished() return tutorialHud() >= 3 or tradeUnlocked() end
local function tStep() local s = LP:GetAttribute("TutorialStep") return s ~= nil and tostring(s) or nil end

local function equipAxe()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if char then
        for _, t in ipairs(char:GetChildren()) do
            if t:IsA("Tool") and t.Name:lower():find("axe") then return t.Name end
        end
    end
    local bp = LP:FindFirstChildOfClass("Backpack")
    for _ = 1, 10 do
        if bp then
            for _, t in ipairs(bp:GetChildren()) do
                if t:IsA("Tool") and t.Name:lower():find("axe") then
                    if hum then pcall(function() hum:EquipTool(t) end) end
                    task.wait(0.4)
                    return t.Name
                end
            end
        end
        task.wait(1)
        bp = LP:FindFirstChildOfClass("Backpack")
    end
    return nil
end

local runTutorial
do -- blok: fungsi bantu tutorial tidak ikut dihitung ke batas 200 variabel lokal Luau
local function streamAround(pos) if pos then pcall(function() LP:RequestStreamAroundAsync(pos) end) end end
local function flatDist(a, b) return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude end

-- alat di tas / tangan
local function tIsAxe(t) return t.Name:lower():find("axe") ~= nil end
local function tIsFruit(t) return t:GetAttribute("Fruit") ~= nil end
local function tIsEgg(t) return t:GetAttribute("EggId") ~= nil or (t:GetAttribute("PetId") == nil and t.Name:lower():find("egg") ~= nil) end
local function tIsPet(t)
    if t:GetAttribute("PetId") ~= nil then return true end
    local n = t.Name:lower()
    return not (tIsAxe(t) or tIsFruit(t) or tIsEgg(t) or n == "bat" or n == "trap")
end
local function findTool(pred)
    for _, holder in ipairs({ LP.Character, LP:FindFirstChildOfClass("Backpack") }) do
        if holder then
            for _, t in ipairs(holder:GetChildren()) do
                if t:IsA("Tool") and pred(t) then return t, holder == LP.Character end
            end
        end
    end
end
local function toolList()
    local out = {}
    for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
        if holder then for _, t in ipairs(holder:GetChildren()) do if t:IsA("Tool") then table.insert(out, t.Name) end end end
    end
    return table.concat(out, ", ")
end
local function holdTool(pred, label)
    local t, inHand = findTool(pred)
    if not t then log("Alat tidak ada: " .. label .. " | tas: " .. toolList()) return nil end
    if not inHand then
        local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
        if hum then pcall(function() hum:EquipTool(t) end) end
        task.wait(0.4)
    end
    return t
end
local function unequipAll()
    local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
    if hum then pcall(function() hum:UnequipTools() end) end
end

-- plot & prompt
local function myPlot()
    local plots = workspace:FindFirstChild("Plots")
    local pid = LP:GetAttribute("PlotId")
    return plots and pid and plots:FindFirstChild("Plot" .. tostring(pid)) or nil
end
local function plotCenter()
    local plot = myPlot()
    if not plot then return nil end
    local base = plot:FindFirstChild("Base") or plot
    local s, n = Vector3.zero, 0
    for _, d in ipairs(base:GetDescendants()) do
        if d:IsA("BasePart") then s = s + d.Position n = n + 1 if n >= 60 then break end end
    end
    return n > 0 and s / n or nil
end
local function tutGoBase()
    local Travel = remote("Travel")
    if Travel then pcall(Travel.FireServer, Travel, "Base") task.wait(2.5) end
end
local function atBase()
    local c, r = plotCenter(), LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
    if c and r and flatDist(c, r.Position) > 70 then tutGoBase() end
end
local function promptByName(name, folder)
    local plot = myPlot()
    local root = plot and (folder and plot:FindFirstChild(folder) or plot)
    if not root then return nil end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Name == name then return d end
    end
end
local function promptTexts()
    local plot, out = myPlot(), {}
    if plot then for _, d in ipairs(plot:GetDescendants()) do if d:IsA("ProximityPrompt") then table.insert(out, d.Name .. ":" .. tostring(d.ActionText)) end end end
    return table.concat(out, ", ")
end
local function waitStepChange(from, timeout)
    return waitUntil(function() return tStep() ~= from or tutorialFinished() end, timeout or 8)
end

-- pohon & buah tutorial
local function treeList()
    local out = {}
    local lobby = workspace:FindFirstChild("Lobby")
    local zones = lobby and lobby:FindFirstChild("TreeZones")
    for _, z in ipairs(zones and zones:GetChildren() or {}) do
        local trees = z:FindFirstChild("Trees")
        for _, t in ipairs(trees and trees:GetChildren() or {}) do table.insert(out, t) end
    end
    return out
end
local function tutorialTreePos()
    local v = LP:GetAttribute("TutorialTree")
    if typeof(v) == "Vector3" then return v end
    if v == nil then return nil end
    local a, b, c = tostring(v):match("([%-%d%.e]+)%s*,%s*([%-%d%.e]+)%s*,%s*([%-%d%.e]+)")
    return a and Vector3.new(tonumber(a), tonumber(b), tonumber(c)) or nil
end
local function treeNear(pos)
    -- pohon tutorial milik sendiri punya atribut OnlyFor = UserId
    local best, bd
    for _, t in ipairs(treeList()) do
        local owner = t:GetAttribute("OnlyFor")
        local p = (owner == nil or tonumber(owner) == LP.UserId) and posOf(t) or nil
        if p and owner ~= nil then return t end
        if p and pos then
            local d = flatDist(p, pos)
            if not bd or d < bd then best, bd = t, d end
        end
    end
    return best
end
local function ownFruitPrompts(nearPos)
    -- hanya buah milik sendiri (OnlyFor = UserId); buah orang lain punya BuyPrompt berbayar
    local list = {}
    local gf = workspace:FindFirstChild("GroundFruits")
    for _, fruit in ipairs(gf and gf:GetChildren() or {}) do
        local owner = fruit:GetAttribute("OnlyFor")
        local p = (owner ~= nil and tonumber(owner) == LP.UserId) and posOf(fruit) or nil
        if p and (not nearPos or (p - nearPos).Magnitude < 80) then
            local pr = fruit:FindFirstChildWhichIsA("ProximityPrompt", true)
            if pr then table.insert(list, { pr = pr, d = nearPos and (p - nearPos).Magnitude or 0 }) end
        end
    end
    table.sort(list, function(x, y) return x.d < y.d end)
    return list
end

local tutFelled, tutStartPos = false, nil
do
    local tf = remote("TreeFell")
    if tf and tf:IsA("RemoteEvent") then
        tf.OnClientEvent:Connect(function(_, who) if who == LP then tutFelled = true end end)
    end
end

local function bringHome(treePos)
    -- pungut buah sendiri (jalan mendekat dulu), lalu jalan pulang bertahap sampai step lewat Chop/Home
    if not findTool(tIsFruit) then
        for _ = 1, 6 do
            local list = ownFruitPrompts(treePos)
            if #list > 0 then
                log("Ambil buah tutorial")
                firePrompt(list[1].pr)
                task.wait(0.5)
                break
            end
            task.wait(0.5)
        end
    end
    local target = tutStartPos or plotCenter()
    log("Bawa buah keluar area pohon")
    local t0 = tick()
    while alive() and tick() - t0 < 40 do
        local st = tStep()
        if st ~= nil and st ~= "Chop" and st ~= "Home" then break end
        local r = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
        if target and r then
            local d = Vector3.new(target.X - r.Position.X, 0, target.Z - r.Position.Z)
            if d.Magnitude > 6 then
                local step = d.Unit * math.min(20, d.Magnitude)
                goTo(r.Position + step, 6, 3)
            else
                target = plotCenter()
                task.wait(0.5)
            end
        else
            task.wait(1)
        end
    end
    tutGoBase()
    if tStep() == "Chop" then
        tutFelled = false
        log("Buah belum terbawa, tebang ulang")
    end
end

local function chopTutorialTree()
    if tutFelled then bringHome(nil) return end
    if not findTool(tIsAxe) then log("Axe tidak ada | tas: " .. toolList()) task.wait(3) return end
    local tp = tutorialTreePos()
    local tree
    if tp then
        local function close(t) local q = t and posOf(t) return q ~= nil and flatDist(q, tp) <= 15 end
        tree = treeNear(tp)
        if not close(tree) then
            streamAround(tp)
            tree = treeNear(tp)
            if not close(tree) then
                log("Jalan ke area pohon tutorial")
                goTo(tp + Vector3.new(0, 0, 8), 45, 10)
                tree = treeNear(tp)
            end
        end
    else
        tree = treeNear(nil)
    end
    if not tree then log("Pohon tutorial tidak ketemu") task.wait(3) return end
    local p = posOf(tree)
    local TreeChop = remote("TreeChop")
    if not TreeChop then log("Remote TreeChop tidak ada") task.wait(3) return end
    tutStartPos = tutStartPos or (LP.Character and LP.Character:FindFirstChild("HumanoidRootPart") and LP.Character.HumanoidRootPart.Position)
    log("Tebang " .. tree.Name)
    holdTool(tIsAxe, "axe")
    goTo(p, 45, 6)
    local before = tStep()
    local t0, n = tick(), 0
    while alive() and tick() - t0 < 30 and not tutFelled and tStep() == before do
        n = n + 1
        pcall(TreeChop.FireServer, TreeChop, tree)
        if n % 4 == 0 and #ownFruitPrompts(p) > 0 then tutFelled = true break end
        task.wait(0.45 + math.random() * 0.2)
    end
    if not tree.Parent or tStep() ~= before then tutFelled = true end
    if tutFelled then bringHome(p) end
end

-- kandang (pen): di balik pagar Enclosure, pintunya di antara dua GatePost
local placeGood = nil
local function penPoints()
    local plot = myPlot()
    if not plot then return {} end
    local base = plot:FindFirstChild("Base")
    local enc = base and base:FindFirstChild("Enclosure")
    local spawnP = plot:FindFirstChild("Spawn")
    if not enc then return {} end
    local s, n = Vector3.zero, 0
    for _, c in ipairs(enc:GetChildren()) do
        if c.Name == "GatePost" and c:IsA("BasePart") then s = s + c.Position n = n + 1 end
    end
    if n == 0 then return {} end
    local gate = s / n
    local sp = (spawnP and posOf(spawnP)) or plotCenter()
    if not sp then return {} end
    local dir = Vector3.new(gate.X - sp.X, 0, gate.Z - sp.Z)
    if dir.Magnitude < 1 then return {} end
    dir = dir.Unit
    local side = Vector3.new(-dir.Z, 0, dir.X)
    local y = sp.Y + 3
    local g = Vector3.new(gate.X, y, gate.Z)
    local out = { g - dir * 6 }
    for _, d in ipairs({ 12, 20, 30, 40 }) do table.insert(out, g + dir * d) end
    for _, k in ipairs({ -15, 15 }) do table.insert(out, g + dir * 20 + side * k) end
    return out
end
-- klik dengan alat di tangan ke titik di dalam kandang ("Go to your pen to drop it")
local VIM = nil
pcall(function() VIM = game:GetService("VirtualInputManager") end)
local function clickAt(tool, worldPos)
    local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
    if hum then pcall(function() hum.TargetPoint = worldPos end) end
    local cam = workspace.CurrentCamera
    local clicked = false
    local guiWas = gui.Enabled
    gui.Enabled = false -- panel jangan menghalangi klik
    if VIM and cam then
        pcall(function()
            local old = cam.CFrame
            cam.CFrame = CFrame.lookAt(worldPos + Vector3.new(0, 18, 10), worldPos)
            task.wait(0.05)
            local v, onScreen = cam:WorldToViewportPoint(worldPos)
            if onScreen then
                VIM:SendMouseMoveEvent(v.X, v.Y, game)
                task.wait(0.03)
                VIM:SendMouseButtonEvent(v.X, v.Y, 0, true, game, 1)
                task.wait(0.05)
                VIM:SendMouseButtonEvent(v.X, v.Y, 0, false, game, 1)
                clicked = true
            end
            task.wait(0.1)
            cam.CFrame = old
        end)
    end
    if not clicked then pcall(function() tool:Activate() end) end
    gui.Enabled = guiWas
end
local function placeTool(pred, label, step)
    local tool = holdTool(pred, label)
    if not tool then task.wait(2) return end
    local pts = penPoints()
    if #pts == 0 then log("Kandang (Enclosure) tidak ketemu") task.wait(3) return end
    if placeGood then table.insert(pts, 2, placeGood) end
    for i, p in ipairs(pts) do
        if not alive() or tStep() ~= step then break end
        streamAround(p)
        goTo(p, 30, 3)
        if i > 1 then
            tool = holdTool(pred, label)
            if tool then clickAt(tool, p - Vector3.new(0, 3, 0)) end
            if waitStepChange(step, 3) then
                placeGood = p
                log(label .. " ditaruh di kandang (titik " .. i .. ")")
                return
            end
        end
    end
    log(label .. " belum tertaruh, coba lagi")
end

local tutTrainUpgraded, lastTrainUp, trainUps, trainSide = false, 0, 0, 0
runTutorial = function()
    if tutorialFinished() then return true end
    setPhase("tutorial", "Tutorial")
    local conns = {}
    local nt = remote("Notify")
    if nt and nt:IsA("RemoteEvent") then
        table.insert(conns, nt.OnClientEvent:Connect(function(msg) if type(msg) == "string" then log("Game: " .. msg:sub(1, 70)) end end))
    end
    local function fire(name, ...) local r = remote(name) if r and r:IsA("RemoteEvent") then pcall(r.FireServer, r, ...) return true end log("Remote " .. name .. " tidak ada") return false end
    local t0, last, since = tick(), "?", tick()
    while alive() and not tutorialFinished() and tick() - t0 < 900 do
        local st = tStep()
        if st ~= last then
            log("TutorialStep = " .. tostring(st) .. ", HUD " .. tutorialHud())
            last, since = st, tick()
            setPhase("tutorial", "Tutorial: " .. tostring(st or "mulai"))
        end
        if st == nil or st == "Chop" or st == "Axe" or st == "Tree" then
            chopTutorialTree()
        elseif st == "Home" then
            bringHome(nil)
        elseif st == "Feed" then
            atBase()
            local pr = promptByName("EggPrompt", "Incubators")
            if pr then
                holdTool(tIsFruit, "buah")
                firePrompt(pr)
            else
                log("EggPrompt tidak ada: " .. promptTexts())
                task.wait(2)
            end
            waitStepChange("Feed", 8)
        elseif st == "Take" then
            atBase()
            unequipAll()
            task.wait(0.3)
            local pr = promptByName("EggPrompt", "Incubators")
            if pr then firePrompt(pr) else task.wait(2) end
            waitStepChange("Take", 10)
        elseif st == "PlaceEgg" then
            atBase()
            placeTool(tIsEgg, "Telur", "PlaceEgg")
        elseif st == "Hatch" then
            atBase()
            local pr = promptByName("HatchPrompt", "Eggs") or promptByName("HatchPrompt")
            if not pr then
                local p = placeGood or penPoints()[1]
                if p then streamAround(p) goTo(p, 30, 4) task.wait(1) end
                pr = promptByName("HatchPrompt", "Eggs") or promptByName("HatchPrompt")
            end
            if pr then firePrompt(pr) else log("HatchPrompt tidak ada: " .. promptTexts()) task.wait(2) end
            waitStepChange("Hatch", 6)
        elseif st == "PlacePet" then
            atBase()
            placeTool(tIsPet, "Pet", "PlacePet")
        elseif st == "Upgrade" then
            fire("TrainUpgrade")
            waitStepChange("Upgrade", 6)
        elseif st == "Train" then
            if not tutTrainUpgraded then
                tutTrainUpgraded = true
                log("Upgrade Training")
                fire("TrainUpgrade")
                task.wait(1.5)
            end
            local plot = myPlot()
            local base = plot and plot:FindFirstChild("Base")
            local tr = base and base:FindFirstChild("Training")
            local tlog = tr and tr:FindFirstChild("TrainingLog")
            if tlog then
                unequipAll()
                local lp = posOf(tlog)
                if lp then
                    -- coba dari 4 sisi bergantian (satu sisi bisa terhalang dinding)
                    trainSide = trainSide % 4 + 1
                    local o = ({ Vector3.new(0, 0, 4), Vector3.new(4, 0, 0), Vector3.new(0, 0, -4), Vector3.new(-4, 0, 0) })[trainSide]
                    streamAround(lp)
                    goTo(lp + o, 30, 2.5)
                end
                for _ = 1, 6 do
                    fire("TrainHit", tlog)
                    task.wait(0.4)
                    if tStep() ~= "Train" or tutorialFinished() then break end
                end
                if tStep() == "Train" and tick() - lastTrainUp > 60 and trainUps < 3 then
                    lastTrainUp, trainUps = tick(), trainUps + 1
                    log("Upgrade Training lagi | TrainingLevel " .. tostring(LP:GetAttribute("TrainingLevel")))
                    fire("TrainUpgrade")
                    task.wait(1.5)
                end
            else
                log("TrainingLog tidak ada")
                task.wait(3)
            end
        else
            log("TutorialStep tidak dikenal: " .. tostring(st) .. " | prompt: " .. promptTexts())
            task.wait(3)
        end
        if tick() - since > 90 then
            log("Macet di " .. tostring(st) .. " | tas: " .. toolList() .. " | prompt: " .. promptTexts())
            since = tick()
        end
        task.wait()
    end
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    log("TutorialHud = " .. tostring(tutorialHud()))
    return tutorialFinished()
end
end -- akhir blok tutorial

---------------------------------------------------------------- trade
local Trade = remote("Trade")
local tState, tClosed, tDone = nil, false, false
local lastTradeAt = 0
local function allowedSender(userId)
    local list = C.AcceptFrom
    if type(list) ~= "table" or #list == 0 then return true end
    local p = Players:GetPlayerByUserId(userId)
    if not p then return false end
    for _, n in ipairs(list) do
        if tostring(n):lower() == p.Name:lower() then return true end
    end
    return false
end
if Trade then
    Trade.OnClientEvent:Connect(function(kind, data, extra)
        lastTradeAt = os.time()
        if kind == "state" and type(data) == "table" then tState = data
        elseif kind == "closed" then tClosed = true; tState = nil
        elseif kind == "requested" and tonumber(data) and (C.Role == "master" or C.Role == "live") then
            -- master: hanya terima dari akun utama (role "main"); live: hanya terima dari master (28 Des)
            local wantRole = C.Role == "live" and "master" or "main"
            task.spawn(function()
                local p = Players:GetPlayerByUserId(data)
                local ok, r = false, nil
                if p then ok, r = call("GET", "/bots/" .. fbKey(p.Name) .. "/state/role") end
                if ok and r == wantRole then
                    log("Master: terima request dari akun utama " .. p.Name)
                    task.wait(0.3)
                    pcall(Trade.FireServer, Trade, "answer", data, true)
                else
                    log("Master: abaikan request dari " .. (p and p.Name or tostring(data)))
                end
            end)
        elseif kind == "requested" and tonumber(data) then
            local p = Players:GetPlayerByUserId(data)
            if allowedSender(data) then
                log("Terima request trade dari " .. (p and p.Name or tostring(data)))
                task.wait(0.3)
                pcall(Trade.FireServer, Trade, "answer", data, true)
            else
                log("Abaikan request dari " .. (p and p.Name or tostring(data)))
            end
        end
    end)
end
do
    local N = remote("Notify")
    if N then
        N.OnClientEvent:Connect(function(msg)
            if type(msg) ~= "string" then return end
            local m = msg:lower()
            if m:find("trade") then log("Game: " .. msg) end
            if m:find("trade done") then tDone = true end if m:find("%f[%a]full%f[%A]") or m:find("no room") or m:find("no space") then fullSeenAt = os.time() if m:find("fruit") then fruitFullUntil = os.time() + 600 else masterFullUntil = os.time() + 600 end log("Game: " .. msg) end
        end)
    end
end

local function findPlayer(name)
    local want = tostring(name):lower()
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Name:lower() == want or p.DisplayName:lower() == want then return p end
    end
end

-- pet di tas (Tool dengan atribut PetId); pet yang ada di kandang tidak ikut
local function myPetIds()
    local ids = {}
    for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
        if holder then
            for _, t in ipairs(holder:GetChildren()) do
                local id = t:IsA("Tool") and t:GetAttribute("PetId")
                if id ~= nil then table.insert(ids, tostring(id)) end
            end
        end
    end
    return ids
end
-- buah di tas (Tool dengan atribut Fruit); game menerima Tool-nya langsung di daftar fruits
local function myFruitTools()
    local list = {}
    for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
        if holder then
            for _, t in ipairs(holder:GetChildren()) do
                if t:IsA("Tool") and t:GetAttribute("Fruit") ~= nil then table.insert(list, t) end
            end
        end
    end
    return list
end

-- telur di tas (Tool dengan atribut EggId)
local function myEggTools()
    local list = {}
    for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
        if holder then
            for _, t in ipairs(holder:GetChildren()) do
                if t:IsA("Tool") and t:GetAttribute("EggId") ~= nil then table.insert(list, t) end
            end
        end
    end
    return list
end
local noPetsUntil = 0
local rejectedItems = setmetatable({}, { __mode = "k" }) -- Tool yang ditolak game, tidak dicoba lagi
local ITEM_FILTER = nil -- 28 Des: kalau diisi, myItems() hanya mengambil buah yang lolos filter ini (master -> live)
-- semua barang yang bisa dikirim: { kind, value(s), tool }
-- MODE BUAH SAJA (default): akun utama tidak kirim points/pet/telur/cokelat ke master,
-- dan baru datang ke master kalau punya buah minimal Nebula (Nebula/Divine/Glitched) atau Quantum Berry >= 100 Ud.
-- Barang ke master: hanya buah (pet/telur/cokelat tidak). Points dikirim lagi (23 Des), tiap akun utama
-- menyisakan MainKeep points (default 50.000). Matikan kirim points dengan SendPoints = false.
local FRUIT_ONLY = C.SendPets ~= true
local SEND_PTS = C.SendPoints ~= false -- 27 Des: akun main kirim points lagi; matikan dengan SendPoints = false
local MAIN_KEEP = tonumber(C.MainKeep) or 50000
-- 27 Des: saldo tiap master dijaga maksimal MasterCap (30.000). Akun main hanya mengirim kekurangannya,
-- dan baru datang khusus untuk points kalau kekurangannya minimal PtsTrip (5.000). Master yang belum
-- melaporkan saldonya (script lama) tidak dikirimi points.
local MASTER_CAP = tonumber(C.MasterCap) or 30000
local PTS_TRIP = tonumber(C.PtsTrip) or 5000
local SEND_RULE, sendRuleAt = nil, 0 -- aturan kirim dari /sendrule (lihat di bawah); points = false -> tidak kirim points
local function ptsFor(mi, pts)
    if SEND_RULE and SEND_RULE.points == false then return 0 end
    local mp = mi and tonumber(mi.points)
    if not SEND_PTS or not mp then return 0 end
    return math.max(0, math.min(pts - MAIN_KEEP, MASTER_CAP - mp))
end
local sendPtsLimit = nil -- dipakai sendPoints: jumlah points maksimal untuk master yang sedang dituju
local PREMIUM_MUTS = { "Nebula", "Divine", "Glitched" }
-- buah kebun (inkubator): hanya Gravity Papaya, dipanen di 5 Dd (5e39). Quantum Berry tidak ditanam lagi;
-- Quantum Berry yang masih di pot langsung diambil (25 Des), yang >= 100 Ud tetap dikirim ke master.
-- di bawah batas itu buah ini tidak pernah dikirim ke master (stok pot); yang sudah lewat batas dikirim.
local GARDEN_MAIN = tostring(C.GardenBuy or "Gravity Papaya")
local GARDEN_NEED = { [GARDEN_MAIN] = tonumber(C.GPMinXP) or 2e39 } -- 28 Des: panen rata di 2 Dd
local QB_RIPE = tonumber(C.QBMinXP) or 1e38
local function gardenNeed(name) return GARDEN_NEED[tostring(name or "")] end
-- 28 Des: Gravity Papaya di tas >= 1 Dd = hasil panen (dikirim, tidak ditanam lagi); < 1 Dd = bibit untuk pot.
local GP_STOCK_MAX = tonumber(C.GPStockMax) or 1e39
local function isGardenStock(t) local need = gardenNeed(t:GetAttribute("Fruit")) return need ~= nil and (tonumber(t:GetAttribute("XP")) or 0) < math.min(need, GP_STOCK_MAX) end
local function isPremiumFruit(t)
    local s = t.Name .. " " .. tostring(t:GetAttribute("Mutation") or "")
    for _, m in ipairs(PREMIUM_MUTS) do if s:find(m, 1, true) then return true end end
    if t:GetAttribute("Fruit") == "Quantum Berry" and (tonumber(t:GetAttribute("XP")) or 0) >= QB_RIPE then return true end
    local need = gardenNeed(t:GetAttribute("Fruit"))
    return need ~= nil and (tonumber(t:GetAttribute("XP")) or 0) >= math.min(need, GP_STOCK_MAX)
end
local BAG_FULL = tonumber(C.BagFull) or 180 -- tas buah akun main maks 200: mulai setor ke master dari angka ini
-- 28 Des: ATURAN KIRIM dari Firebase /sendrule/<role> (main = main ke master, master = master ke live).
-- Kalau aturan ada (dan on ~= false), hanya buah yang cocok yang dikirim, dan akun hanya berangkat setor
-- kalau punya buah yang cocok. Isi aturan (semua opsional):
--   minXP = 1e39 (XP minimal), minGiant = 1000 (Giant % minimal), muts = {"Glitched","Divine"} (ada salah satu),
--   names = {"Gravity Papaya"} (nama buah), match = "all" (semua syarat) / "any" (salah satu),
--   sort = "xp" (XP terbesar duluan) / "giant" (Giant % terbesar duluan) / "rarity" (bawaan)
-- Kosongkan /sendrule/<role> untuk kembali ke aturan bawaan. Dibaca ulang tiap 60 detik.
local function giantOf(t)
    local g = tonumber(t:GetAttribute("Giant")) if g then return g end
    return tonumber(t.Name:match("Giant%s*%+?(%d+)%%")) or 0
end
local function refreshSendRule()
    if os.time() - sendRuleAt < 60 then return SEND_RULE end
    sendRuleAt = os.time()
    local ok, r = call("GET", "/sendrule/" .. tostring(C.Role))
    if ok then
        local old = SEND_RULE
        SEND_RULE = (type(r) == "table" and r.on ~= false) and r or nil
        if (old == nil) ~= (SEND_RULE == nil) then log(SEND_RULE and "Aturan kirim aktif dari web" or "Aturan kirim dimatikan, kembali ke bawaan") end
    end
    return SEND_RULE
end
local function ruleMatch(t, r)
    if t:GetAttribute("Fruit") == nil then return false end
    local conds = {}
    if tonumber(r.minXP) then table.insert(conds, (tonumber(t:GetAttribute("XP")) or 0) >= tonumber(r.minXP)) end
    if tonumber(r.minGiant) then table.insert(conds, giantOf(t) >= tonumber(r.minGiant)) end
    if tonumber(r.maxXP) then table.insert(conds, (tonumber(t:GetAttribute("XP")) or 0) < tonumber(r.maxXP)) end
    if type(r.onlyMuts) == "table" and #r.onlyMuts > 0 then
        -- semua mutasi buah harus ada di daftar ini (minimal satu); "Normal" diabaikan
        local okSet, any, allIn = {}, false, true
        for _, m in ipairs(r.onlyMuts) do okSet[tostring(m)] = true end
        for part in tostring(t:GetAttribute("Mutation") or ""):gmatch("[^+,]+") do
            part = part:match("^%s*(.-)%s*$")
            if part ~= "" and part ~= "Normal" then any = true if not okSet[part] then allIn = false end end
        end
        table.insert(conds, any and allIn)
    end
    if type(r.muts) == "table" and #r.muts > 0 then
        local hit, txt = false, t.Name .. " " .. tostring(t:GetAttribute("Mutation") or "")
        for _, m in ipairs(r.muts) do if txt:find(tostring(m), 1, true) then hit = true break end end
        table.insert(conds, hit)
    end
    if type(r.names) == "table" and #r.names > 0 then
        local hit, f = false, tostring(t:GetAttribute("Fruit"))
        for _, m in ipairs(r.names) do if f == tostring(m) then hit = true break end end
        table.insert(conds, hit)
    end
    if #conds == 0 then return false end
    if r.match == "any" then for _, c in ipairs(conds) do if c then return true end end return false end
    for _, c in ipairs(conds) do if not c then return false end end
    return true
end
local function hasPremiumFruit()
    if os.time() < fruitFullUntil then return false end
    local rule = refreshSendRule()
    if rule then
        for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
            if holder then for _, t in ipairs(holder:GetChildren()) do
                if t:IsA("Tool") and not rejectedItems[t] and ruleMatch(t, rule) then return true end
            end end
        end
        return false
    end
    local total, sendable = 0, 0
    for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
        if holder then
            for _, t in ipairs(holder:GetChildren()) do
                if t:IsA("Tool") and t:GetAttribute("Fruit") ~= nil then
                    total = total + 1
                    if not rejectedItems[t] then
                        if isPremiumFruit(t) then return true end
                        if not isGardenStock(t) then sendable = sendable + 1 end
                    end
                end
            end
        end
    end
    -- tas hampir penuh: setor buah selain Quantum Berry ke master supaya ada ruang lagi
    return total >= BAG_FULL and sendable > 0
end
-- 27 Des: barang paling langka dikirim duluan. Mutasi diurutkan dari yang paling umum (Shiny) sampai
-- paling langka (Glitched/Jolly/Aurora); skor = mutasi tertinggi, lalu jumlah mutasi, lalu Giant %.
-- Buah kebun yang sudah matang (Gravity Papaya >= 5 Dd, Quantum Berry >= 100 Ud) disetarakan dengan Nebula.
local MUT_RANK = {}
for i, m in ipairs({ "Shiny", "Wet", "Bloom", "Electric", "Chocolate", "Gold", "Toxic", "Candy Cane", "Diamond",
    "Rainbow", "Volcanic", "Dark Matter", "Frozen", "Void", "Astral", "Nebula", "Divine", "Glitched", "Jolly", "Aurora" }) do
    MUT_RANK[m] = i
end
local function rarityScore(t)
    local best, n = 0, 0
    local mut = tostring(t:GetAttribute("Mutation") or "")
    for part in mut:gmatch("[^+,]+") do
        part = part:match("^%s*(.-)%s*$")
        if part ~= "" and part ~= "Normal" then
            n = n + 1
            best = math.max(best, MUT_RANK[part] or 0)
        end
    end
    if t:GetAttribute("Fruit") ~= nil and isPremiumFruit(t) then best = math.max(best, MUT_RANK.Nebula) end
    local giant = math.clamp(tonumber(t:GetAttribute("Giant")) or 0, 0, 1000)
    return best * 100000 + n * 1000 + giant
end
local function itemScore(t)
    local r = SEND_RULE
    if r and r.sort == "xp" then return tonumber(t:GetAttribute("XP")) or 0 end
    if r and r.sort == "giant" then return giantOf(t) * 1e7 + rarityScore(t) end
    return rarityScore(t)
end
local function myItems() local keptSpare = 0 -- Quantum Berry < 100 Ud tidak pernah dikirim (stok inkubator); yang >= 100 Ud dikirim ke master
    local list = {}
    for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
        if holder then
            for _, t in ipairs(holder:GetChildren()) do
                if t:IsA("Tool") and not rejectedItems[t] then
                    local pid, eid = t:GetAttribute("PetId"), t:GetAttribute("EggId")
                    if ITEM_FILTER then if t:GetAttribute("Fruit") ~= nil and ITEM_FILTER(t) then table.insert(list, { "fruit", t, t, itemScore(t) }) end
                    elseif SEND_RULE and C.Role == "main" then if ruleMatch(t, SEND_RULE) then table.insert(list, { "fruit", t, t, itemScore(t) }) end
                    elseif FRUIT_ONLY and t:GetAttribute("Fruit") == nil then -- mode buah saja: pet/telur tidak dikirim
                    elseif pid ~= nil then table.insert(list, { "pet", tostring(pid), t, rarityScore(t) })
                    elseif t:GetAttribute("Fruit") ~= nil and os.time() >= fruitFullUntil then if isGardenStock(t) then keptSpare = keptSpare + 1 else table.insert(list, { "fruit", t, t, rarityScore(t) }) end
                    elseif eid ~= nil then table.insert(list, { "egg", tostring(eid), t, rarityScore(t) }) end
                end
            end
        end
    end
    -- pet dulu, lalu telur, lalu buah; di dalam tiap jenis yang paling langka duluan
    local order = { pet = 1, egg = 2, fruit = 3 }
    table.sort(list, function(x, y)
        if order[x[1]] ~= order[y[1]] then return order[x[1]] < order[y[1]] end
        return (x[4] or 0) > (y[4] or 0)
    end)
    return list
end
myItemCount = function()
    if os.time() < (noPetsUntil or 0) then return 0 end
    local ok, n = pcall(function() return #myItems() end)
    return ok and n or 0
end

local function sendPoints(target, withPets, itemsOnly, skipItems)
    local amount
    if C.Points == "all" then
        local bal = getPoints()
        if not bal then
            log("Saldo points tidak terbaca, isi Points dengan angka")
            return false, "saldo tidak terbaca"
        end
        local keep = tonumber(C.KeepPoints) or 0
        if C.Role == "main" then keep = math.max(keep, MAIN_KEEP) end
        amount = math.floor(bal - keep)
        if C.Role == "main" then amount = math.min(amount, sendPtsLimit or 0) end
    else
        amount = math.floor(tonumber(C.Points) or 0)
    end
    if itemsOnly then amount = 0 end
    local items = (withPets and not skipItems) and myItems() or {}
    if amount < 0 then amount = 0 end
    if amount <= 0 and #items == 0 and not (withPets and (tonumber(LP:GetAttribute("Chocolate")) or 0) > 0) then return false, "points kosong" end

    local function targetDist()
        local tr = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
        local me = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
        if not (tr and me) then return math.huge, tr end
        return (tr.Position - me.Position).Magnitude, tr
    end
    if withPets then
        -- ke master: diam dan tunggu master yang mendekat (supaya tidak saling kejar);
        -- kalau master tidak datang dalam 25 detik, jalan sendiri ke master
        if not waitUntil(function() return targetDist() < 9 end, 25) then
            for _ = 1, 3 do
                local d, tr = targetDist()
                if d < 9 or not tr then break end
                goTo(tr.Position, 25, 5)
            end
        end
    else
        local tr = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
        if tr then goTo(tr.Position) end
    end
    tClosed, tDone = false, false
    if tState and tState.partner == target.UserId then
        log("Trade dari " .. target.Name .. " sudah terbuka")
    else
        tState = nil
        log("Request trade ke " .. target.Name)
        pcall(Trade.FireServer, Trade, "request", target.UserId)
    end
    if not waitUntil(function() return tState ~= nil and tState.partner == target.UserId end, 30) then
        return false, "request tidak diterima"
    end
    local choc = (withPets and not FRUIT_ONLY) and math.floor(tonumber(LP:GetAttribute("Chocolate")) or 0) or 0 local offer = { pets = {}, chocolate = choc, fruits = {}, points = amount, eggs = {} }
    local pets, fruits, eggs = {}, {}, {}
    if #items > 0 then
        -- game: maksimal 8 barang (pet + buah + telur) per trade
        local MAX_ITEMS = 8
        local function build(list)
            local p, f, e = {}, {}, {}
            for _, it in ipairs(list) do
                if it[1] == "pet" then table.insert(p, it[2])
                elseif it[1] == "egg" then table.insert(e, it[2])
                else table.insert(f, it[2]) end
            end
            return p, f, e
        end
        local function counted()
            local mine = tState and type(tState.mine) == "table" and tState.mine or {}
            local np = type(mine.pets) == "table" and #mine.pets or 0
            local nf = type(mine.fruits) == "table" and #mine.fruits or 0
            local ne = type(mine.eggs) == "table" and #mine.eggs or 0
            return np + nf + ne
        end
        local function tryOffer(list)
            offer.pets, offer.fruits, offer.eggs = build(list)
            pcall(Trade.FireServer, Trade, "offer", offer)
            return waitUntil(function() return counted() >= #list end, 2)
        end
        local batch = {}
        for i = 1, math.min(MAX_ITEMS, #items) do batch[i] = items[i] end
        local accepted = {}
        if tryOffer(batch) then
            accepted = batch
        else
            -- ada yang ditolak: coba satu per satu, yang ditolak dilewati dan tidak dicoba lagi
            local fails = 0
            for _, it in ipairs(items) do
                if #accepted >= MAX_ITEMS or fails >= 12 or tClosed then break end
                local try = table.clone(accepted)
                table.insert(try, it)
                local got = tryOffer(try)
                if not got and it[1] == "egg" then
                    try[#try] = { "egg", it[3], it[3] } -- telur sebagai Tool
                    got = tryOffer(try)
                end
                if got then
                    accepted = try
                else
                    if os.time() - fullSeenAt < 5 then masterFullUntil = os.time() + 600 log("Tas master penuh, pet/buah/telur ditunda 10 menit") break end rejectedItems[it[3]] = true
                    fails = fails + 1
                    log("Ditolak game: " .. tostring(it[3] and it[3].Name))
                end
            end
        end
        pets, fruits, eggs = build(accepted)
        offer.pets, offer.fruits, offer.eggs = pets, fruits, eggs
        if amount <= 0 and #accepted == 0 and choc <= 0 then
            pcall(Trade.FireServer, Trade, "cancel")
            return false, "pet/buah/telur tidak bisa ditawarkan"
        end
    end
    log("Trade terbuka, tawarkan " .. amount .. " points" .. (#pets > 0 and (" + " .. #pets .. " pet") or "") .. (#fruits > 0 and (" + " .. #fruits .. " buah") or "") .. (#eggs > 0 and (" + " .. #eggs .. " telur") or ""))
    pcall(Trade.FireServer, Trade, "offer", offer)
    task.wait(0.6)
    pcall(Trade.FireServer, Trade, "ready", true, { chocolate = choc, points = amount })
    local t0, lastReady = tick(), tick()
    while alive() and not tClosed and not tDone and tick() - t0 < 120 do
        if tState and not tState.readyMine and tick() - lastReady > 3 then
            lastReady = tick()
            pcall(Trade.FireServer, Trade, "offer", offer)
            task.wait(0.4)
            pcall(Trade.FireServer, Trade, "ready", true, { chocolate = choc, points = amount })
        end
        task.wait(0.3)
    end
    waitUntil(function() return tDone end, 3)
    if tDone then return true, amount, #pets + #fruits + #eggs end
    return false, "trade tertutup tanpa selesai"
end

---------------------------------------------------------------- pindah server
local function parseLink(link)
    link = tostring(link or "")
    local code = link:match("privateServerLinkCode=([%w%-_]+)")
    if code then return code, "linkCode" end
    code = link:match("[?&]code=([%w%-_]+)")
    if code then return code, "shareCode" end
    if link:match("^[%w%-_]+$") and #link > 10 then return link, "raw" end
    return nil
end

local function mainServerInfo()
    local ok, st = call("GET", "/bots/" .. fbKey(C.MainUser) .. "/state")
    if ok and type(st) == "table" and st.jobId and st.updated and os.time() - st.updated < 90 then
        return st
    end
end

local function tryJoinPrivate()
    local code, kind = parseLink(C.PrivateLink)
    lastTeleportError = nil
    -- cara 1: kode dari link private server
    if code then
        local ok, err = pcall(function()
            TeleportService:TeleportToPrivateServer(game.PlaceId, code, { LP })
        end)
        if ok then
            log("Teleport ke private server (" .. kind .. ")...")
            task.wait(12)
            if isPrivate() then return true end
        else
            lastTeleportError = "link: " .. tostring(err)
            log("Cara link ditolak: " .. tostring(err):sub(1, 90))
        end
    end
    -- cara 2: ikut server akun utama (JobId dari web)
    local info = mainServerInfo()
    if info and info.private then
        log("Ikut server " .. C.MainUser .. "...")
        local ok, err = pcall(function()
            TeleportService:TeleportToPlaceInstance(info.placeId or game.PlaceId, info.jobId, LP)
        end)
        if not ok then
            lastTeleportError = "jobId: " .. tostring(err)
            log("Ikut akun utama gagal: " .. tostring(err):sub(1, 90))
        end
        task.wait(12)
    elseif not code then
        log("PrivateLink kosong dan akun utama belum melapor dari private server")
    end
    return isPrivate()
end

local function goPublic()
    setPhase("ke_public", "Pindah ke public")
    while alive() and isPrivate() do
        log("Teleport ke public server...")
        pcall(function() TeleportService:Teleport(game.PlaceId, LP) end)
        task.wait(20)
    end
end

---------------------------------------------------------------- alur utama
local function senderFlow()
    while alive() do
        RUN.retrade = false
        if not ST.traded then
            if tutorialFinished() then ST.tutorialDone = true saveState() end
            if C.Tutorial and not ST.tutorialDone then
                local ok = runTutorial()
                local attempt = 1
                -- trade baru terbuka setelah tutorial selesai, jadi ulangi sampai selesai
                while alive() and not ok do
                    attempt = attempt + 1
                    log("Tutorial belum selesai, ulang (" .. attempt .. ")")
                    task.wait(10)
                    ok = runTutorial()
                end
                if ok then
                    ST.tutorialDone = true
                    saveState()
                    log("Tutorial selesai")
                end
            end
            if not alive() then return end

            if C.JoinMode == "private" and not isPrivate() then
                setPhase("join_private", "Masuk private server")
                while alive() and not isPrivate() do
                    if tryJoinPrivate() then break end
                    log("Belum masuk, ulang 15 detik lagi")
                    task.wait(15)
                end
            end
            if not alive() then return end

            setPhase("ready", "Siap, menunggu " .. C.MainUser)
            if not Trade then log("Remote Trade tidak ditemukan") return end
            while alive() and not ST.traded do
                local target = findPlayer(C.MainUser)
                if not target then
                    setPhase("ready", "Siap, menunggu " .. C.MainUser)
                    task.wait(3)
                else
                    setPhase("trading", "Trade ke " .. C.MainUser)
                    local ok, res = sendPoints(target)
                    if ok then
                        ST.traded, ST.tradedAt, ST.tutorialDone = true, os.time(), true
                        saveState()
                        log("BERHASIL kirim " .. res .. " points")
                        notify("Trade selesai: " .. res .. " points")
                        addTrade({ to = target.Name, points = res, ok = true })
                        pcall(pushState)
                    else
                        log("Trade gagal: " .. tostring(res) .. ", ulang")
                        addTrade({ to = target.Name, ok = false, reason = tostring(res) })
                        if res == "points kosong" then
                            ST.traded = true -- tidak ada yang bisa dikirim, lanjut AFK
                            saveState()
                        end
                        task.wait(5)
                    end
                end
            end
        end
        if not alive() then return end
        if C.JoinMode == "private" and isPrivate() then goPublic() end
        setPhase("afk", "AFK di public server")
        log("AFK (anti-AFK aktif)")
        while alive() and not RUN.retrade do task.wait(2) end
    end
end

-- auto-ready aman untuk semua akun: hanya ready kalau menerima barang dan tidak memberi apa pun
local function hasStuff(t)
    if type(t) ~= "table" then return false end
    if (tonumber(t.points) or 0) > 0 or (tonumber(t.chocolate) or 0) > 0 then return true end
    for _, k in ipairs({ "pets", "eggs", "fruits" }) do
        if type(t[k]) == "table" and next(t[k]) ~= nil then return true end
    end
    return false
end
if Trade then
    task.spawn(function()
        local lastReady = 0
        while alive() do
            local st = tState
            if st and st.partner and not st.readyMine and tick() - lastReady > 2
                and hasStuff(st.theirs) and not hasStuff(st.mine) then
                lastReady = tick()
                local partner = Players:GetPlayerByUserId(st.partner)
                local pts = type(st.theirs) == "table" and tonumber(st.theirs.points) or 0
                log("Menerima barang dari " .. (partner and partner.Name or tostring(st.partner)) .. ", ready")
                pcall(Trade.FireServer, Trade, "ready", true, { chocolate = 0, points = 0 })
                task.spawn(function()
                    tDone = false
                    if waitUntil(function() return tDone end, 30) then
                        addTrade({ from = partner and partner.Name or tostring(st.partner), points = pts, ok = true })
                    end
                end)
            end
            task.wait(0.5)
        end
    end)
end

if Trade then task.spawn(function() local openFor, openAt = nil, 0 while alive() do local st = tState if st and st.partner then if openFor ~= st.partner then openFor, openAt = st.partner, os.time() end if hasStuff(st.theirs) or hasStuff(st.mine) then openAt = os.time() elseif os.time() - openAt > 30 then local p = Players:GetPlayerByUserId(st.partner) log("Trade dengan " .. (p and p.Name or tostring(st.partner)) .. " kosong 30 detik, dibatalkan") pcall(Trade.FireServer, Trade, "cancel") openAt = os.time() end else openFor = nil end task.wait(1) end end) end local VISITED_FILE = "egg_hub_visited.json"
local function readyServers()
    local now, servers = os.time(), {}
    local minPts = tonumber(C.MinPoints) or 30
    local function add(st)
        local pts = type(st) == "table" and tonumber(st.points) or 0
        if type(st) == "table" and st.jobId and st.updated and now - st.updated < 180 and pts > minPts then
            local sv = servers[st.jobId] or { jobId = st.jobId, placeId = st.placeId, n = 0, pts = 0 }
            sv.n = sv.n + 1
            sv.pts = sv.pts + pts
            -- jumlah pemain terbaru yang dilaporkan pengirim (game ini maks 8 per server)
            local pl = tonumber(st.players)
            if pl and (not sv.playersAt or st.updated > sv.playersAt) then sv.players, sv.playersAt = pl, st.updated end
            servers[st.jobId] = sv
        end
    end
    -- SDK 1.2+: daftar kecil /ready/<nama> = {jobId, placeId, updated}
    local ok, list = call("GET", "/ready")
    if ok and type(list) == "table" then
        for _, st in pairs(list) do add(st) end
    end
    -- (cadangan baca seluruh /bots dihapus: ribuan akun = beberapa MB tiap putaran)
    return servers
end

-- beberapa akun utama: tiap server "diklaim" satu akun utama di /claims/<jobId>,
-- supaya dua akun utama tidak mendatangi server yang sama.
local CLAIM_TTL = 300
local claims, claimsAt, lastClaimPut = {}, 0, 0
local function readClaims()
    if os.time() - claimsAt > 15 then
        local ok, c = call("GET", "/claims")
        claims = (ok and type(c) == "table") and c or {}
        claimsAt = os.time()
    end
    return claims
end
local function claimedByOther(jobId)
    local c = readClaims()[jobId]
    return type(c) == "table" and c.by ~= ME and os.time() - (tonumber(c.t) or 0) < CLAIM_TTL
end
local function claim(jobId)
    call("PUT", "/claims/" .. jobId, { by = ME, t = os.time() })
    claims[jobId] = { by = ME, t = os.time() }
    lastClaimPut = os.time()
end

-- klaim server tujuan dengan cek ulang, supaya dua akun utama tidak memilih server yang sama bersamaan
local function tryClaim(jobId)
    local ok, c = call("GET", "/claims/" .. jobId)
    if ok and type(c) == "table" and c.by ~= ME and os.time() - (tonumber(c.t) or 0) < CLAIM_TTL then return false end
    claim(jobId)
    task.wait(1 + math.random() * 1.5)
    local ok2, c2 = call("GET", "/claims/" .. jobId)
    if ok2 and type(c2) == "table" and c2.by ~= ME then return false end
    return true
end
-- akun utama lain di server ini (dicek lewat role di Firebase)
local roleCache = {}
local function otherMainHere()
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP then
            local key = fbKey(p.Name)
            if roleCache[key] == nil then
                local ok, r = call("GET", "/bots/" .. key .. "/state/role")
                roleCache[key] = (ok and r == "main") and "main" or false
            end
            if roleCache[key] == "main" then return p.Name end
        end
    end
    return nil
end

-- akun utama jalan mendekati pengumpul di server ini (posisinya dibagikan pengirim lewat /collect/<jobId>),
-- supaya pengumpul tidak perlu jalan jauh dulu sebelum trade
local lastApproach = 0
local function approachCollector()
    if tState ~= nil or os.time() - lastApproach < 8 then return end
    lastApproach = os.time()
    local ok, c = call("GET", "/collect/" .. fbKey(game.JobId))
    if not (ok and type(c) == "table" and type(c.pos) == "table" and tonumber(c.pos[1])) then return end
    if os.time() - (tonumber(c.t) or 0) > 90 or fbKey(c.name or "") == ME then return end
    local root = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local target = Vector3.new(tonumber(c.pos[1]), tonumber(c.pos[2]), tonumber(c.pos[3]))
    local flat = Vector3.new(root.Position.X - target.X, 0, root.Position.Z - target.Z)
    if flat.Magnitude < 7 then return end
    local dir = flat.Magnitude > 0.1 and flat.Unit or Vector3.new(1, 0, 0)
    log("Jalan ke pengumpul " .. tostring(c.name))
    goTo(target + dir * 3, 20, 5)
end

local masterInfo local function pickMaster() local ok, list = call("GET", "/masters") local fresh = {} if ok and type(list) == "table" then for _, v in pairs(list) do if type(v) == "table" and v.by and os.time() - (tonumber(v.t) or 0) < 90 then table.insert(fresh, v) end end end if #fresh == 0 then return call("GET", "/master") end table.sort(fresh, function(a, b) return tostring(a.by) < tostring(b.by) end) for _, v in ipairs(fresh) do if findPlayer(v.by) then return true, v end end local open = {} for _, v in ipairs(fresh) do if (tonumber(v.players) or 0) < 8 and v.full ~= true then table.insert(open, v) end end if #open == 0 then open = fresh end local h = 0 for i = 1, #ME do h = (h * 31 + string.byte(ME, i)) % 1000003 end return true, open[h % #open + 1] end
local masterTripUntil = 0
local masterSession = false
-- Cari tempat menunggu master: server yang sudah ada akun utama lain menunggu, atau server sepi (<= 3 pemain)
local function findWaitServer(visited)
    local ok, list = call("GET", "/mains")
    if ok and type(list) == "table" then
        local best
        for name, mm in pairs(list) do
            if type(mm) == "table" and name ~= ME and mm.wait == true and mm.jobId and mm.jobId ~= game.JobId
                and os.time() - (tonumber(mm.updated) or 0) < 60 and (tonumber(mm.players) or 8) <= 6 then
                if not best or (tonumber(mm.players) or 8) < best.players then
                    best = { id = mm.jobId, placeId = mm.placeId, players = tonumber(mm.players) or 8, why = "ikut " .. name }
                end
            end
        end
        if best then return best end
    end
    local okH, body = pcall(function()
        return game:HttpGet("https://games.roblox.com/v1/games/" .. tostring(game.PlaceId) .. "/servers/Public?sortOrder=Asc&limit=100")
    end)
    if not okH or type(body) ~= "string" then return nil end
    local okJ, data = pcall(function() return HttpService:JSONDecode(body) end)
    if not okJ or type(data) ~= "table" or type(data.data) ~= "table" then return nil end
    local best
    for _, sv in ipairs(data.data) do
        local pl, mx = tonumber(sv.playing) or 99, tonumber(sv.maxPlayers) or 8
        local last = visited[sv.id]
        if sv.id ~= game.JobId and pl >= 1 and pl <= 3 and pl < mx and (not last or os.time() - last > 300) then
            if not best or pl < best.players then best = { id = sv.id, placeId = game.PlaceId, players = pl, why = "server sepi" } end
        end
    end
    return best
end
local function hopLoop()
    local visited = readJson(VISITED_FILE) or {}
    local arrived = os.time()
    local leaveNow, lastMainCheck = false, 0
    claim(game.JobId)
    while alive() do
        -- akun master: kalau master ada di server ini dan points di atas batasnya, kirim semua ke master;
        -- kalau master sedang menuju server ini, tunggu di sini
        local holdForMaster = false
        local mOk, ms = pickMaster()
        masterInfo = nil
        if mOk and type(ms) == "table" and ms.by and os.time() - (tonumber(ms.t) or 0) < 90 then
            masterInfo = ms
            local minM = tonumber(ms.min) or 5000
            local mp = findPlayer(ms.by)
            local pts = getPoints() or 0
            local mFull = ms.full == true or os.time() < masterFullUntil local petCount = mFull and 0 or myItemCount()
            -- kirim ke master hanya kalau points di atas batas; sisa barang (lebih dari 8) dihabiskan
            -- di kunjungan yang sama
            if not mp or petCount == 0 then masterSession = false end
            local give = ptsFor(ms, pts) sendPtsLimit = give
            local wantM = (not mFull and petCount > 0 and hasPremiumFruit()) or give >= PTS_TRIP -- tanpa barang yang bisa dikirim (jeda gagal) tidak usah trade kosong
            if mp and (wantM or (masterSession and petCount > 0)) and tState == nil then
                masterSession = true
                holdForMaster = true
                local itemsOnly = give <= 0
                setPhase("main", "Akun utama: kirim ke master " .. mp.Name)
                log("Master " .. mp.Name .. " di server ini, kirim " .. (itemsOnly and 0 or give) .. " points + " .. petCount .. " pet/buah/telur")
                local okM, res, sentPets = sendPoints(mp, true, itemsOnly, mFull or os.time() < noPetsUntil)
                if not okM or ((sentPets or 0) == 0 and petCount > 0) then
                    -- pet tidak bisa dikirim: jangan coba lagi selama 10 menit (hindari spam trade)
                    noPetsUntil = os.time() + 600
                end
                if okM then
                    log("Terkirim " .. tostring(res) .. " points + " .. tostring(sentPets or 0) .. " pet/buah/telur ke master")
                    addTrade({ master = mp.Name, points = res, pets = sentPets or 0, ok = true })
                else
                    log("Kirim ke master gagal: " .. tostring(res))
                    task.wait(3)
                end
            elseif not mp and wantM and ms.jobId == game.JobId and fbKey(tostring(ms.target)) == ME then
                holdForMaster = true
                setPhase("main", "Akun utama: menunggu master datang")
                task.wait(3)
            end
        end
        if holdForMaster then
            arrived = os.time()
        else
        if os.time() - lastClaimPut > 60 and not leaveNow then claim(game.JobId) end
        -- dua akun utama di satu server: yang namanya lebih besar (urutan huruf) pindah
        if not leaveNow and mainWaitSince == nil and tState == nil and os.time() - lastMainCheck > 20 then
            lastMainCheck = os.time()
            local other = otherMainHere()
            if other and fbKey(other) < ME then
                leaveNow = true
                visited[game.JobId] = os.time()
                writeJson(VISITED_FILE, visited)
                log("Akun utama lain (" .. other .. ") sudah di server ini, pindah")
            end
        end
        -- tetap di server ini selama masih ada pengirim siap atau trade sedang jalan
        local here = 0
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP then here = here + 1 end
        end
        local servers = readyServers()
        local mine = servers[game.JobId]
        -- tunggu sampai SEMUA pengirim siap di server ini selesai trade (antre satu per satu),
        -- plus jeda 25 detik setelah trade terakhir supaya pengirim berikutnya sempat request.
        -- Batas aman 15 menit per server.
        local busy = tState ~= nil or os.time() - lastTradeAt < 25
        pcall(function() local gOk, gl = call("GET", "/glitch") local gHere, gBest = false, nil if gOk and type(gl) == "table" then for _, g in pairs(gl) do if type(g) == "table" and g.jobId and os.time() - (tonumber(g.t) or 0) < 600 then if g.jobId == game.JobId then gHere = true elseif not gBest and (tonumber(g.players) or 0) < 8 and not claimedByOther(g.jobId) then gBest = g end end end end if gHere then mine = mine or { n = 0, pts = 0 } if (mine.n or 0) < 1 then mine.n = 1 end elseif gBest and not busy and tryClaim(gBest.jobId) then visited[gBest.jobId] = os.time() writeJson(VISITED_FILE, visited) log("Buah GLITCHED di server " .. tostring(gBest.jobId):sub(1, 8) .. " (" .. tostring(gBest.by) .. "), langsung ke sana") lastTeleportError = nil pcall(function() TeleportService:TeleportToPlaceInstance(gBest.placeId or game.PlaceId, gBest.jobId, LP) end) waitUntil(function() return lastTeleportError ~= nil end, 20) end end)
        local stayed = os.time() - arrived
        if stayed < 900 and not leaveNow and (busy or (mine and mine.n > 0)) then
            setPhase("main", "Akun utama: trade di server ini (" .. (mine and mine.n or 0) .. " siap)")
            task.wait(5)
        else
            -- sudah selesai di server ini: kalau ada setoran untuk master, tunggu master di server sepi
            -- (master yang mendatangi akun utama; 24 Des 2026)
            local mi = masterInfo
            local pts = getPoints() or 0
            local minM = tonumber(mi and mi.min) or 10000
            -- hanya menunggu kalau ada master yang online
            local wantDeposit = mi ~= nil and (((mi.full ~= true) and hasPremiumFruit()) or ptsFor(mi, pts) >= PTS_TRIP)
            local WAIT_MAX = tonumber(C.MasterWaitSec) or 600
            local goMaster = false
            if not wantDeposit then
                if mainWaitSince then log("Setoran ke master selesai, lanjut keliling") end
                mainWaitSince = nil
            elseif os.time() >= (masterTripUntil or 0) then
                if mainWaitSince and os.time() - mainWaitSince > WAIT_MAX then
                    log("Master tidak datang dalam " .. math.floor(WAIT_MAX / 60) .. " menit, lanjut keliling dulu")
                    mainWaitSince = nil
                    masterTripUntil = os.time() + 300
                elseif #Players:GetPlayers() <= 4 or mainWaitSince then
                    if not mainWaitSince then
                        mainWaitSince = os.time()
                        log("Menunggu master di server ini (" .. #Players:GetPlayers() .. " pemain, " .. pts .. " points, " .. myItemCount() .. " barang)")
                    end
                    goMaster = true
                    setPhase("main", "Akun utama: menunggu master datang (server sepi)")
                    task.wait(5)
                else
                    local sv = findWaitServer(visited)
                    if sv then
                        goMaster = true
                        visited[sv.id] = os.time()
                        writeJson(VISITED_FILE, visited)
                        setPhase("main", "Akun utama: pindah ke server sepi untuk menunggu master")
                        log("Pindah ke server " .. tostring(sv.id):sub(1, 8) .. " (" .. sv.why .. ", " .. sv.players .. " pemain) untuk menunggu master")
                        lastTeleportError = nil
                        pcall(function() TeleportService:TeleportToPlaceInstance(sv.placeId or game.PlaceId, sv.id, LP) end)
                        waitUntil(function() return lastTeleportError ~= nil end, 20)
                        if lastTeleportError then log("Pindah gagal, coba server lain") task.wait(3) end
                    end
                end
            end
            if goMaster then
                arrived = os.time()
            else
            local cands = {}
            for jobId, sv in pairs(servers) do
                local last = visited[jobId]
                if jobId ~= game.JobId and (not last or os.time() - last > 300) and not claimedByOther(jobId)
                    and (sv.players or 0) < 8 then
                    table.insert(cands, sv)
                end
            end
            -- prioritas: total points terbanyak; klaim dicek ulang supaya tidak tabrakan dengan akun utama lain
            table.sort(cands, function(a, b) return a.pts > b.pts end)
            local best
            for i = 1, math.min(#cands, 5) do
                if tryClaim(cands[i].jobId) then best = cands[i] break end
            end
            if best then
                visited[best.jobId] = os.time()
                writeJson(VISITED_FILE, visited)
                setPhase("main", "Akun utama: pindah ke server " .. best.n .. " pengirim, " .. best.pts .. " points")
                log("Hop ke server " .. best.jobId:sub(1, 8) .. " (" .. best.n .. " siap, " .. best.pts .. " points)")
                lastTeleportError = nil
                pcall(function() TeleportService:TeleportToPlaceInstance(best.placeId or game.PlaceId, best.jobId, LP) end)
                -- kalau teleport gagal (server penuh dsb), TeleportInitFailed mengisi lastTeleportError: lanjut cepat
                waitUntil(function() return lastTeleportError ~= nil end, 20)
                if lastTeleportError then log("Hop gagal, cari server lain") end
            else
                setPhase("main", "Akun utama: menunggu pengirim siap")
                task.wait(10)
            end
            end
        end
        end
    end
end

---------------------------------------------------------------- akun master
-- Master hanya mengambil points dari akun utama yang sudah melewati batas (MasterMin),
-- tidak pernah menerima dari pengirim atau pengumpul.
-- GLITCHED: akun AFK melapor ke /gtree/<jobId>; master langsung pindah ke server itu, tebang, bawa pulang
local GT_FILE = "egghub_gtree.json"
local gtTried = readJson(GT_FILE) or {}
local function isGlitchedInst(x)
    return x.Name:find("Glitched", 1, true) ~= nil or tostring(x:GetAttribute("Mutation") or ""):find("Glitched", 1, true) ~= nil
end
local function myGlitchCount()
    local n = 0
    for _, box in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do
        if box then
            for _, t in ipairs(box:GetChildren()) do
                if t:IsA("Tool") and isGlitchedInst(t) then n = n + 1 end
            end
        end
    end
    return n
end
local function glitchTreeNear(pos, zoneN)
    local zones = workspace:FindFirstChild("Lobby") and workspace.Lobby:FindFirstChild("TreeZones")
    if not zones then return nil end
    local best, bd
    for _, z in ipairs(zones:GetChildren()) do
        local trees = (not zoneN or tonumber(z.Name:match("%d+")) == zoneN) and z:FindFirstChild("Trees")
        for _, t in ipairs(trees and trees:GetChildren() or {}) do
            if isGlitchedInst(t) and t:GetAttribute("State") ~= "Felled" and (tonumber(t:GetAttribute("Health")) or 1) > 0 then
                local p = posOf(t)
                local d = p and (p - pos).Magnitude
                if d and (zoneN or d < 150) and (not bd or d < bd) then best, bd = t, d end
            end
        end
    end
    return best
end
local function glitchGroundNear(pos)
    local gf = workspace:FindFirstChild("GroundFruits")
    local best, bd
    for _, f in ipairs(gf and gf:GetChildren() or {}) do
        local own = f:GetAttribute("OnlyFor")
        if isGlitchedInst(f) and (own == nil or tonumber(own) == LP.UserId) then
            local pr = f:FindFirstChildWhichIsA("ProximityPrompt", true)
            local p = posOf(f)
            if pr and pr.Enabled and p then
                local d = (p - pos).Magnitude
                if d < 150 and (not bd or d < bd) then best, bd = pr, d end
            end
        end
    end
    return best
end
local function chaseGlitch(g)
    local zoneN = tonumber(g.zone)
    setPhase("master", "Master: kejar GLITCHED")
    log("Kejar GLITCHED: " .. tostring(g.kind) .. " " .. tostring(g.fruit) .. (zoneN and (" di Zone " .. zoneN) or "") .. " (dilaporkan " .. tostring(g.by) .. ")")
    local pos
    if g.x then
        pos = Vector3.new(tonumber(g.x) or 0, tonumber(g.y) or 0, tonumber(g.z) or 0)
    elseif zoneN then
        local t = glitchTreeNear(hrp().Position, zoneN)
        pos = t and posOf(t)
        if not pos then
            local Travel = remote("Travel")
            if Travel then pcall(Travel.FireServer, Travel, "Trees") task.wait(3) end
            t = glitchTreeNear(hrp().Position, zoneN)
            pos = t and posOf(t)
        end
        if not pos then
            local okP, zp = call("GET", "/zonepos/" .. zoneN)
            if okP and type(zp) == "table" and zp.x then pos = Vector3.new(zp.x, zp.y, zp.z) end
        end
        if not pos then
            local zones = workspace:FindFirstChild("Lobby") and workspace.Lobby:FindFirstChild("TreeZones")
            local z = zones and zones:FindFirstChild("Zone" .. zoneN)
            if z then for _, d in ipairs(z:GetDescendants()) do if d:IsA("BasePart") then pos = d.Position break end end end
        end
    end
    if not pos then log("Posisi Zone " .. tostring(zoneN) .. " belum diketahui, tidak bisa kejar") return false end
    pcall(function() LP:RequestStreamAroundAsync(pos) end)
    goTo(pos, 150, 12)
    local n0 = myGlitchCount()
    local tree = glitchTreeNear(pos, zoneN)
    local spot = pos
    if tree then
        spot = posOf(tree) or pos
        local TreeChop = remote("TreeChop")
        local tool = equipAxe()
        goTo(spot, 30, 8)
        log("Tebang pohon GLITCHED " .. tostring(tree:GetAttribute("Fruit")) .. " HP " .. tostring(tree:GetAttribute("Health")) .. ", alat " .. tostring(tool))
        local h0 = tonumber(tree:GetAttribute("Health")) or 0
        local t0 = tick()
        while alive() and tree.Parent and tree:GetAttribute("State") ~= "Felled" and tick() - t0 < 300 do
            if TreeChop then pcall(TreeChop.FireServer, TreeChop, tree) end
            task.wait(0.4 + math.random() * 0.15)
            local el = tick() - t0
            if el > 15 then
                local h = tonumber(tree:GetAttribute("Health")) or 0
                local rate = (h0 - h) / el
                if rate <= 0 or h / rate > 300 then
                    log("Pohon GLITCHED terlalu kuat untuk master (HP " .. tostring(h) .. "), lewati")
                    return false
                end
            end
        end
        task.wait(1.5)
    end
    -- buah dipegang sampai plot sendiri, jadi ambil lalu langsung pulang
    local got = false
    for _ = 1, 4 do
        local pr = glitchGroundNear(spot)
        if not pr then break end
        firePrompt(pr)
        task.wait(0.6)
        local plots = workspace:FindFirstChild("Plots")
        local pl = plots and plots:FindFirstChild("Plot" .. tostring(LP:GetAttribute("PlotId")))
        local home = pl and posOf(pl)
        if home then goTo(home, 120, 8) end
        if waitUntil(function() return myGlitchCount() > n0 end, 6) then got = true break end
    end
    if got then log("DAPAT buah GLITCHED! (di tas " .. myGlitchCount() .. ")")
    else log("Buah GLITCHED tidak berhasil diambil") end
    return got
end
local function glitchCheck()
    local ok, list = call("GET", "/gtree")
    if not ok or type(list) ~= "table" then return false end
    local now = os.time()
    local here, best
    for k, g in pairs(list) do
        if type(g) == "table" and g.jobId then
            local age = now - (tonumber(g.t) or 0)
            if age > 900 then
                pcall(call, "DELETE", "/gtree/" .. k)
            elseif age < (g.src == "announce" and 600 or 60) then
                if g.jobId == game.JobId then
                    here = g
                elseif g.kind == "pohon" and (tonumber(g.players) or 0) < 8 and now > (tonumber(gtTried[g.jobId]) or 0)
                    and (not best or (tonumber(g.t) or 0) > (tonumber(best.t) or 0)) then
                    best = g
                end
            end
        end
    end
    if here then
        local ck = here.jobId .. "_c"
        if now > (tonumber(gtTried[ck]) or 0) then
            local okc, got = pcall(chaseGlitch, here)
            if not okc then log("Kejar glitched error: " .. tostring(got)) end
            if not (okc and got) then gtTried[ck] = os.time() + 120 writeJson(GT_FILE, gtTried) end
            return true
        end
        return false
    end
    if best then
        gtTried[best.jobId] = now + 600
        writeJson(GT_FILE, gtTried)
        log("GLITCHED di server " .. tostring(best.jobId):sub(1, 8) .. " (" .. tostring(best.fruit) .. ", HP " .. tostring(best.hp) .. "), master langsung pindah")
        setPhase("master", "Master: pindah ke server GLITCHED")
        lastTeleportError = nil
        pcall(function() TeleportService:TeleportToPlaceInstance(best.placeId or game.PlaceId, best.jobId, LP) end)
        waitUntil(function() return lastTeleportError ~= nil end, 25)
        if lastTeleportError then log("Gagal pindah ke server GLITCHED: " .. tostring(lastTeleportError)) end
        return true
    end
    return false
end

-- 28 Des: tier LIVE (di atas master). Master mengantar buah Glitched dan buah XP >= 3 Dd ke akun live,
-- hanya kalau akun live sedang online di public server. Points tidak dikirim ke live.
local LIVE_MIN_XP = tonumber(C.LiveMinXP) or 2e39 -- 28 Des: ikut batas panen 2 Dd
local function isLiveItem(t)
    if SEND_RULE then return ruleMatch(t, SEND_RULE) end
    if (tonumber(t:GetAttribute("XP")) or 0) >= LIVE_MIN_XP then return true end
    return t.Name:find("Glitched", 1, true) ~= nil or tostring(t:GetAttribute("Mutation") or ""):find("Glitched", 1, true) ~= nil
end
local liveTried = {}
local function liveTripCheck()
    if C.LiveSend == false then return false end
    refreshSendRule()
    ITEM_FILTER = isLiveItem
    local okN, n = pcall(function() return #myItems() end)
    ITEM_FILTER = nil
    if not okN or n == 0 then return false end
    local ok, lives = call("GET", "/lives")
    if not ok or type(lives) ~= "table" then return false end
    local now, best = os.time(), nil
    for name, lv in pairs(lives) do
        if type(lv) == "table" and lv.jobId and lv.private ~= true and now - (tonumber(lv.t) or 0) < 90 then
            if lv.jobId == game.JobId and findPlayer(lv.by or name) then best = lv break end
            if (tonumber(lv.players) or 8) < 8 and now > (liveTried[lv.jobId] or 0) and not best then best = lv end
        end
    end
    if not best then return false end
    local lp = best.jobId == game.JobId and findPlayer(best.by)
    if lp then
        setPhase("master", "Master: antar " .. n .. " buah ke live " .. lp.Name)
        log("Live " .. lp.Name .. " di server ini, kirim " .. n .. " buah (Glitched / >= 2 Dd)")
        for _ = 1, 8 do
            ITEM_FILTER = isLiveItem
            local left = #myItems()
            if left == 0 or not alive() then ITEM_FILTER = nil break end
            local okS, res = sendPoints(lp, true, true, false)
            ITEM_FILTER = nil
            if not okS then
                log("Kirim ke live gagal: " .. tostring(res) .. ", coba lagi 10 menit")
                liveTried[best.jobId] = now + 600
                break
            end
            task.wait(3)
        end
        ITEM_FILTER = nil
        return true
    end
    liveTried[best.jobId] = now + 180
    setPhase("master", "Master: pindah ke server live " .. tostring(best.by))
    log("Ada " .. n .. " buah untuk live " .. tostring(best.by) .. ", pindah ke servernya")
    lastTeleportError = nil
    pcall(function() TeleportService:TeleportToPlaceInstance(best.placeId or game.PlaceId, best.jobId, LP) end)
    waitUntil(function() return lastTeleportError ~= nil end, 25)
    if lastTeleportError then log("Gagal masuk ke server live: " .. tostring(lastTeleportError)) end
    return true
end
local function liveFlow()
    -- Live diam di satu server; master yang datang mengantar buah Glitched / >= 3 Dd.
    setPhase("live", "Akun live")
    log("Mode live: diam di server ini, hanya terima buah dari master")
    if not fbOn then log("Firebase belum diisi (Remote), master tidak bisa menemukan akun live") end
    if isPrivate() then log("Akun live sedang di private server: master tidak akan datang. Pindah ke public server.") end
    local fullSince = nil
    while alive() and fbOn do
        local now = os.time()
        local players = #Players:GetPlayers()
        local busy = tState ~= nil or now - lastTradeAt < 30
        call("PUT", "/lives/" .. ME, { by = ME, jobId = game.JobId, placeId = game.PlaceId, players = players,
            private = isPrivate(), t = now, ver = EGG_VER })
        if players >= 8 and not busy then
            fullSince = fullSince or now
            setPhase("live", "Live: server penuh, master tidak bisa masuk")
            if C.LiveFullHop ~= false and now - fullSince > 60 then
                log("Server penuh lebih dari 60 detik, pindah ke server lain")
                lastTeleportError = nil
                pcall(function() TeleportService:Teleport(game.PlaceId, LP) end)
                waitUntil(function() return lastTeleportError ~= nil end, 25)
                fullSince = nil
            end
        else
            fullSince = nil
            setPhase("live", busy and "Live: menerima dari master" or "Live: menunggu master")
        end
        -- master di server ini: live yang mendekat
        local approached = false
        if tState == nil then
            local okM, ms = call("GET", "/masters")
            if okM and type(ms) == "table" then
                for name, m in pairs(ms) do
                    if type(m) == "table" and m.jobId == game.JobId and now - (tonumber(m.t) or 0) < 90 then
                        local p = findPlayer(m.by or name)
                        local tr = p and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
                        local me = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
                        if tr and me and (tr.Position - me.Position).Magnitude > 7 then goTo(tr.Position, 20, 4) end
                        if tr then approached = true break end
                    end
                end
            end
        end
        task.wait(approached and 2 or 5)
    end
end
local function masterFlow()
    -- Master diam di satu server; akun utama yang datang ke sini untuk kirim points/barang.
    local MIN = tonumber(C.MasterMin) or 5000
    setPhase("master", "Akun master")
    log("Mode master: diam di server ini, akun utama datang kalau points di atas " .. MIN .. " (pet/buah/telur ikut)")
    if not fbOn then log("Firebase belum diisi (Remote), akun utama tidak bisa menemukan master") end
    local fullSince, lastPrune = nil, 0
    local masterArrived, visitTried = os.time(), {}
    -- bersih-bersih Firebase: entri /ready dan /claims lama (akun mati/facelock, server lama) dihapus
    -- supaya akun utama tidak mengunduh ratusan KB tiap beberapa detik
    local function prune()
        local now = os.time()
        for _, spec in ipairs({ { "/ready", "updated", 900 }, { "/claims", "t", 900 } }) do
            local ok, list = call("GET", spec[1])
            if ok and type(list) == "table" then
                local del, n = {}, 0
                for k, v in pairs(list) do
                    local t = type(v) == "table" and tonumber(v[spec[2]]) or 0
                    if now - t > spec[3] then
                        del[k] = false
                        n = n + 1
                        if n >= 500 then break end
                    end
                end
                if n > 0 then
                    -- PATCH dengan null = hapus banyak sekaligus (false diganti null di bawah)
                    local body = HttpService:JSONEncode(del):gsub(":false", ":null")
                    if not useAlt then
                        pcall(function()
                            httpRequest({ Url = base .. spec[1] .. ".json", Method = "PATCH",
                                Headers = { ["Content-Type"] = "application/json" }, Body = body })
                        end)
                    end
                    log("Bersihkan " .. n .. " entri lama di " .. spec[1])
                end
            end
        end
    end
    while alive() and fbOn do
        do local okG, did = pcall(glitchCheck) if okG and did then task.wait(1) end end
        if os.time() - lastPrune > 300 then
            lastPrune = os.time()
            pcall(prune)
        end
        local now = os.time()
        local players = #Players:GetPlayers()
        call("PUT", "/masters/" .. ME, { by = ME, target = "", jobId = game.JobId, placeId = game.PlaceId,
            players = players, min = MIN, full = os.time() - fullSeenAt < 300, t = now, ver = EGG_VER, points = getPoints() })
        if tState == nil and os.time() - lastTradeAt > 30 then local okL, errL = pcall(liveTripCheck) ITEM_FILTER = nil if not okL then log("Antar ke live error: " .. tostring(errL)) end end
        local busy = tState ~= nil or now - lastTradeAt < 30
        if players >= 8 and not busy then
            fullSince = fullSince or now
            setPhase("master", "Master: server penuh, akun utama tidak bisa masuk")
            if C.MasterFullHop == true and now - fullSince > 45 then
                log("Server penuh terlalu lama, pindah ke server lain")
                lastTeleportError = nil
                pcall(function() TeleportService:Teleport(game.PlaceId, LP) end)
                waitUntil(function() return lastTeleportError ~= nil end, 25)
                fullSince = nil
            end
        else
            fullSince = nil
            setPhase("master", busy and "Master: menerima dari akun utama" or "Master: menunggu akun utama datang")
        end
        -- master yang mendatangi akun utama yang menunggu di server sepi (24 Des 2026)
        if not busy and C.MasterVisit ~= false and now - masterArrived > 20 then
            local okW, mlist = call("GET", "/mains")
            local waitingHere, targets = 0, {}
            if okW and type(mlist) == "table" then
                for name, mm in pairs(mlist) do
                    if type(mm) == "table" and mm.wait == true and mm.jobId and now - (tonumber(mm.updated) or 0) < 60 then
                        if mm.jobId == game.JobId then
                            waitingHere = waitingHere + 1
                        else
                            local t = targets[mm.jobId] or { jobId = mm.jobId, placeId = mm.placeId, n = 0, prio = 0, players = tonumber(mm.players) or 0, names = {}, since = now }
                            t.n = t.n + 1
                            t.prio = math.max(t.prio, tonumber(mm.prio) or 0)
                            t.since = math.min(t.since, tonumber(mm.waitSince) or now)
                            table.insert(t.names, name)
                            targets[mm.jobId] = t
                        end
                    end
                end
            end
            if waitingHere == 0 then
                local best
                for _, t in pairs(targets) do
                    if t.players < 8 and now > (tonumber(visitTried[t.jobId]) or 0)
                        and (not best or t.prio > best.prio or (t.prio == best.prio and (t.n > best.n or (t.n == best.n and t.since < best.since)))) then
                        best = t
                    end
                end
                if best then
                    visitTried[best.jobId] = now + 180
                    setPhase("master", "Master: datangi akun utama " .. table.concat(best.names, ", "))
                    log("Datangi " .. table.concat(best.names, ", ") .. " di server " .. tostring(best.jobId):sub(1, 8))
                    lastTeleportError = nil
                    pcall(function() TeleportService:TeleportToPlaceInstance(best.placeId or game.PlaceId, best.jobId, LP) end)
                    waitUntil(function() return lastTeleportError ~= nil end, 25)
                    if lastTeleportError then log("Gagal masuk ke server akun utama: " .. tostring(lastTeleportError)) end
                end
            end
        end
        -- akun utama di server ini yang mau kirim: master yang mendekat (akun utama menunggu di tempat)
        local approached = false
        if tState == nil then
            local ok2, mains = call("GET", "/mains")
            if ok2 and type(mains) == "table" then
                for name, mm in pairs(mains) do
                    if type(mm) == "table" and mm.jobId == game.JobId and name ~= ME
                        and (mm.wait == true or (tonumber(mm.points) or 0) >= MIN or (lastTradeAt > 0 and now - lastTradeAt < 60 and (tonumber(mm.items) or 0) > 0)) then
                        local p = findPlayer(name)
                        local tr = p and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
                        local me = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
                        if tr and me and (tr.Position - me.Position).Magnitude > 7 then
                            setPhase("master", "Master: mendekati " .. name)
                            goTo(tr.Position, 20, 4)
                            approached = true
                            break
                        elseif tr then
                            approached = true
                        end
                    end
                end
            end
        end
        task.wait(approached and 1 or 5)
    end
end

local function mainFlow()
    setPhase("main", "Akun utama")
    if C.Hop and fbOn then
        task.spawn(hopLoop)
    end
    log("Mode akun utama: auto-accept semua request + auto-ready trade masuk")
    while alive() do task.wait(2) end
end

local GARDEN_MIN_XP = tonumber(C.GardenMinXP) or 1e38 local GARDEN_FRUIT = C.GardenFruit or "Quantum Berry" local gardenLoggedFor = nil local potFullFor = nil -- 27 Des: buah matang yang sedang ditunggu karena tas penuh (dicatat sekali)
local function bagFruitCount() local n = 0 for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do if holder then for _, t in ipairs(holder:GetChildren()) do if t:IsA("Tool") and t:GetAttribute("Fruit") ~= nil then n = n + 1 end end end end return n end
local BAG_CAP = tonumber(C.BagCap) or ((C.Role == "live") and 400 or 200) -- 28 Des: tas semua akun 200, hanya live 400
local potWatch = nil
local function potRipe(pf, xp, need) return xp >= need end
local function gardenLoop() if C.Garden == false then return end local announced = false while alive() do task.wait(5) if LP:GetAttribute("GardenUnlocked") ~= true then if not announced then log("Garden belum terbuka di akun ini, fitur pot dilewati") announced = true end task.wait(55) elseif tState == nil and os.time() - lastTradeAt > 20 then pcall(function() local plots = workspace:FindFirstChild("Plots") local plot = plots and plots:FindFirstChild("Plot" .. tostring(LP:GetAttribute("PlotId"))) local garden = plot and plot:FindFirstChild("Base") and plot.Base:FindFirstChild("Garden") local prompt = garden and garden:FindFirstChild("GardenPrompt", true) if not prompt then return end local planted = garden:FindFirstChild("PlantedFruit") local cur = tostring(LP:GetAttribute("GardenFruit") or "") if cur ~= "" and planted then local xp = tonumber(planted:GetAttribute("XP")) or 0 local pf = tostring(planted:GetAttribute("Fruit") or "") local pname = pf ~= "" and pf or cur:match('"Fruit":"([^"]+)"') local pneed = gardenNeed(pname) local wrong = pname ~= nil and pneed == nil if not gardenSeenOnce then gardenSeenOnce = true pcall(function() local okG, g = call("GET", "/garden/" .. ME) if okG and g == nil then call("PUT", "/garden/" .. ME, { fruit = pf, at = os.time(), xp0 = xp, partial = true }) end end) end local ripe = (pneed ~= nil and potRipe(pf, xp, pneed)) or wrong if ripe and bagFruitCount() >= BAG_CAP then if potFullFor ~= pf .. "|" .. tostring(xp) then potFullFor = pf .. "|" .. tostring(xp) log("Pot: " .. tostring(pf) .. " XP " .. string.format("%.3g", xp) .. " sudah matang, tapi tas buah penuh (" .. BAG_CAP .. "), menunggu setor ke master") end elseif ripe then potWatch = nil potFullFor = nil if gardenLoggedFor ~= planted then gardenLoggedFor = planted pcall(function() local okG, g = call("GET", "/garden/" .. ME) local at = okG and type(g) == "table" and tonumber(g.at) or nil call("POST", "/gardenlog/" .. ME, { t = os.time(), sec = at and (os.time() - at) or -1, xp = xp, xp0 = okG and type(g) == "table" and g.xp0 or nil, partial = okG and type(g) == "table" and g.partial or nil, mut = tostring(planted:GetAttribute("Mutation") or ""), fruit = pf, wrong = wrong }) call("DELETE", "/garden/" .. ME) end) end log("Pot: ambil " .. tostring(planted:GetAttribute("Fruit")) .. " XP " .. string.format("%.3g", xp) .. " mutasi " .. tostring(planted:GetAttribute("Mutation"))) firePrompt(prompt) waitUntil(function() return tostring(LP:GetAttribute("GardenFruit") or "") == "" end, 5) end elseif cur == "" then local pick, best, bestRank for _, holder in ipairs({ LP:FindFirstChildOfClass("Backpack"), LP.Character }) do if holder then for _, t in ipairs(holder:GetChildren()) do local need = t:IsA("Tool") and gardenNeed(t:GetAttribute("Fruit")) if need then local xp = tonumber(t:GetAttribute("XP")) or 0 local rank = t:GetAttribute("Fruit") == GARDEN_MAIN and 1 or 0 if xp < math.min(need, GP_STOCK_MAX) and (not best or rank > bestRank or (rank == bestRank and xp > best)) then pick, best, bestRank = t, xp, rank end end end end end if not pick then return end local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid") if not hum then return end hum:EquipTool(pick) task.wait(0.4) firePrompt(prompt) if waitUntil(function() return tostring(LP:GetAttribute("GardenFruit") or "") ~= "" end, 5) then gardenLoggedFor = nil log("Pot: tanam " .. pick.Name) pcall(call, "PUT", "/garden/" .. ME, { fruit = pick.Name, at = os.time(), xp0 = best }) end pcall(function() hum:UnequipTools() end) end end) end end end if C.Role == "main" or C.Role == "master" then task.spawn(gardenLoop) end
-- HAPUS BUAH SAMPAH (akun main): tas tidak penuh. Dihapus satu per satu lewat menu tas game (tanpa dapat uang).
-- Iron Pinecone mutasi Normal (Giant boleh), Quantum Berry < 100 Ud. Buah Nebula/Divine/Glitched/Candy Cane tidak pernah dihapus.
-- Matikan dengan AutoDelete = false.
local delFailed = setmetatable({}, { __mode = "k" })
local DEL_KEEP = { "Nebula", "Divine", "Glitched", "Candy Cane" }
local function isJunkFruit(t)
    if not t:IsA("Tool") or t:GetAttribute("Fruit") == nil or delFailed[t] then return false end
    local mut = tostring(t:GetAttribute("Mutation") or "Normal")
    local s = t.Name .. " " .. mut
    for _, m in ipairs(DEL_KEEP) do if s:find(m, 1, true) then return false end end
    local f = t:GetAttribute("Fruit")
    if f == "Iron Pinecone" then return mut == "" or mut == "Normal" end
    if f == "Quantum Berry" then return (tonumber(t:GetAttribute("XP")) or 0) < (tonumber(C.QBMinXP) or 1e38) end
    return false
end
local function deleteLoop()
    if C.AutoDelete == false then return end
    local seq, fails = 0, 0
    while alive() do
        task.wait(30)
        if fails >= 5 then log("Hapus buah: 5x gagal berturut-turut, berhenti") return end
        local inv = remote("Inventory")
        if inv and tState == nil and os.time() - lastTradeAt > 20 then
            local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
            if hum then pcall(function() hum:UnequipTools() end) end
            local bp = LP:FindFirstChildOfClass("Backpack")
            local done = 0
            for _, t in ipairs(bp and bp:GetChildren() or {}) do
                if done >= 20 or not alive() or tState ~= nil then break end
                if isJunkFruit(t) then
                    seq = seq + 1
                    local nm = t.Name
                    pcall(function() inv:FireServer("delete", seq, { pets = {}, fruits = { t }, eggs = {} }, true) end)
                    local gone = waitUntil(function() return t.Parent == nil end, 4)
                    if gone then
                        done = done + 1 fails = 0
                    else
                        delFailed[t] = true fails = fails + 1
                        log("Hapus buah gagal: " .. nm)
                    end
                    task.wait(1.5)
                end
            end
            if done > 0 then log("Hapus buah: " .. done .. " buah sampah dihapus") end
        end
    end
end
-- 27 Des: akun baru menjalankan tutorial dulu; loop tas/market baru jalan setelah tutorial selesai
local function afterTutorial(fn) return function() while alive() and not tutorialFinished() do task.wait(5) end if alive() then fn() end end end
if C.Role == "main" then task.spawn(afterTutorial(deleteLoop)) end
-- CLAIM OTOMATIS (akun main & master): barang hasil beli di Market > My sales diambil ke tas.
-- Kalau My sales penuh (30), market menolak semua pembelian dengan kode "CollectFirst".
-- Nama perintah claim belum pasti: dicoba beberapa kemungkinan, yang berhasil disimpan dan dilaporkan ke /claimlog.
local function claimLoop()
    if C.AutoClaim == false then return end
    local Market = remote("Market")
    if not Market then return end
    local function inv(...)
        local args = { ... }
        local ok, r = pcall(function() return Market:InvokeServer(table.unpack(args)) end)
        if ok then return r end
        return { ok = false, code = "Error", message = tostring(r) }
    end
    local function codeOf(r) return type(r) == "table" and tostring(r.code or r.message or (r.ok and "ok") or "") or tostring(r) end
    local function inbox()
        local r = inv("mine", true)
        if type(r) == "table" and type(r.inbox) == "table" then
            local list = {}
            for _, e in pairs(r.inbox) do list[#list + 1] = e end
            return list
        end
        return nil, codeOf(r)
    end
    local function entryId(e)
        if type(e) ~= "table" then return e end
        return e.Index or e.index or e.Id or e.id or e.Key or e.key or e.Uid or e.uid
    end
    local found = C.ClaimMode -- { act = "...", perItem = true/false }
    local backoff = 0
    while alive() do
        task.wait(45)
        if os.time() >= backoff and tState == nil then
            local list, err = inbox()
            if list and #list > 0 then
                local before = #list
                local tries = {}
                local function test(act, perItem)
                    local r
                    for _ = 1, 4 do -- "Busy" = market sedang sibuk, ulangi sebentar lagi
                        if perItem then r = inv(act, entryId(list[1])) else r = inv(act) end
                        if codeOf(r) ~= "Busy" then break end
                        task.wait(2)
                    end
                    task.wait(1.5)
                    local after = inbox()
                    local n = after and #after or before
                    tries[#tries + 1] = act .. (perItem and "(id)" or "") .. "=" .. codeOf(r) .. " " .. before .. "->" .. n
                    return after ~= nil and n < before
                end
                local okMode = false
                if type(found) == "table" and found.act then
                    okMode = test(found.act, found.perItem)
                end
                if not okMode then
                    found = nil
                    local cands = { { "claim", true }, { "collect", true }, { "claimInbox", true }, { "take", true }, { "claimAll", false }, { "collectAll", false } }
                    for _, c in ipairs(cands) do
                        if test(c[1], c[2]) then found = { act = c[1], perItem = c[2] } C.ClaimMode = found writeJson(CFG_OWN, C) okMode = true break end
                        if not alive() then return end
                    end
                end
                if okMode and found.perItem then
                    -- ambil sisanya satu per satu (maks 30 per putaran)
                    for i = 1, 30 do
                        local l = inbox()
                        if not l or #l == 0 or tState ~= nil then break end
                        local r = inv(found.act, entryId(l[1]))
                        local cd = codeOf(r):lower()
                        if cd:find("full") or cd:find("room") or cd:find("space") then break end
                        task.wait(cd == "busy" and 2 or 0.8)
                    end
                end
                local left = inbox()
                lastInboxN = left and #left or before
                do -- isi My sales untuk web: "Mutasi Giant +x% Nama" x jumlah
                    local g, src = {}, left or list
                    for _, e in ipairs(src) do
                        local it = type(e) == "table" and e.Item or nil
                        if type(it) == "table" then
                            local nm = tostring(it.Name or it.Tier or "?")
                            local mut = tostring(it.Mutation or "Normal")
                            if mut ~= "" and mut ~= "Normal" then nm = mut .. " " .. nm end
                            if (tonumber(it.Giant) or 0) > 0 then nm = "Giant +" .. tostring(it.Giant) .. "% " .. nm end
                            if it.Kind and it.Kind ~= "Fruit" then nm = nm .. " (" .. tostring(it.Kind) .. ")" end
                            g[nm] = (g[nm] or 0) + 1
                        end
                    end
                    local out = {}
                    for k, v in pairs(g) do out[#out + 1] = { n = k, c = v } end
                    table.sort(out, function(x, y) return x.c > y.c or (x.c == y.c and x.n < y.n) end)
                    lastInboxList = out
                end
                log("Claim My sales: " .. before .. " -> " .. (left and #left or "?") .. (okMode and "" or " (belum ketemu cara claim)"))
                pcall(function() call("PUT", "/claimlog/" .. ME, { t = os.time(), before = before, after = left and #left or -1, mode = found, tries = tries, sample = type(list[1]) == "table" and HttpService:JSONEncode(list[1]):sub(1, 300) or tostring(list[1]) }) end)
                if not okMode then backoff = os.time() + 600 end
            elseif list then
                lastInboxN = 0
                lastInboxList = {}
            else
                backoff = os.time() + 120
            end
        end
    end
end
if C.Role == "main" or C.Role == "master" then task.spawn(afterTutorial(claimLoop)) end
    local gardenFail = {} local function gardenUpgradeOnce() local plots = workspace:FindFirstChild("Plots") local plot = plots and plots:FindFirstChild("Plot" .. tostring(LP:GetAttribute("PlotId"))) local garden = plot and plot:FindFirstChild("Base") and plot.Base:FindFirstChild("Garden") local eg = RS:FindFirstChild("EggGame") local R = eg and eg:FindFirstChild("Remotes") and eg.Remotes:FindFirstChild("Garden") if not garden or not R then return end for _, kind in ipairs({ "Speed", "Luck" }) do local sign = garden:FindFirstChild("Sign" .. kind) if sign and sign:GetAttribute("Locked") ~= true then local price = tonumber(sign:GetAttribute("Price")) or -1 local lvl = tonumber(sign:GetAttribute("Level")) or 0 local unlock = sign:GetAttribute("Unlock") == true local key = kind .. lvl .. tostring(unlock) local pts = getPoints() or 0 if price >= 0 and pts >= price and os.time() >= (gardenFail[key] or 0) then goTo(posOf(sign), 20, 8) local tries = unlock and { 1 } or { lvl + 1 } for _, target in ipairs(tries) do pcall(function() if unlock then R:InvokeServer("HoldBegin", "Unlock", 1) else R:InvokeServer("HoldBegin", kind, target) end end) task.wait(1.1) pcall(function() if unlock then R:InvokeServer("Unlock", kind, 1) else R:InvokeServer("Upgrade", kind, target) end end) task.wait(1.5) if (tonumber(sign:GetAttribute("Level")) or 0) ~= lvl or (sign:GetAttribute("Unlock") == true) ~= unlock then log("Garden: " .. (unlock and "buka " or "upgrade ") .. kind .. " ke Lv " .. tostring(sign:GetAttribute("Level")) .. ", bayar " .. price .. " points") return end end gardenFail[key] = os.time() + 600 log("Garden: " .. kind .. " gagal di-upgrade, coba lagi 10 menit") return end end end end local function gardenUpgradeLoop() if C.Garden == false or C.GardenUpgrade == false then return end while alive() do task.wait(7) if tState == nil and os.time() - lastTradeAt > 20 then pcall(gardenUpgradeOnce) end end end if C.Role == "main" or C.Role == "master" then task.spawn(gardenUpgradeLoop) end
    -- DETEKTOR GLITCHED dari pengumuman game (remote Announce): "A Glitched <buah> appeared in Zone N (Nama)!"
    task.spawn(function()
        local ann = remote("Announce")
        if ann then
            ann.OnClientEvent:Connect(function(...)
                for _, v in ipairs({ ... }) do
                    if type(v) == "string" then
                        local plain = v:gsub("<[^>]+>", "")
                        if plain:find("Glitched", 1, true) and plain:find("appeared in Zone", 1, true) then
                            local fruit, zone, zname = plain:match("Glitched%s+(.-)%s+appeared in Zone%s+(%d+)%s*%((.-)%)")
                            log("PENGUMUMAN GLITCHED: " .. plain)
                            pcall(call, "PUT", "/gtree/" .. game.JobId, { jobId = game.JobId, placeId = game.PlaceId, players = #Players:GetPlayers(),
                                kind = "pohon", fruit = "Glitched " .. tostring(fruit), zone = tonumber(zone), zname = zname, by = ME, t = os.time(), src = "announce" })
                            pcall(call, "POST", "/glitchann", { text = plain, by = ME, job = game.JobId, t = os.time() })
                        end
                    end
                end
            end)
        end
        -- catat posisi tiap zona (untuk master yang mengejar pohon di zona yang belum termuat)
        task.wait(20)
        local okZ, known = call("GET", "/zonepos")
        known = (okZ and type(known) == "table") and known or {}
        local zones = workspace:FindFirstChild("Lobby") and workspace.Lobby:FindFirstChild("TreeZones")
        for _, z in ipairs(zones and zones:GetChildren() or {}) do
            local n = tonumber(z.Name:match("%d+"))
            if n and not known[tostring(n)] and not known[n] then
                for _, d in ipairs(z:GetDescendants()) do
                    if d:IsA("BasePart") then
                        pcall(call, "PUT", "/zonepos/" .. n, { x = d.Position.X, y = d.Position.Y, z = d.Position.Z, name = z.Name })
                        break
                    end
                end
            end
        end
    end)
    local okMain, err = xpcall(function()
    log("Role: " .. tostring(C.Role) .. (isPrivate() and " | private server" or " | public server"))
    -- 27 Des: main/master di akun yang belum tutorial: selesaikan tutorial dulu (diulang tiap 10 detik), lalu lanjut.
    -- Matikan dengan Tutorial = false di getgenv().EggHub.
    if (C.Role == "main" or C.Role == "master" or C.Role == "live") and C.Tutorial ~= false and not tutorialFinished() then
        log("Akun ini belum tutorial: jalankan tutorial dulu, setelah itu lanjut sebagai " .. tostring(C.Role))
        local tOk, attempt = runTutorial(), 1
        while alive() and not tOk and not tutorialFinished() do
            attempt = attempt + 1
            log("Tutorial belum selesai, ulang (" .. attempt .. ")")
            task.wait(10)
            tOk = runTutorial()
        end
        if not alive() then return end
        ST.tutorialDone = true saveState()
        log("Tutorial selesai, lanjut sebagai " .. tostring(C.Role))
        notify("Tutorial selesai, lanjut sebagai " .. tostring(C.Role))
    end
    if C.Role == "main" then mainFlow() elseif C.Role == "master" then masterFlow() elseif C.Role == "live" then liveFlow()
    elseif C.Role == "tutorial" then
        -- hanya menyelesaikan tutorial (untuk akun baru yang mau dijadikan master/akun utama), lalu diam
        if tutorialFinished() then
            log("Tutorial sudah selesai di akun ini")
        else
            local ok, attempt = runTutorial(), 1
            while alive() and not ok do
                attempt = attempt + 1
                log("Tutorial belum selesai, ulang (" .. attempt .. ")")
                task.wait(10)
                ok = runTutorial()
            end
            if ok then ST.tutorialDone = true saveState() end
        end
        setPhase("main", "Tutorial selesai, akun siap dipakai")
        log("Tutorial selesai. Sekarang jalankan script master/akun utama di akun ini.")
        pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Egg Hub", Text = "Tutorial selesai", Duration = 15 }) end)
    else senderFlow() end
end, debug.traceback)
if not okMain then
    notify("ERROR: " .. tostring(err):sub(1, 150))
    log("ERROR: " .. tostring(err):sub(1, 200))
    if writefile then pcall(writefile, "egg_hub_error.txt", tostring(err)) end
end
