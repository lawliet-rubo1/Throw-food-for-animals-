--[[
    RUBO HUB v4.0 | Throw Food For Animals
    Redesigned GUI + optimized logic (Mobile & PC)

    Controls:
      RightShift  -> show / hide hub
      Fly key     -> toggle fly (default F, changeable in Player tab)
      "R" button  -> show / hide hub (draggable, mobile friendly)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local function getCam() return workspace.CurrentCamera end

-- ==========================================
-- CLEANUP OLD INSTANCES
-- ==========================================
local HubName = "RuboHub_TFFA_v4"
local GuiParent = PlayerGui
pcall(function()
    if gethui then
        local h = gethui()
        if h then GuiParent = h end
    end
end)
for _, p in ipairs({PlayerGui, GuiParent}) do
    for _, n in ipairs({HubName, "RuboHub_TFFA_v3"}) do
        local old = p:FindFirstChild(n)
        if old then old:Destroy() end
    end
end

-- ==========================================
-- CONFIG & STATE
-- ==========================================
local Rarities = {"All", "Common", "Rare", "Epic", "Legendary", "Mythic"}
local FlyStyles = {"Glide", "Super", "Swim", "Spin", "Wave", "Hover"}
local FlyKeyOptions = {Enum.KeyCode.F, Enum.KeyCode.G, Enum.KeyCode.V, Enum.KeyCode.X, Enum.KeyCode.RightControl}
local FlyKeyNames = {"F", "G", "V", "X", "RightCtrl"}

local State = {
    AutoThrow = false, FastReveal = false, AutoTrain = false, AutoTrainingBonus = false,
    SmartTrainingCycles = false, AutoClaimFreeRewards = false, AutoClaimOffline = false,

    AutoBuyFood = false, AutoEquipBestFood = false, AutoUpgradeStand = false,
    AutoUpgradePlot = false, AutoApproachStations = false,

    AutoIndex = false, SmartIndexProgression = false, AutoEquipBestAnimals = false,
    AutoSellUnprotectedAnimals = false, AutoSellPets = false, AntiFullBackpack = false,
    RarityFilterIndex = 1, ProtectedPetFiltering = true,

    Fly = false, FlySpeed = 60, FlySmoothness = 12, FlyNoclip = true,
    FlyStyleIndex = 1, FlyKeyIndex = 1, FlyKey = Enum.KeyCode.F, MobileFlyControls = true,

    AntiAFK = true,
    TrainCyclePhase = "Train",
}

-- Remote keyword groups (used by both the loop and the "no remote found" warnings)
local K = {
    Throw = {"Throw", "Feed", "Launch"},
    Skip = {"Skip", "FastReveal", "InstantReveal", "SkipAnimation"},
    Train = {"Train", "Strength", "PullUp", "Lift", "Workout"},
    TrainBonus = {"TrainingBonus", "Bonus", "BoostClaim", "ClaimBonus"},
    FreeReward = {"FreeReward", "DailyReward", "Gift", "RewardClaim", "ClaimReward"},
    Offline = {"Offline", "OfflineReward", "OfflineEarnings", "ClaimOffline"},
    BuyFood = {"BuyFood", "PurchaseFood", "Buy"},
    UpgradeStand = {"UpgradeStand", "TrainStand", "StandUpgrade"},
    UpgradePlot = {"UpgradePlot", "PlotUpgrade", "BaseUpgrade", "UpgradeBase", "Upgrade"},
    Index = {"Index", "RegisterAnimal", "ClaimIndex", "UnlockAnimal"},
    EquipBest = {"EquipBest", "BestAnimal", "EquipPet"},
    SellAnimals = {"SellAnimal", "SellAll", "SellUnprotected"},
    SellPets = {"SellPet", "SellPets", "Sell"},
    SellFull = {"SellAll", "SellAnimal", "SellPet"},
}

local Theme = {
    Background = Color3.fromRGB(10, 10, 16),
    Surface = Color3.fromRGB(18, 18, 28),
    Card = Color3.fromRGB(25, 25, 39),
    Purple = Color3.fromRGB(157, 78, 221),
    Cyan = Color3.fromRGB(0, 245, 212),
    Text = Color3.fromRGB(246, 248, 255),
    SubText = Color3.fromRGB(158, 165, 195),
    AccentSoft = Color3.fromRGB(42, 24, 68),
    Danger = Color3.fromRGB(255, 82, 112),
    Warn = Color3.fromRGB(255, 190, 70),
}

-- ==========================================
-- LIFECYCLE
-- ==========================================
local Alive = true
local Connections = {}
local function Track(conn) table.insert(Connections, conn) return conn end

local StopFly -- forward declaration
local UpdateActiveCount = function() end
local ScreenGui

local function DestroyHub()
    Alive = false
    for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
    if StopFly then pcall(StopFly) end
    if ScreenGui then ScreenGui:Destroy() end
end

-- ==========================================
-- UI HELPERS
-- ==========================================
local function New(class, props)
    local inst = Instance.new(class)
    if inst:IsA("GuiObject") then
        inst.BorderSizePixel = 0
    end
    if inst:IsA("GuiButton") then
        inst.AutoButtonColor = false
    end
    for k, v in pairs(props) do
        if k ~= "Parent" then inst[k] = v end
    end
    if props.Parent then inst.Parent = props.Parent end
    return inst
end

local function Round(inst, r)
    return New("UICorner", {CornerRadius = UDim.new(0, r or 8), Parent = inst})
end

local function Stroke(inst, color, thickness, transparency)
    return New("UIStroke", {
        Color = color, Thickness = thickness or 1.2, Transparency = transparency or 0.4,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = inst,
    })
end

local function Label(parent, text, size, color, font, xAlign)
    return New("TextLabel", {
        BackgroundTransparency = 1, Text = text, TextSize = size or 13,
        TextColor3 = color or Theme.Text, Font = font or Enum.Font.GothamSemibold,
        TextXAlignment = xAlign or Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd, Parent = parent,
    })
end

local function MakeDraggable(handle, target, onClick)
    local dragging, dragStart, startPos, moved = false, nil, nil, false
    Track(handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging, moved = true, false
            dragStart, startPos = input.Position, target.Position
            local c; c = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    c:Disconnect()
                    if onClick and not moved then onClick() end
                end
            end)
        end
    end))
    Track(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - dragStart
            if d.Magnitude > 6 then moved = true end
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
end

-- ==========================================
-- ROOT GUI + LOADER
-- ==========================================
ScreenGui = New("ScreenGui", {
    Name = HubName, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    DisplayOrder = 999, Parent = GuiParent,
})

do
    local Loader = New("Frame", {
        Size = UDim2.new(0, 300, 0, 130), Position = UDim2.new(0.5, -150, 0.5, -65),
        BackgroundColor3 = Theme.Background, BackgroundTransparency = 0.05, Parent = ScreenGui,
    })
    Round(Loader, 14); Stroke(Loader, Theme.Purple, 1.4, 0.2)
    New("TextLabel", {
        Size = UDim2.new(1, 0, 0, 40), Position = UDim2.new(0, 0, 0, 14), BackgroundTransparency = 1,
        Text = "RUBO HUB  <font color='#9D4EDD'>v4.0</font>", RichText = true,
        Font = Enum.Font.GothamBlack, TextSize = 24, TextColor3 = Theme.Cyan, Parent = Loader,
    })
    local LoaderSub = Label(Loader, "Throw Food For Animals", 12, Theme.SubText, Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
    LoaderSub.Size, LoaderSub.Position = UDim2.new(1, 0, 0, 20), UDim2.new(0, 0, 0, 54)
    local BarBg = New("Frame", {Size = UDim2.new(0.84, 0, 0, 8), Position = UDim2.new(0.08, 0, 0, 92), BackgroundColor3 = Theme.Surface, Parent = Loader})
    Round(BarBg, 4)
    local BarFill = New("Frame", {Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.Cyan, Parent = BarBg})
    Round(BarFill, 4)
    TweenService:Create(BarFill, TweenInfo.new(0.9, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {Size = UDim2.new(1, 0, 1, 0)}):Play()
    task.wait(1.0)
    Loader:Destroy()
end

-- ==========================================
-- TOAST NOTIFICATIONS
-- ==========================================
local ToastHolder = New("Frame", {
    Size = UDim2.new(0, 240, 1, -20), Position = UDim2.new(1, -250, 0, 10),
    BackgroundTransparency = 1, Parent = ScreenGui,
})
New("UIListLayout", {
    Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Bottom,
    SortOrder = Enum.SortOrder.LayoutOrder, Parent = ToastHolder,
})

local function Notify(title, msg, color)
    if not Alive then return end
    color = color or Theme.Cyan
    local Toast = New("Frame", {Size = UDim2.new(1, 0, 0, 48), BackgroundColor3 = Theme.Surface, BackgroundTransparency = 0.04, Parent = ToastHolder})
    Round(Toast, 10); Stroke(Toast, color, 1.2, 0.35)
    Round(New("Frame", {Size = UDim2.new(0, 3, 1, -14), Position = UDim2.new(0, 8, 0, 7), BackgroundColor3 = color, Parent = Toast}), 2)
    local t = Label(Toast, title, 13, Theme.Text, Enum.Font.GothamBold)
    t.Size, t.Position = UDim2.new(1, -28, 0, 18), UDim2.new(0, 20, 0, 6)
    local m = Label(Toast, msg or "", 11, Theme.SubText, Enum.Font.Gotham)
    m.Size, m.Position = UDim2.new(1, -28, 0, 16), UDim2.new(0, 20, 0, 25)
    task.delay(3.2, function() if Toast.Parent then Toast:Destroy() end end)
end

-- ==========================================
-- MAIN WINDOW
-- ==========================================
local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local vp = getCam().ViewportSize
local hubW = isMobile and math.min(480, vp.X - 20) or 540
local hubH = isMobile and math.min(300, vp.Y - 20) or 360

local MainFrame = New("Frame", {
    Name = "MainFrame", Size = UDim2.new(0, hubW, 0, hubH),
    Position = UDim2.new(0.5, -hubW / 2, 0.5, -hubH / 2),
    BackgroundColor3 = Theme.Background, BackgroundTransparency = 0.04,
    ClipsDescendants = true, Parent = ScreenGui,
})
Round(MainFrame, 14); Stroke(MainFrame, Theme.Purple, 1.5, 0.25)

-- Header
local Header = New("Frame", {Size = UDim2.new(1, -12, 0, 36), Position = UDim2.new(0, 6, 0, 6), BackgroundColor3 = Theme.Surface, Parent = MainFrame})
Round(Header, 10)
New("UIGradient", {Color = ColorSequence.new(Theme.AccentSoft, Theme.Surface), Rotation = 0, Parent = Header})

local Title = New("TextLabel", {
    Size = UDim2.new(1, -90, 1, 0), Position = UDim2.new(0, 12, 0, 0), BackgroundTransparency = 1,
    Text = "RUBO HUB  <font color='#00F5D4'>•</font>  Throw Food For Animals", RichText = true,
    Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
    TextColor3 = Theme.Text, TextTruncate = Enum.TextTruncate.AtEnd, Parent = Header,
})

local function HeaderButton(text, xOff, color)
    local b = New("TextButton", {
        Size = UDim2.new(0, 26, 0, 26), Position = UDim2.new(1, xOff, 0.5, -13),
        BackgroundColor3 = Theme.Card, Text = text, Font = Enum.Font.GothamBold,
        TextSize = 14, TextColor3 = color, Parent = Header,
    })
    Round(b, 7); Stroke(b, color, 1.1, 0.5)
    return b
end
local MinBtn = HeaderButton("–", -62, Theme.Cyan)
local CloseBtn = HeaderButton("X", -32, Theme.Danger)

-- Body
local Body = New("Frame", {Size = UDim2.new(1, 0, 1, -48), Position = UDim2.new(0, 0, 0, 48), BackgroundTransparency = 1, Parent = MainFrame})

local Sidebar = New("Frame", {Size = UDim2.new(0, 108, 1, -8), Position = UDim2.new(0, 6, 0, 0), BackgroundColor3 = Theme.Surface, BackgroundTransparency = 0.25, Parent = Body})
Round(Sidebar, 10); Stroke(Sidebar, Theme.Purple, 1.1, 0.6)

local TabList = New("Frame", {Size = UDim2.new(1, -10, 1, -40), Position = UDim2.new(0, 5, 0, 6), BackgroundTransparency = 1, Parent = Sidebar})
New("UIListLayout", {Padding = UDim.new(0, 5), Parent = TabList})

local StatusLabel = Label(Sidebar, "0 active", 11, Theme.SubText, Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
StatusLabel.Size, StatusLabel.Position = UDim2.new(1, 0, 0, 24), UDim2.new(0, 0, 1, -28)

local PagesContainer = New("Frame", {Size = UDim2.new(1, -126, 1, -8), Position = UDim2.new(0, 120, 0, 0), BackgroundTransparency = 1, Parent = Body})

-- Window controls
MakeDraggable(Header, MainFrame)
local minimized = false
MinBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    Body.Visible = not minimized
    MinBtn.Text = minimized and "+" or "–"
    TweenService:Create(MainFrame, TweenInfo.new(0.2, Enum.EasingStyle.Quad), {
        Size = UDim2.new(0, hubW, 0, minimized and 48 or hubH)
    }):Play()
end)
CloseBtn.MouseButton1Click:Connect(DestroyHub)

-- Floating toggle button
local ToggleBtn = New("TextButton", {
    Name = "RuboToggle", Size = UDim2.new(0, 46, 0, 46), Position = UDim2.new(0, 14, 0.5, -23),
    BackgroundColor3 = Theme.Background, BackgroundTransparency = 0.08, Text = "R",
    Font = Enum.Font.GothamBlack, TextSize = 22, TextColor3 = Theme.Cyan, Parent = ScreenGui,
})
Round(ToggleBtn, 23); Stroke(ToggleBtn, Theme.Cyan, 1.5, 0.2)
MakeDraggable(ToggleBtn, ToggleBtn, function() MainFrame.Visible = not MainFrame.Visible end)

-- ==========================================
-- TABS & WIDGETS
-- ==========================================
local Tabs = {}
local function SelectTab(tab)
    for _, t in ipairs(Tabs) do
        local active = (t == tab)
        t.Page.Visible = active
        t.Bar.Visible = active
        TweenService:Create(t.Btn, TweenInfo.new(0.15), {
            BackgroundTransparency = active and 0.1 or 1,
            TextColor3 = active and Theme.Cyan or Theme.SubText,
        }):Play()
    end
end

local function CreateTab(name)
    local Btn = New("TextButton", {
        Size = UDim2.new(1, 0, 0, 32), BackgroundColor3 = Theme.AccentSoft, BackgroundTransparency = 1,
        Text = name, Font = Enum.Font.GothamSemibold, TextSize = 12, TextColor3 = Theme.SubText, Parent = TabList,
    })
    Round(Btn, 8)
    local Bar = New("Frame", {Size = UDim2.new(0, 3, 0, 16), Position = UDim2.new(0, 2, 0.5, -8), BackgroundColor3 = Theme.Cyan, Visible = false, Parent = Btn})
    Round(Bar, 2)

    local Page = New("ScrollingFrame", {
        Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.Cyan, CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false, Parent = PagesContainer,
    })
    New("UIListLayout", {Padding = UDim.new(0, 6), Parent = Page})
    New("UIPadding", {PaddingBottom = UDim.new(0, 8), PaddingRight = UDim.new(0, 4), Parent = Page})

    local tab = {Btn = Btn, Bar = Bar, Page = Page}
    table.insert(Tabs, tab)
    Btn.MouseButton1Click:Connect(function() SelectTab(tab) end)
    return Page
end

local function AddSection(page, text)
    local l = Label(page, string.upper(text), 11, Theme.Purple, Enum.Font.GothamBold)
    l.Size = UDim2.new(1, -6, 0, 18)
    return l
end

-- Remote lookup cache (avoids scanning ReplicatedStorage every tick)
local RemoteCache = {}
local function CollectRemotes(keywords)
    local key = table.concat(keywords, "|")
    local cached = RemoteCache[key]
    if cached then return cached end
    local list, lowered = {}, {}
    for _, kw in ipairs(keywords) do table.insert(lowered, kw:lower()) end
    for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
        if obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") then
            local n = obj.Name:lower()
            for _, kw in ipairs(lowered) do
                if n:find(kw, 1, true) then
                    table.insert(list, obj)
                    break
                end
            end
        end
    end
    RemoteCache[key] = list
    return list
end
Track(ReplicatedStorage.DescendantAdded:Connect(function(d)
    if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then table.clear(RemoteCache) end
end))
Track(ReplicatedStorage.DescendantRemoving:Connect(function(d)
    if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then table.clear(RemoteCache) end
end))

local function FireRemotes(keywords, ...)
    local args = table.pack(...)
    for _, r in ipairs(CollectRemotes(keywords)) do
        if r.Parent then
            if r:IsA("RemoteEvent") then
                pcall(function() r:FireServer(table.unpack(args, 1, args.n)) end)
            else
                task.spawn(function() pcall(function() r:InvokeServer(table.unpack(args, 1, args.n)) end) end)
            end
        end
    end
end

-- Toggle row
local FeatureKeys = {}
local ToggleSetters, ToggleRefresh = {}, {}

local function AddToggle(page, label, stateKey, opts)
    opts = opts or {}
    local h = opts.desc and 50 or 38
    local Row = New("TextButton", {Size = UDim2.new(1, -6, 0, h), BackgroundColor3 = Theme.Surface, BackgroundTransparency = 0.2, Text = "", Parent = page})
    Round(Row, 9)
    local RowStroke = Stroke(Row, Theme.Purple, 1.2, 0.55)

    local L = Label(Row, label, 13, Theme.Text, Enum.Font.GothamSemibold)
    L.Size = UDim2.new(1, -70, 0, opts.desc and 18 or h)
    L.Position = UDim2.new(0, 12, 0, opts.desc and 8 or 0)
    if opts.desc then
        local D = Label(Row, opts.desc, 11, Theme.SubText, Enum.Font.Gotham)
        D.Size, D.Position = UDim2.new(1, -70, 0, 16), UDim2.new(0, 12, 0, 27)
    end

    local Track_ = New("Frame", {Size = UDim2.new(0, 42, 0, 22), Position = UDim2.new(1, -52, 0.5, -11), BackgroundColor3 = Theme.Background, Parent = Row})
    Round(Track_, 11)
    local TrackStroke = Stroke(Track_, Theme.SubText, 1.2, 0.4)
    local Knob = New("Frame", {Size = UDim2.new(0, 16, 0, 16), Position = UDim2.new(0, 3, 0.5, -8), BackgroundColor3 = Theme.SubText, Parent = Track_})
    Round(Knob, 8)

    local function Refresh()
        local on = State[stateKey]
        local info = TweenInfo.new(0.15)
        TweenService:Create(Knob, info, {
            Position = on and UDim2.new(1, -19, 0.5, -8) or UDim2.new(0, 3, 0.5, -8),
            BackgroundColor3 = on and Theme.Cyan or Theme.SubText,
        }):Play()
        TweenService:Create(Track_, info, {BackgroundColor3 = on and Theme.AccentSoft or Theme.Background}):Play()
        TrackStroke.Color = on and Theme.Cyan or Theme.SubText
        RowStroke.Color = on and Theme.Cyan or Theme.Purple
        RowStroke.Transparency = on and 0.3 or 0.55
    end

    local function Set(value)
        State[stateKey] = value
        Refresh()
        UpdateActiveCount()
        if value and opts.keywords and #CollectRemotes(opts.keywords) == 0 then
            Notify(label, "No matching remote found - may not work", Theme.Warn)
        end
        if opts.callback then opts.callback(value) end
    end

    Row.MouseButton1Click:Connect(function() Set(not State[stateKey]) end)
    Refresh()

    if opts.feature then table.insert(FeatureKeys, stateKey) end
    ToggleSetters[stateKey] = Set
    ToggleRefresh[stateKey] = Refresh
    return Set
end

local function AddCycle(page, label, options, stateKey, onChanged)
    local Row = New("TextButton", {Size = UDim2.new(1, -6, 0, 38), BackgroundColor3 = Theme.Surface, BackgroundTransparency = 0.2, Text = "", Parent = page})
    Round(Row, 9); Stroke(Row, Theme.Cyan, 1.2, 0.6)
    local L = Label(Row, label, 13, Theme.Text, Enum.Font.GothamSemibold)
    L.Size, L.Position = UDim2.new(0.5, -12, 1, 0), UDim2.new(0, 12, 0, 0)
    local V = Label(Row, "", 12, Theme.Cyan, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
    V.Size, V.Position = UDim2.new(0.5, -14, 1, 0), UDim2.new(0.5, 0, 0, 0)
    local function Refresh() V.Text = "‹  " .. tostring(options[State[stateKey]]) .. "  ›" end
    Row.MouseButton1Click:Connect(function()
        State[stateKey] = (State[stateKey] % #options) + 1
        Refresh()
        if onChanged then onChanged(options[State[stateKey]], State[stateKey]) end
    end)
    Refresh()
end

local function AddSlider(page, label, stateKey, minV, maxV, step)
    local Row = New("Frame", {Size = UDim2.new(1, -6, 0, 52), BackgroundColor3 = Theme.Surface, BackgroundTransparency = 0.2, Parent = page})
    Round(Row, 9); Stroke(Row, Theme.Purple, 1.2, 0.55)
    local L = Label(Row, label, 13, Theme.Text, Enum.Font.GothamSemibold)
    L.Size, L.Position = UDim2.new(0.6, -12, 0, 22), UDim2.new(0, 12, 0, 4)
    local V = Label(Row, "", 12, Theme.Cyan, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
    V.Size, V.Position = UDim2.new(0.4, -14, 0, 22), UDim2.new(0.6, 0, 0, 4)

    local Bar = New("Frame", {Size = UDim2.new(1, -28, 0, 6), Position = UDim2.new(0, 14, 0, 36), BackgroundColor3 = Theme.Background, Parent = Row})
    Round(Bar, 3)
    local Fill = New("Frame", {Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.Cyan, Parent = Bar})
    Round(Fill, 3)
    local Knob = New("Frame", {Size = UDim2.new(0, 14, 0, 14), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), BackgroundColor3 = Theme.Text, Parent = Bar})
    Round(Knob, 7)
    local Hit = New("TextButton", {Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 0, 24), BackgroundTransparency = 1, Text = "", Parent = Row})

    local function Visual()
        local a = (State[stateKey] - minV) / (maxV - minV)
        Fill.Size = UDim2.new(a, 0, 1, 0)
        Knob.Position = UDim2.new(a, 0, 0.5, 0)
        V.Text = tostring(State[stateKey])
    end
    local function SetFromX(x)
        local rel = math.clamp((x - Bar.AbsolutePosition.X) / math.max(Bar.AbsoluteSize.X, 1), 0, 1)
        local v = minV + rel * (maxV - minV)
        v = math.clamp(math.floor(v / step + 0.5) * step, minV, maxV)
        State[stateKey] = v
        Visual()
    end

    local dragging = false
    local page_ = page
    Hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            page_.ScrollingEnabled = false
            SetFromX(input.Position.X)
        end
    end)
    Track(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            SetFromX(input.Position.X)
        end
    end))
    Track(UserInputService.InputEnded:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            page_.ScrollingEnabled = true
        end
    end))
    Visual()
end

local function AddButton(page, text, color, callback)
    local B = New("TextButton", {Size = UDim2.new(1, -6, 0, 36), BackgroundColor3 = Theme.Surface, BackgroundTransparency = 0.15, Text = text, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = color, Parent = page})
    Round(B, 9); Stroke(B, color, 1.2, 0.4)
    B.MouseButton1Click:Connect(callback)
    return B
end

local function AddInfo(page, text)
    local L = New("TextLabel", {
        Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
        Text = text, RichText = true, TextWrapped = true, Font = Enum.Font.Gotham, TextSize = 12,
        TextColor3 = Theme.SubText, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Parent = page,
    })
    return L
end

UpdateActiveCount = function()
    local n = 0
    for _, key in ipairs(FeatureKeys) do
        if State[key] then n += 1 end
    end
    StatusLabel.Text = n .. " active"
    StatusLabel.TextColor3 = n > 0 and Theme.Cyan or Theme.SubText
end

-- ==========================================
-- FLY SYSTEM
-- ==========================================
local flyBodyVel, flyBodyGyro, flyAnimPhase = nil, nil, 0
local mobileFly = {Up = false, Down = false, Forward = false}

StopFly = function()
    if flyBodyVel then flyBodyVel:Destroy() flyBodyVel = nil end
    if flyBodyGyro then flyBodyGyro:Destroy() flyBodyGyro = nil end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then hum.PlatformStand = false end
end

local function StartFly()
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root or not hum then return end
    StopFly()
    hum.PlatformStand = true
    flyBodyVel = New("BodyVelocity", {Name = "RuboFlyVel", MaxForce = Vector3.new(1e6, 1e6, 1e6), Velocity = Vector3.zero, Parent = root})
    flyBodyGyro = New("BodyGyro", {Name = "RuboFlyGyro", MaxTorque = Vector3.new(1e6, 1e6, 1e6), P = 12000, D = 400, CFrame = getCam().CFrame, Parent = root})
end

local function SetFlyEnabled(enabled)
    State.Fly = enabled
    if ToggleRefresh.Fly then ToggleRefresh.Fly() end
    UpdateActiveCount()
    if enabled then StartFly() else StopFly() end
end

-- Mobile fly pad
local FlyPad = New("Frame", {
    Name = "MobileFlyPad", Size = UDim2.new(0, 150, 0, 96), Position = UDim2.new(1, -166, 0.55, -48),
    BackgroundColor3 = Theme.Background, BackgroundTransparency = 0.2, Visible = false, Parent = ScreenGui,
})
Round(FlyPad, 12); Stroke(FlyPad, Theme.Cyan, 1.3, 0.35)

local function PadButton(text, pos, size, key)
    local b = New("TextButton", {Size = size, Position = pos, BackgroundColor3 = Theme.Surface, Text = text, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Theme.Cyan, Parent = FlyPad})
    Round(b, 8); Stroke(b, Theme.Purple, 1.2, 0.35)
    b.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            mobileFly[key] = true
            b.BackgroundColor3 = Theme.AccentSoft
        end
    end)
    b.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            mobileFly[key] = false
            b.BackgroundColor3 = Theme.Surface
        end
    end)
