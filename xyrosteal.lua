-- XyroHub Standalone — Steal an Egg
-- Self-contained: no third-party hub, no loadstring of external scripts.
-- Executor must support: game:HttpGet, Instance.new, Drawing or BillboardGui.
-- Remote names are auto-detected; override via CONFIG.RemoteNames if known.

local CONFIG = {
    ScanInterval     = 0.25,
    StealRadius      = 60,
    AutoSteal        = true,
    AutoHatch        = false,
    ESPEnabled       = true,
    ESPColor         = Color3.fromRGB(0, 255, 170),
    ESPTextColor     = Color3.fromRGB(255, 255, 255),
    RemoteNames      = {},  -- fill with exact names if auto-detect misses
    Debug            = true,
}

local Players      = game:GetService("Players")
local RunService   = game:GetService("RunService")
local Workspace    = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer  = Players.LocalPlayer

local function log(...)
    if CONFIG.Debug then
        print("[XyroHub]", ...)
    end
end

-- ============================================================
-- Remote discovery
-- ============================================================
local Remotes = {
    Steal      = nil,
    Hatch      = nil,
    Sell       = nil,
    Interact   = nil,
    Events     = {},
}

local function scanForRemotes()
    local candidates = {}
    for _, container in ipairs({ReplicatedStorage, Workspace, LocalPlayer}) do
        for _, obj in ipairs(container:GetDescendants()) do
            if obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") then
                table.insert(candidates, obj)
            end
        end
    end
    for _, r in ipairs(candidates) do
        local n = r.Name:lower()
        if not Remotes.Steal and (n:find("steal") or n:find("grab") or n:find("pick")) then
            Remotes.Steal = r
        elseif not Remotes.Hatch and (n:find("hatch") or n:find("open") or n:find("egg")) then
            Remotes.Hatch = r
        elseif not Remotes.Sell and (n:find("sell") or n:find("coin") or n:find("cash")) then
            Remotes.Sell = r
        elseif not Remotes.Interact and (n:find("interact") or n:find("touch") or n:find("use")) then
            Remotes.Interact = r
        end
        table.insert(Remotes.Events, r)
    end
    for _, override in ipairs(CONFIG.RemoteNames) do
        for _, r in ipairs(Remotes.Events) do
            if r.Name == override.name then
                Remotes[override.slot] = r
            end
        end
    end
    log("Remotes found:", #Remotes.Events,
        "Steal=", Remotes.Steal and Remotes.Steal.Name or "nil",
        "Hatch=", Remotes.Hatch and Remotes.Hatch.Name or "nil")
end

-- ============================================================
-- Entity scan: find egg objects in workspace
-- ============================================================
local function isEggPart(part)
    if not part or not part:IsA("BasePart") then return false end
    local n = part.Name:lower()
    if n:find("egg") or n:find("eggprop") or n:find("stealable") then
        return true
    end
    local parent = part.Parent
    if parent and (parent.Name:lower():find("egg") or parent:FindFirstChild("EggId")) then
        return true
    end
    return false
end

local function getEggList()
    local list = {}
    for _, obj in ipairs(Workspace:GetDescendants()) do
        if obj:IsA("BasePart") and isEggPart(obj) then
            table.insert(list, obj)
        end
    end
    return list
end

-- ============================================================
-- ESP
-- ============================================================
local ESPFolder = Instance.new("Folder")
ESPFolder.Name = "XyroHub_ESP"
ESPFolder.Parent = LocalPlayer:WaitForChild("PlayerGui")

local ESPCache = {}

local function createESP(part)
    if ESPCache[part] then return end
    local billboard = Instance.new("BillboardGui")
    billboard.Name = "XyroESP"
    billboard.Size = UDim2.new(0, 100, 0, 30)
    billboard.StudsOffset = Vector3.new(0, 3, 0)
    billboard.AlwaysOnTop = true
    billboard.Adornee = part
    billboard.Parent = ESPFolder

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 1, 0)
    label.BackgroundTransparency = 1
    label.Text = part.Name .. " [" .. math.floor((part.Position - LocalPlayer.Character.HumanoidRootPart.Position).Magnitude) .. "m]"
    label.TextColor3 = CONFIG.ESPTextColor
    label.TextStrokeTransparency = 0.4
    label.TextSize = 12
    label.Font = Enum.Font.GothamBold
    label.Parent = billboard

    local highlight = Instance.new("Highlight")
    highlight.FillColor = CONFIG.ESPColor
    highlight.OutlineColor = CONFIG.ESPColor
    highlight.FillTransparency = 0.7
    highlight.Adornee = part
    highlight.Parent = ESPFolder

    ESPCache[part] = {billboard = billboard, highlight = highlight, label = label}
end

local function removeESP(part)
    local c = ESPCache[part]
    if c then
        c.billboard:Destroy()
        c.highlight:Destroy()
        ESPCache[part] = nil
    end
end

local function updateESP()
    local eggs = getEggList()
    local seen = {}
    for _, egg in ipairs(eggs) do
        seen[egg] = true
        createESP(egg)
        local c = ESPCache[egg]
        if c and LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart") then
            local dist = (egg.Position - LocalPlayer.Character.HumanoidRootPart.Position).Magnitude
            c.label.Text = string.format("%s [%dm]", egg.Name, math.floor(dist))
        end
    end
    for part, _ in pairs(ESPCache) do
        if not seen[part] or not part.Parent then
            removeESP(part)
        end
    end