end
PadButton("FWD", UDim2.new(0, 8, 0, 8), UDim2.new(0, 62, 0, 80), "Forward")
PadButton("UP", UDim2.new(0, 78, 0, 8), UDim2.new(0, 64, 0, 38), "Up")
PadButton("DOWN", UDim2.new(0, 78, 0, 50), UDim2.new(0, 64, 0, 38), "Down")

-- ==========================================
-- BUILD TABS
-- ==========================================
local FarmTab = CreateTab("AutoFarm")
local UpgradesTab = CreateTab("Upgrades")
local AnimalsTab = CreateTab("Animals")
local PlayerTab = CreateTab("Player")
local InfoTab = CreateTab("Info")

-- AutoFarm
AddSection(FarmTab, "Combat loop")
AddToggle(FarmTab, "Auto Throw", "AutoThrow", {desc = "Throws food continuously", keywords = K.Throw, feature = true})
AddToggle(FarmTab, "Fast Reveal", "FastReveal", {desc = "Skips reveal animations", keywords = K.Skip, feature = true})
AddSection(FarmTab, "Training")
AddToggle(FarmTab, "Auto Train", "AutoTrain", {desc = "Trains strength automatically", keywords = K.Train, feature = true})
AddToggle(FarmTab, "Auto Training Bonus", "AutoTrainingBonus", {desc = "Claims training bonuses", keywords = K.TrainBonus, feature = true})
AddToggle(FarmTab, "Smart Training Cycles", "SmartTrainingCycles", {desc = "Alternates train / throw phases", feature = true})
AddSection(FarmTab, "Rewards")
AddToggle(FarmTab, "Auto Claim Free Rewards", "AutoClaimFreeRewards", {desc = "Daily / gift rewards", keywords = K.FreeReward, feature = true})
AddToggle(FarmTab, "Auto Claim Offline", "AutoClaimOffline", {desc = "Collects offline earnings", keywords = K.Offline, feature = true})

-- Upgrades
AddSection(UpgradesTab, "Food")
AddToggle(UpgradesTab, "Auto Buy Food", "AutoBuyFood", {desc = "Buys food when available", keywords = K.BuyFood, feature = true})
AddToggle(UpgradesTab, "Auto Equip Best Food", "AutoEquipBestFood", {desc = "Holds your highest-tier food", feature = true})
AddSection(UpgradesTab, "Upgrades")
AddToggle(UpgradesTab, "Auto Upgrade Stand", "AutoUpgradeStand", {desc = "Training stand upgrades", keywords = K.UpgradeStand, feature = true})
AddToggle(UpgradesTab, "Auto Upgrade Plot", "AutoUpgradePlot", {desc = "Plot / base upgrades", keywords = K.UpgradePlot, feature = true})
AddToggle(UpgradesTab, "Auto Approach Stations", "AutoApproachStations", {desc = "Walks between upgrade stations", feature = true})

-- Animals
AddSection(AnimalsTab, "Collection")
AddToggle(AnimalsTab, "Auto Index", "AutoIndex", {desc = "Registers animals in the index", keywords = K.Index, feature = true})
AddToggle(AnimalsTab, "Smart Index Progression", "SmartIndexProgression", {desc = "Same remotes, progression-aware", keywords = K.Index, feature = true})
AddToggle(AnimalsTab, "Auto Equip Best Animals", "AutoEquipBestAnimals", {desc = "Equips your strongest team", keywords = K.EquipBest, feature = true})
AddSection(AnimalsTab, "Selling")
AddCycle(AnimalsTab, "Rarity Filter", Rarities, "RarityFilterIndex")
AddToggle(AnimalsTab, "Protected Pet Filtering", "ProtectedPetFiltering", {desc = "Never sell favorited / locked"})
AddToggle(AnimalsTab, "Auto Sell Unprotected", "AutoSellUnprotectedAnimals", {desc = "Sells animals by rarity filter", keywords = K.SellAnimals, feature = true})
AddToggle(AnimalsTab, "Auto Sell Pets", "AutoSellPets", {desc = "Sells pets by rarity filter", keywords = K.SellPets, feature = true})
AddToggle(AnimalsTab, "Anti Full Backpack", "AntiFullBackpack", {desc = "Sells when backpack nears full", keywords = K.SellFull, feature = true})