end

-- ============================================================
-- Auto Steal
-- ============================================================
local lastSteal = 0

local function trySteal()
    if not CONFIG.AutoSteal then return end
    if tick() - lastSteal < CONFIG.ScanInterval then return end
    lastSteal = tick()

    local char = LocalPlayer.Character
    if not char then return end
    local root = char:FindFirstChild("HumanoidRootPart")
    if not root then return end

    local nearest, nearestDist = nil, CONFIG.StealRadius
    for _, egg in ipairs(getEggList()) do
        local d = (egg.Position - root.Position).Magnitude
        if d < nearestDist then
            nearest, nearestDist = egg, d
        end
    end
    if not nearest then return end

    if Remotes.Steal then
        pcall(function()
            if Remotes.Steal:IsA("RemoteEvent") then
                Remotes.Steal:FireServer(nearest)
            else
                Remotes.Steal:InvokeServer(nearest)
            end
        end)
        log("Steal fired ->", nearest.Name)
    elseif Remotes.Interact then
        pcall(function()
            if Remotes.Interact:IsA("RemoteEvent") then
                Remotes.Interact:FireServer(nearest)
            else
                Remotes.Interact:InvokeServer(nearest)
            end
        end)
        log("Interact fired ->", nearest.Name)
    else
        pcall(function()
            nearest:FireTouchInterest(root, 0, false)
            nearest:FireTouchInterest(root, 0, true)
        end)
        log("Touch steal ->", nearest.Name)
    end
end

-- ============================================================
-- Auto Hatch
-- ============================================================
local function tryHatch()
    if not CONFIG.AutoHatch or not Remotes.Hatch then return end
    pcall(function()
        if Remotes.Hatch:IsA("RemoteEvent") then
            Remotes.Hatch:FireServer()
        else
            Remotes.Hatch:InvokeServer()
        end
    end)
end

-- ============================================================
-- UI
-- ============================================================
local function buildUI()
    local gui = Instance.new("ScreenGui")
    gui.Name = "XyroHub_UI"
    gui.ResetOnSpawn = false
    gui.Parent = LocalPlayer:WaitForChild("PlayerGui")

    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(0, 300, 0, 320)
    frame.Position = UDim2.new(0, 20, 0.5, -160)
    frame.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
    frame.BorderSizePixel = 0
    frame.Parent = gui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 40)
    title.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
    title.Text = "XyroHub — Standalone"
    title.TextColor3 = Color3.fromRGB(245, 245, 250)
    title.TextSize = 16
    title.Font = Enum.Font.GothamBold
    title.Parent = frame

    local y = 50
    local function addToggle(text, getter, setter)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, -20, 0, 38)
        btn.Position = UDim2.new(0, 10, 0, y)
        btn.BackgroundColor3 = getter() and Color3.fromRGB(40, 120, 70) or Color3.fromRGB(40, 40, 48)
        btn.Text = text .. ": " .. (getter() and "ON" or "OFF")
        btn.TextColor3 = Color3.fromRGB(230, 230, 240)
        btn.TextSize = 13
        btn.Font = Enum.Font.Gotham
        btn.Parent = frame
        btn.MouseButton1Click:Connect(function()
            setter(not getter())
            btn.BackgroundColor3 = getter() and Color3.fromRGB(40, 120, 70) or Color3.fromRGB(40, 40, 48)
            btn.Text = text .. ": " .. (getter() and "ON" or "OFF")
        end)
        y = y + 46
    end

    addToggle("Auto Steal", function() return CONFIG.AutoSteal end, function(v) CONFIG.AutoSteal = v end)
    addToggle("Auto Hatch", function() return CONFIG.AutoHatch end, function(v) CONFIG.AutoHatch = v end)
    addToggle("ESP",        function() return CONFIG.ESPEnabled end, function(v) CONFIG.ESPEnabled = v; ESPFolder.Parent = v and LocalPlayer.PlayerGui or nil end)

    local close = Instance.new("TextButton")
    close.Size = UDim2.new(0, 70, 0, 28)
    close.Position = UDim2.new(1, -80, 1, -36)
    close.BackgroundColor3 = Color3.fromRGB(110, 32, 38)
    close.Text = "Close"
    close.TextColor3 = Color3.fromRGB(255, 255, 255)
    close.TextSize = 12
    close.Font = Enum.Font.GothamBold
    close.Parent = frame
    close.MouseButton1Click:Connect(function()
        gui:Destroy()
    end)
end

-- ============================================================
-- Main loop
-- ============================================================
scanForRemotes()
buildUI()

RunService.Heartbeat:Connect(function()
    if CONFIG.ESPEnabled then
        updateESP()
    else
        for part, _ in pairs(ESPCache) do removeESP(part) end
    end
    trySteal()
    if CONFIG.AutoHatch and tick() % 2 < CONFIG.ScanInterval then
        tryHatch()
    end
end)

log("XyroHub standalone loaded. Toggle via UI.")