-- Player
AddSection(PlayerTab, "Fly")
AddToggle(PlayerTab, "Fly", "Fly", {desc = "Hotkey or toggle here", feature = true, callback = function(v) SetFlyEnabled(v) end})
AddSlider(PlayerTab, "Fly Speed", "FlySpeed", 15, 250, 5)
AddSlider(PlayerTab, "Fly Smoothness", "FlySmoothness", 2, 30, 1)
AddCycle(PlayerTab, "Fly Style", FlyStyles, "FlyStyleIndex")
AddCycle(PlayerTab, "Fly Keybind", FlyKeyNames, "FlyKeyIndex", function(_, idx) State.FlyKey = FlyKeyOptions[idx] end)
AddToggle(PlayerTab, "Fly Noclip", "FlyNoclip", {desc = "Pass through walls while flying"})
AddToggle(PlayerTab, "Mobile Fly Controls", "MobileFlyControls", {desc = "On-screen UP / DOWN / FWD pad"})

-- Info
AddSection(InfoTab, "Utility")
AddToggle(InfoTab, "Anti AFK", "AntiAFK", {desc = "Prevents idle kick"})
AddButton(InfoTab, "Scan Game Remotes", Theme.Cyan, function()
    table.clear(RemoteCache)
    local found, total = 0, 0
    for name, kws in pairs(K) do
        total += 1
        local list = CollectRemotes(kws)
        if #list > 0 then found += 1 end
        local names = {}
        for _, r in ipairs(list) do table.insert(names, r:GetFullName()) end
        print(("[RuboHub] %s -> %d remote(s) %s"):format(name, #list, table.concat(names, ", ")))
    end
    Notify("Scan complete", found .. "/" .. total .. " groups matched (see F9 console)", found > 0 and Theme.Cyan or Theme.Warn)
end)
AddButton(InfoTab, "Disable All Features", Theme.Warn, function()
    for _, key in ipairs(FeatureKeys) do
        if State[key] and ToggleSetters[key] then ToggleSetters[key](false) end
    end
    Notify("All features disabled", "", Theme.Warn)
end)
AddButton(InfoTab, "Destroy Hub", Theme.Danger, DestroyHub)
AddSection(InfoTab, "How it works")
AddInfo(InfoTab, "Features fire game remotes by name keywords, so they depend on how this game names them. If a toggle warns <b>No matching remote found</b>, that feature will not do anything in the current game version. Use <b>Scan Game Remotes</b> and check the F9 console to see what was matched.\n\n<b>RightShift</b> hides the hub. The <b>R</b> button can be dragged anywhere.")

SelectTab(Tabs[1])
UpdateActiveCount()

-- ==========================================
-- GAME HELPERS
-- ==========================================
local function EquipBestFoodTool()
    local char = LocalPlayer.Character
    local backpack = LocalPlayer:FindFirstChild("Backpack")
    if not char or not backpack then return end

    local function Score(tool)
        if not tool:IsA("Tool") then return -1 end
        local score, n = 1, tool.Name:lower()
        for idx, r in ipairs(Rarities) do
            if r ~= "All" and n:find(r:lower(), 1, true) then score = idx * 10 end
        end
        local num = n:match("(%d+)")
        if num then score += tonumber(num) end
        return score
    end

    local best, bestScore = nil, -1
    for _, container in ipairs({backpack, char}) do
        for _, item in ipairs(container:GetChildren()) do
            local s = Score(item)
            if s > bestScore then best, bestScore = item, s end
        end
    end
    if best and best.Parent ~= char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then hum:EquipTool(best) else best.Parent = char end
    end
end

local function SkipRevealAnimations()
    if getconnections then
        for _, gui in ipairs(PlayerGui:GetDescendants()) do
            if (gui:IsA("TextButton") or gui:IsA("ImageButton")) and gui.Visible and not gui:IsDescendantOf(ScreenGui) then
                local n = gui.Name:lower()
                if n:find("reveal") or n:find("unbox") or n:find("hatch") or n:find("animation") or n:find("skip") then
                    pcall(function()
                        for _, conn in ipairs(getconnections(gui.MouseButton1Click)) do conn:Fire() end
                    end)
                end
            end
        end
    end
    FireRemotes(K.Skip)
end

-- Station walker (cached, round-robin with dwell time)
local stations, stationIdx, stationScanAt, arrivedAt = {}, 1, 0, nil
local StationKeywords = {"stand", "upgrade", "plot", "shop", "food"}
local function RefreshStations()
    stations, stationIdx, arrivedAt = {}, 1, nil
    local char = LocalPlayer.Character
    for _, obj in ipairs(workspace:GetDescendants()) do
        if #stations >= 15 then break end
        if not (char and obj:IsDescendantOf(char)) then
            local n = obj.Name:lower()
            for _, kw in ipairs(StationKeywords) do
                if n:find(kw, 1, true) then
                    local part = obj:IsA("BasePart") and obj or (obj:IsA("Model") and (obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")))
                    if part then table.insert(stations, part) end
                    break
                end
            end
        end
    end
    stationScanAt = os.clock()
end

local function ApproachStations()
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root or not hum or State.Fly then return end
    if #stations == 0 or os.clock() - stationScanAt > 20 then RefreshStations() end
    if #stations == 0 then return end

    local target = stations[stationIdx]
    if not target or not target.Parent then
        stationIdx = (stationIdx % #stations) + 1
        return
    end
    if (root.Position - target.Position).Magnitude <= 8 then
        arrivedAt = arrivedAt or os.clock()
        if os.clock() - arrivedAt > 2.5 then
            stationIdx = (stationIdx % #stations) + 1
            arrivedAt = nil
        end
    else
        arrivedAt = nil
        hum:MoveTo(target.Position + Vector3.new(0, 2, 0))
    end
end

-- ==========================================
-- INPUT
-- ==========================================
Track(UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == State.FlyKey then
        SetFlyEnabled(not State.Fly)
    elseif input.KeyCode == Enum.KeyCode.RightShift then
        MainFrame.Visible = not MainFrame.Visible
    end
end))

-- ==========================================
-- AUTOMATION LOOP
-- ==========================================
local function Tick(counter)
    local rarity = Rarities[State.RarityFilterIndex]

    if State.AutoThrow then
        FireRemotes(K.Throw, 1)
        local char = LocalPlayer.Character
        local tool = char and char:FindFirstChildOfClass("Tool")
        if tool then pcall(function() tool:Activate() end) end
    end

    if State.FastReveal and counter % 3 == 0 then SkipRevealAnimations() end

    if State.SmartTrainingCycles then
        if counter % 15 == 0 then
            State.TrainCyclePhase = (State.TrainCyclePhase == "Train") and "Throw" or "Train"
        end
    else
        State.TrainCyclePhase = "Train"
    end

    if State.AutoTrain and State.TrainCyclePhase == "Train" then FireRemotes(K.Train) end
    if State.AutoTrainingBonus then FireRemotes(K.TrainBonus) end
    if State.AutoClaimFreeRewards then FireRemotes(K.FreeReward) end
    if State.AutoClaimOffline then FireRemotes(K.Offline) end

    if State.AutoEquipBestFood then EquipBestFoodTool() end
    if State.AutoBuyFood then FireRemotes(K.BuyFood) end
    if State.AutoUpgradeStand then FireRemotes(K.UpgradeStand) end
    if State.AutoUpgradePlot then FireRemotes(K.UpgradePlot) end
    if State.AutoApproachStations and (State.AutoBuyFood or State.AutoUpgradeStand or State.AutoUpgradePlot) then
        ApproachStations()
    end

    if State.AutoIndex or State.SmartIndexProgression then FireRemotes(K.Index) end
    if State.AutoEquipBestAnimals then FireRemotes(K.EquipBest) end
    if State.AutoSellUnprotectedAnimals then FireRemotes(K.SellAnimals, rarity, State.ProtectedPetFiltering) end
    if State.AutoSellPets then FireRemotes(K.SellPets, rarity, State.ProtectedPetFiltering) end

    if State.AntiFullBackpack then
        local backpack = LocalPlayer:FindFirstChild("Backpack")
        if backpack and #backpack:GetChildren() >= 25 then
            FireRemotes(K.SellFull, rarity, State.ProtectedPetFiltering)
        end
    end
end

task.spawn(function()
    local counter, warned = 0, false
    while Alive do
        task.wait(0.22)
        counter += 1
        local ok, err = pcall(Tick, counter)
        if not ok and not warned then
            warned = true
            warn("[RuboHub] loop error: " .. tostring(err))
            Notify("Loop error", "Check F9 console", Theme.Danger)
        end
    end
end)

-- ==========================================
-- FLY RENDER LOOP
-- ==========================================
Track(RunService.RenderStepped:Connect(function(dt)
    FlyPad.Visible = State.Fly and State.MobileFlyControls and UserInputService.TouchEnabled

    local char = LocalPlayer.Character
    if not char then return end
    local root = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not root or not hum then return end
    local cam = getCam()

    if not State.Fly then
        if flyBodyVel or flyBodyGyro then StopFly() end
        return
    end

    if not flyBodyVel or not flyBodyVel.Parent or not flyBodyGyro or not flyBodyGyro.Parent then
        StartFly()
        if not flyBodyVel then return end
    end

    if State.FlyNoclip then
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then part.CanCollide = false end
        end
    end

    local moveDir = hum.MoveDirection
    local vertical = 0
    if UserInputService:IsKeyDown(Enum.KeyCode.Space) or mobileFly.Up then vertical += 1 end
    if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.C) or mobileFly.Down then vertical -= 1 end
    if mobileFly.Forward and moveDir.Magnitude < 0.1 then
        local look = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
        if look.Magnitude > 0 then moveDir = look.Unit end
    end

    local desiredVel = (moveDir * State.FlySpeed) + Vector3.new(0, vertical * State.FlySpeed, 0)
    flyAnimPhase += dt * (4 + State.FlySpeed * 0.08)

    local style = FlyStyles[State.FlyStyleIndex]
    local speedRatio = math.clamp(desiredVel.Magnitude / math.max(State.FlySpeed, 1), 0, 1)
    local tiltX, tiltZ = 0, 0
    if style == "Glide" then
        tiltX = math.rad(-14 * speedRatio)
    elseif style == "Super" then
        tiltX = math.rad(-45 * speedRatio)
    elseif style == "Swim" then
        desiredVel += Vector3.new(0, math.sin(flyAnimPhase) * 6, 0)
        tiltX = math.rad(-25 + math.cos(flyAnimPhase) * 10)
    elseif style == "Spin" then
        tiltZ = flyAnimPhase * 2.2
    elseif style == "Wave" then
        desiredVel += Vector3.new(0, math.sin(flyAnimPhase * 1.4) * 10, 0)
    elseif style == "Hover" then
        desiredVel += Vector3.new(0, math.cos(flyAnimPhase * 0.8) * 3.5, 0)
    end

    local alpha = math.clamp(dt * State.FlySmoothness, 0.02, 1)
    flyBodyVel.Velocity = flyBodyVel.Velocity:Lerp(desiredVel, alpha)

    local target = CFrame.lookAt(root.Position, root.Position + cam.CFrame.LookVector) * CFrame.Angles(tiltX, 0, tiltZ)
    flyBodyGyro.CFrame = flyBodyGyro.CFrame:Lerp(target, alpha)
end))

-- ==========================================
-- ANTI AFK
-- ==========================================
Track(LocalPlayer.Idled:Connect(function()
    if State.AntiAFK then
        pcall(function()
            local cam = getCam()
            VirtualUser:Button2Down(Vector2.new(0, 0), cam.CFrame)
            task.wait(0.4)
            VirtualUser:Button2Up(Vector2.new(0, 0), cam.CFrame)
        end)
    end
end))

Notify("Rubo Hub v4.0 loaded", isMobile and "Tap R to open / close" or "RightShift to open / close")
