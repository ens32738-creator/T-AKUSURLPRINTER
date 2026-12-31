-- T-AKUS PRINTER V1.10
-- Full build with all fixes:
--   * Paint mode read from UI (never overwritten)
--   * Tight paint tolerance (0.02) + loose fallback after max attempts
--   * Safe Enum.Material resolution (Smooth -> SmoothPlastic, no enum crash)
--   * Material attempt tracking
--   * Fast mode: uiColorWait 0.006, doubleFire on, tight tolerance, more sweeps
--   * 32x32 camera zoomed out (no FOV cutoff)
--   * 64x64 paint chunk width = 2
--   * 64x64 per-line verify enabled
--   * scanGlobal covers ALL player folders under workspace.Bricks
--   * High sweep caps + gapfill attempts

print("[T-Akus] loading V1.10...")

local okLoad, errLoad = pcall(function()

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local SERVICE = "https://takus-printer.onrender.com"
local DISCORD_INVITE = "https://www.discord.gg/sqZwmQMKg5"

local ALPHA_THRESHOLD  = 128

local MUSIC_ID         = "rbxassetid://1836640373"
local MUSIC_VOLUME     = 0.5
local musicEnabled     = false
local musicSound       = nil
local stopMusic

local HOTKEY_TOGGLE    = Enum.KeyCode.F2
local HOTKEY_STOP      = Enum.KeyCode.F3

local CHUNK_MOVE_WAIT     = 0.065
local CHUNK_MOVE_CLOSE    = 0.085
local CHUNK_MOVE_ULTRA    = 0.105
local CORNER_WAIT         = 0.16
local LINE_SETTLE         = 0.14
local PAINT_SETTLE        = 0.14
local BUILD_DELAY         = 0.013
local PAINT_DELAY         = 0.035
local PAINT_DOUBLE_GAP    = 0.010
local MATERIAL_FIRE_GAP   = 0.012

local LINE_RETRIES        = 4

local PAINT_MATCH_TOL         = 0.02
local PAINT_MATCH_TOL_LOOSE   = 0.08
local MAX_ATTEMPTS_PER_BRICK  = 10
local MAX_MATERIAL_ATTEMPTS   = 4

local SWEEP_STALL_LIMIT   = 4
local PAINT_STALL_LIMIT   = 5
local FINAL_PAINT_CAP     = 30

local BUILD_SWEEPS_64     = 8
local BUILD_SWEEPS_32     = 6
local PAINT_SWEEPS_64     = 8
local PAINT_SWEEPS_32     = 6

local FIX_SETTLE_WAIT     = 0.40
local FIX_FIRE_WAIT       = 0.22
local FIX_MAX_ATTEMPTS_BUILD = 5
local FIX_MAX_ATTEMPTS_PAINT = 8
local FIX_DISTANCES       = {2.5, 1.8, 3.2, 2.2, 2.8, 2.0, 3.0, 2.4}
local FIX_VERT_UP         = 0.5
local FIX_FLAT_UP         = 4.2

local VERT_BACK_NORMAL    = 3.2
local VERT_BACK_CLOSE     = 2.8
local VERT_BACK_ULTRA     = 2.5
local VERT_UP             = 2.8

local CORNER_VERT_BACK    = 3.0
local CORNER_VERT_UP      = 1.2
local CORNER_FLAT_UP      = 4.2

local FLAT_UP_NORMAL      = 5.2
local FLAT_UP_CLOSE       = 4.8
local FLAT_UP_ULTRA       = 4.5

local BUILD_MODE          = "Detailed"
local PAINT_MATER_FORCED  = "Smooth"

local MAIN_W = 350
local MAIN_H = 506
local PREVIEW_SIZE = 168

local RATE_LIMIT  = 350
local RATE_WINDOW = 1.0

local http = request or http_request
if not http and syn then http = syn.request end

local parent = game:GetService("CoreGui")
pcall(function() if gethui then parent = gethui() end end)
pcall(function()
    local old = parent:FindFirstChild("TAkusPrinter")
    if old then old:Destroy() end
end)

local gui = Instance.new("ScreenGui")
gui.Name = "TAkusPrinter"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 999
gui.Parent = parent

local function make(class, props, parentObject)
    local obj = Instance.new(class)
    for k, v in pairs(props) do obj[k] = v end
    obj.Parent = parentObject
    return obj
end
local function round(obj, radius) make("UICorner", {CornerRadius = UDim.new(0, radius or 8)}, obj) end
local function outline(obj, color) make("UIStroke", {Color = color or Color3.fromRGB(190,70,40), Thickness = 1}, obj) end

local function copyToClipboard(text)
    if setclipboard then
        if pcall(setclipboard, text) then return true end
    end
    if toclipboard then
        if pcall(toclipboard, text) then return true end
    end
    return false
end

local accent = Color3.fromRGB(255,95,45)
local dark   = Color3.fromRGB(20,13,13)
local panel  = Color3.fromRGB(38,23,23)
local white  = Color3.fromRGB(250,240,235)
local muted  = Color3.fromRGB(185,150,140)

-- ====== GUI ======
local main = make("Frame", {
    Name = "Main", Size = UDim2.fromOffset(MAIN_W, MAIN_H),
    AnchorPoint = Vector2.new(0.5,0.5), Position = UDim2.fromScale(0.5,0.5),
    BackgroundColor3 = dark, BorderSizePixel = 0, ClipsDescendants = true
}, gui)
round(main,12); outline(main)

local uiScale = Instance.new("UIScale")
uiScale.Parent = main

local restore = make("TextButton", {
    Size = UDim2.fromOffset(115,38), AnchorPoint = Vector2.new(0,0.5),
    Position = UDim2.new(0,12,0.5,0), Text = "T-AKUS  +",
    TextColor3 = white, BackgroundColor3 = panel, Font = Enum.Font.GothamBold,
    TextSize = 13, Visible = false, Active = true
}, gui)
round(restore,9); outline(restore)

local restoreScale = Instance.new("UIScale")
restoreScale.Parent = restore

local function updateScale()
    local camera = workspace.CurrentCamera
    if not camera then return end
    local v = camera.ViewportSize
    local s = math.min(
        1,
        math.max(0.1, (v.X - 24) / MAIN_W),
        math.max(0.1, (v.Y - 24) / MAIN_H)
    )
    uiScale.Scale = s
    restoreScale.Scale = s
end

local cameraConnection
local function bindCamera()
    if cameraConnection then cameraConnection:Disconnect() end
    local camera = workspace.CurrentCamera
    if camera then
        cameraConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
    end
    updateScale()
end
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
bindCamera()

local header = make("Frame", { Size = UDim2.new(1,0,0,60), BackgroundColor3 = panel, BorderSizePixel = 0 }, main)
round(header,12)

make("TextLabel", {
    Position = UDim2.fromOffset(10,0), Size = UDim2.new(1,-200,1,0),
    BackgroundTransparency = 1, Text = "T-AKUS / PRINTER V1.10",
    TextColor3 = white, Font = Enum.Font.GothamBold, TextScaled = true,
    TextXAlignment = Enum.TextXAlignment.Left, ClipsDescendants = true
}, header)

local timerLabel = make("TextLabel", {
    Position = UDim2.new(1,-180,0,2), Size = UDim2.fromOffset(90,26),
    BackgroundTransparency = 1, Text = "00:00", TextColor3 = accent,
    Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Right,
}, header)

local etaVisible = false
local etaLabel = make("TextLabel", {
    Position = UDim2.new(1,-180,0,28), Size = UDim2.fromOffset(90,28),
    BackgroundTransparency = 1, Text = "ETA --:--", TextColor3 = Color3.fromRGB(255,200,100),
    Font = Enum.Font.GothamBold, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Right,
    Visible = false
}, header)

local minimize = make("TextButton", {
    Position = UDim2.new(1,-80,0,5), Size = UDim2.fromOffset(32,32),
    Text = "—", TextSize = 18, TextColor3 = white,
    BackgroundColor3 = Color3.fromRGB(55,35,35), Font = Enum.Font.GothamBold
}, header)
round(minimize,7)

local close = make("TextButton", {
    Position = UDim2.new(1,-43,0,5), Size = UDim2.fromOffset(32,32),
    Text = "×", TextSize = 20, TextColor3 = white,
    BackgroundColor3 = Color3.fromRGB(150,45,45), Font = Enum.Font.GothamBold
}, header)
round(close,7)

local etaToggle = make("TextButton", {
    Position = UDim2.new(1,-43,0,39), Size = UDim2.fromOffset(32,18),
    Text = "ETA", TextSize = 9, TextColor3 = white,
    BackgroundColor3 = Color3.fromRGB(70,35,30), Font = Enum.Font.GothamBold
}, header)
round(etaToggle,5); outline(etaToggle, accent)

etaToggle.MouseButton1Click:Connect(function()
    etaVisible = not etaVisible
    etaToggle.BackgroundColor3 = etaVisible and accent or Color3.fromRGB(70,35,30)
    etaLabel.Visible = etaVisible
    if not etaVisible then etaLabel.Text = "ETA --:--" end
end)

local dragging, dragStart, startPosition = false, nil, nil
header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true; dragStart = input.Position; startPosition = main.Position
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        main.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
end)

local restoreDragging, restoreDragStart, restoreStartPos, restoreMoved = false, nil, nil, false
restore.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        restoreDragging = true; restoreMoved = false; restoreDragStart = input.Position; restoreStartPos = restore.Position
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if restoreDragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - restoreDragStart
        if delta.Magnitude > 4 then restoreMoved = true end
        restore.Position = UDim2.new(restoreStartPos.X.Scale, restoreStartPos.X.Offset + delta.X, restoreStartPos.Y.Scale, restoreStartPos.Y.Offset + delta.Y)
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then restoreDragging = false end
end)

minimize.MouseButton1Click:Connect(function() main.Visible = false; restore.Visible = true end)
restore.MouseButton1Click:Connect(function()
    if restoreMoved then restoreMoved = false; return end
    main.Visible = true; restore.Visible = false
end)
close.MouseButton1Click:Connect(function() if stopMusic then stopMusic() end gui:Destroy() end)

local content = make("Frame", { Position = UDim2.fromOffset(12,66), Size = UDim2.new(1,-24,1,-74), BackgroundTransparency = 1 }, main)

make("TextLabel", {
    Size = UDim2.new(1,0,0,18), BackgroundTransparency = 1, Text = "IMAGE SOURCE / DECAL ID",
    TextColor3 = muted, Font = Enum.Font.GothamBold, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left
}, content)

local urlBox = make("TextBox", {
    Position = UDim2.fromOffset(0,20), Size = UDim2.new(1,-42,0,34),
    BackgroundColor3 = panel, TextColor3 = white, PlaceholderColor3 = muted,
    PlaceholderText = "Decal ID or PNG/JPG URL...", Text = "",
    ClearTextOnFocus = false, TextSize = 12, Font = Enum.Font.Gotham,
    TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = false, MultiLine = false, ClipsDescendants = true
}, content)
round(urlBox,7); outline(urlBox,Color3.fromRGB(75,45,45))
make("UIPadding", { PaddingLeft = UDim.new(0,8), PaddingRight = UDim.new(0,8) }, urlBox)

local clearUrl = make("TextButton", {
    Position = UDim2.new(1,-36,0,24), Size = UDim2.fromOffset(34,26),
    BackgroundColor3 = Color3.fromRGB(85,45,45), Text = "×", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 15
}, content)
round(clearUrl,6); outline(clearUrl,Color3.fromRGB(130,65,55))
clearUrl.MouseButton1Click:Connect(function() urlBox.Text = "" end)

local fetch = make("TextButton", {
    Position = UDim2.fromOffset(0,60), Size = UDim2.new(1,0,0,34),
    BackgroundColor3 = accent, Text = "FETCH IMAGE", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 12
}, content)
round(fetch,7)

local busy = false
local isPrinting = false
local cancelRequested = false
local resolution = 32
local pixelData = nil
local pixelDataResolution = nil
local orientation = "Vertical"
local fastMode = false

local previewTitle = make("TextLabel", {
    Position = UDim2.fromOffset(0,100), Size = UDim2.new(1,-130,0,22),
    BackgroundTransparency = 1, Text = "32 × 32 PREVIEW", TextColor3 = muted,
    Font = Enum.Font.GothamBold, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left
}, content)

local resolution32 = make("TextButton", {
    Position = UDim2.new(1,-126,0,98), Size = UDim2.fromOffset(60,24),
    BackgroundColor3 = accent, Text = "32×32", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 9
}, content)
round(resolution32,6)

local resolution64 = make("TextButton", {
    Position = UDim2.new(1,-62,0,98), Size = UDim2.fromOffset(60,24),
    BackgroundColor3 = Color3.fromRGB(55,35,35), Text = "64×64", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 9
}, content)
round(resolution64,6)

local preview = make("Frame", {
    Position = UDim2.fromOffset(0,124), Size = UDim2.fromOffset(PREVIEW_SIZE,PREVIEW_SIZE),
    BackgroundColor3 = Color3.fromRGB(35,28,28), BorderSizePixel = 0, ClipsDescendants = true
}, content)
round(preview,5)

local gridLayout = make("UIGridLayout", {
    CellSize = UDim2.new(1/32,0,1/32,0), CellPadding = UDim2.fromOffset(0,0),
    SortOrder = Enum.SortOrder.LayoutOrder, FillDirection = Enum.FillDirection.Horizontal,
    FillDirectionMaxCells = 32, HorizontalAlignment = Enum.HorizontalAlignment.Left,
    VerticalAlignment = Enum.VerticalAlignment.Top
}, preview)

local status = make("TextLabel", {
    Position = UDim2.fromOffset(0,296), Size = UDim2.new(1,0,0,20),
    BackgroundTransparency = 1, Text = "Status: Waiting for image", TextColor3 = muted,
    Font = Enum.Font.Gotham, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd, ClipsDescendants = true
}, content)

local orientationButton = make("TextButton", {
    Position = UDim2.fromOffset(0,320), Size = UDim2.fromOffset(125,30),
    BackgroundColor3 = panel, Text = "Orient: Vertical", TextColor3 = white,
    Font = Enum.Font.Gotham, TextSize = 10
}, content)
round(orientationButton,7)
orientationButton.MouseButton1Click:Connect(function()
    if isPrinting then return end
    orientation = orientation == "Vertical" and "Flat" or "Vertical"
    orientationButton.Text = "Orient: " .. orientation
end)

local printButton = make("TextButton", {
    Position = UDim2.fromOffset(131,320), Size = UDim2.fromOffset(115,30),
    BackgroundColor3 = accent, Text = "PLACE 32×32", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 10
}, content)
round(printButton,7)

local stopButton = make("TextButton", {
    Position = UDim2.fromOffset(252,320), Size = UDim2.fromOffset(74,30),
    BackgroundColor3 = Color3.fromRGB(150,40,40), Text = "STOP", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 10, Visible = false
}, content)
round(stopButton,7)

local resumeButton = make("TextButton", {
    Position = UDim2.fromOffset(0,356), Size = UDim2.fromOffset(104,30),
    BackgroundColor3 = Color3.fromRGB(155,65,35), Text = "RESUME", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 10
}, content)
round(resumeButton,7); outline(resumeButton, Color3.fromRGB(230,120,60))

local fastButton = make("TextButton", {
    Position = UDim2.fromOffset(111,356), Size = UDim2.fromOffset(104,30),
    BackgroundColor3 = panel, Text = "FAST: OFF", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 10, Active = true
}, content)
round(fastButton,7); outline(fastButton, Color3.fromRGB(180,120,60))

fastButton.MouseButton1Click:Connect(function()
    fastMode = not fastMode
    if fastMode then
        fastButton.Text = "FAST: ON"
        fastButton.BackgroundColor3 = Color3.fromRGB(200,90,40)
    else
        fastButton.Text = "FAST: OFF"
        fastButton.BackgroundColor3 = panel
    end
    print(string.format("[T-Akus] FAST: %s%s", fastMode and "ON" or "OFF", isPrinting and " (next print)" or ""))
end)

local musicButton = make("TextButton", {
    Position = UDim2.fromOffset(222,356), Size = UDim2.fromOffset(104,30),
    BackgroundColor3 = panel, Text = "MUSIC: OFF", TextColor3 = white,
    Font = Enum.Font.Gotham, TextSize = 10
}, content)
round(musicButton,7)

local discordButton = make("TextButton", {
    Position = UDim2.fromOffset(0,392), Size = UDim2.new(1,0,0,30),
    BackgroundColor3 = panel, Text = "DISCORD  •  COPY INVITE", TextColor3 = white,
    Font = Enum.Font.GothamBold, TextSize = 10, Active = true
}, content)
round(discordButton,7); outline(discordButton, accent)

local discordFeedbackGen = 0
discordButton.MouseButton1Click:Connect(function()
    local ok = copyToClipboard(DISCORD_INVITE)
    discordFeedbackGen = discordFeedbackGen + 1
    local myGen = discordFeedbackGen
    if ok then
        discordButton.Text = "COPIED!  " .. DISCORD_INVITE
        discordButton.BackgroundColor3 = accent
        status.Text = "Status: Discord invite copied"
        status.TextColor3 = Color3.fromRGB(90,230,160)
    else
        discordButton.Text = "CLIPBOARD UNAVAILABLE — " .. DISCORD_INVITE
        status.Text = "Status: Executor has no clipboard (setclipboard)"
        status.TextColor3 = Color3.fromRGB(255,150,100)
    end
    task.delay(2, function()
        if discordFeedbackGen == myGen and discordButton and discordButton.Parent then
            discordButton.Text = "DISCORD  •  COPY INVITE"
            discordButton.BackgroundColor3 = panel
        end
    end)
end)

-- ===== HELPERS =====
local function getChar() return Players.LocalPlayer.Character or Players.LocalPlayer.CharacterAdded:Wait() end
local function findTool(name)
    local char = getChar()
    local bp = Players.LocalPlayer:FindFirstChildOfClass("Backpack")
    return (char and char:FindFirstChild(name)) or (bp and bp:FindFirstChild(name))
end
local function equipToolFast(name)
    local char = getChar()
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return nil end
    local tool = findTool(name)
    if not tool then return nil end
    if tool.Parent ~= char then
        pcall(function() hum:EquipTool(tool) end)
        task.wait(0.10)
    end
    return tool
end
local function readBtnText(btn)
    if not btn then return "" end
    if btn:IsA("TextButton") and btn.Text ~= "" then return btn.Text end
    local lbl = btn:FindFirstChild("Label")
    if lbl and lbl:IsA("TextLabel") and lbl.Text ~= "" then return lbl.Text end
    if btn:IsA("TextLabel") and btn.Text ~= "" then return btn.Text end
    return ""
end
local function toHalf(v) return math.floor(v) + 0.5 end
local function setUiColor(color)
    local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
    local pui = pg and pg:FindFirstChild("Paint")
    if not pui then return end
    local cObj = pui:FindFirstChild("Color")
    if not cObj then return end
    local vObj = cObj:FindFirstChild("Value")
    if vObj and vObj:IsA("Color3Value") then vObj.Value = color end
    if vObj and vObj:IsA("GuiObject") then vObj.BackgroundColor3 = color end
    if cObj:IsA("GuiObject") then cObj.BackgroundColor3 = color end
end
local function forceBuildUI(modeText)
    local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
    local bUI = pg and pg:FindFirstChild("Build")
    if not bUI then return end
    local btn = bUI:FindFirstChild("Button")
    if not btn then return end
    pcall(function() btn.Text = modeText end)
    local lbl = btn:FindFirstChild("Label")
    if lbl then pcall(function() lbl.Text = modeText end) end
end
local function forcePaintMaterialSmooth()
    local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
    local pui = pg and pg:FindFirstChild("Paint")
    if not pui then return end
    local m = pui:FindFirstChild("Mater")
    if not m then return end
    local v = m:FindFirstChild("Value")
    if v and v:IsA("TextLabel") then pcall(function() v.Text = PAINT_MATER_FORCED end) end
    if m:IsA("TextLabel") then pcall(function() m.Text = PAINT_MATER_FORCED end) end
    if m:IsA("TextButton") and m.Text ~= PAINT_MATER_FORCED then
        pcall(function() m.Text = PAINT_MATER_FORCED end)
    end
end
local function getEventFromTool(tool)
    if not tool then return nil end
    local s = tool:FindFirstChild("Script")
    return s and s:FindFirstChild("Event")
end
local function getMyBricks(waitTime)
    local root2 = workspace:FindFirstChild("Bricks")
    if not root2 then return nil end
    if waitTime then return root2:FindFirstChild(Players.LocalPlayer.Name) or root2:WaitForChild(Players.LocalPlayer.Name, waitTime) end
    return root2:FindFirstChild(Players.LocalPlayer.Name)
end

local function getAllBricks()
    local root2 = workspace:FindFirstChild("Bricks")
    if not root2 then return {} end
    local all = {}
    for _, folder in ipairs(root2:GetChildren()) do
        if folder:IsA("Folder") or folder:IsA("Model") then
            for _, b in ipairs(folder:GetChildren()) do
                if b:IsA("BasePart") then
                    table.insert(all, b)
                end
            end
        end
    end
    return all
end

local FACE_OFFSETS = {
    [Enum.NormalId.Top]    = Vector3.new(0, 1, 0),
    [Enum.NormalId.Bottom] = Vector3.new(0, -1, 0),
    [Enum.NormalId.Right]  = Vector3.new(1, 0, 0),
    [Enum.NormalId.Left]   = Vector3.new(-1, 0, 0),
    [Enum.NormalId.Back]   = Vector3.new(0, 0, 1),
    [Enum.NormalId.Front]  = Vector3.new(0, 0, -1),
}
local function faceForNormal(normal)
    local ax, ay, az = math.abs(normal.X), math.abs(normal.Y), math.abs(normal.Z)
    if ay >= ax and ay >= az then return normal.Y >= 0 and Enum.NormalId.Top or Enum.NormalId.Bottom
    elseif ax >= az then return normal.X >= 0 and Enum.NormalId.Right or Enum.NormalId.Left
    else return normal.Z >= 0 and Enum.NormalId.Back or Enum.NormalId.Front end
end
local function q3(v) return math.floor(v.X*2+0.5), math.floor(v.Y*2+0.5), math.floor(v.Z*2+0.5) end
local function fmtTime(sec)
    sec = math.max(0, sec)
    local m = math.floor(sec / 60); local s = math.floor(sec % 60)
    return string.format("%02d:%02d", m, s)
end

local function v2t(v) return {x = v.X, y = v.Y, z = v.Z} end
local function t2v(t) return Vector3.new(t.x, t.y, t.z) end
local function cf2t(cf)
    return { pos = v2t(cf.Position), right = v2t(cf.RightVector), up = v2t(cf.UpVector), look = v2t(cf.LookVector) }
end
local function t2cf(t) return CFrame.fromMatrix(t2v(t.pos), t2v(t.right), t2v(t.up), -t2v(t.look)) end

local function clearPreview()
    for _, child in ipairs(preview:GetChildren()) do if child:IsA("Frame") then child:Destroy() end end
end

local function updateResolutionUI()
    previewTitle.Text = tostring(resolution) .. " × " .. tostring(resolution) .. " PREVIEW"
    gridLayout.CellSize = UDim2.new(1/resolution,0, 1/resolution,0)
    gridLayout.FillDirectionMaxCells = resolution
    printButton.Text = "PLACE " .. tostring(resolution) .. "×" .. tostring(resolution)
    resolution32.BackgroundColor3 = (resolution == 32) and accent or Color3.fromRGB(55,35,35)
    resolution64.BackgroundColor3 = (resolution == 64) and accent or Color3.fromRGB(55,35,35)
end

local function drawPixels(pixels, size)
    clearPreview()
    gridLayout.CellSize = UDim2.new(1/size,0, 1/size,0)
    gridLayout.FillDirectionMaxCells = size
    for index = 1, #pixels do
        local pixel = pixels[index]
        local r = math.clamp(tonumber(pixel[1]) or 0,0,255)
        local g = math.clamp(tonumber(pixel[2]) or 0,0,255)
        local b = math.clamp(tonumber(pixel[3]) or 0,0,255)
        local a = math.clamp(tonumber(pixel[4]) or 255,0,255)
        local transparency = 1 - (a / 255)
        make("Frame", {
            Name = "Pixel" .. index, LayoutOrder = index, BorderSizePixel = 0,
            BackgroundColor3 = Color3.fromRGB(r,g,b), BackgroundTransparency = transparency
        }, preview)
    end
end

-- ===== RATE LIMITER =====
local fireTimes = {}
local function rateLimitWait()
    local now = tick()
    local cutoff = now - RATE_WINDOW
    while #fireTimes > 0 and fireTimes[1] < cutoff do
        table.remove(fireTimes, 1)
    end
    if #fireTimes >= RATE_LIMIT then
        local waitTime = (fireTimes[1] + RATE_WINDOW) - now
        if waitTime > 0 then task.wait(waitTime) end
        now = tick()
        cutoff = now - RATE_WINDOW
        while #fireTimes > 0 and fireTimes[1] < cutoff do
            table.remove(fireTimes, 1)
        end
    end
    table.insert(fireTimes, tick())
end

-- ===== MUSIC =====
local MUSIC_TAG = "TAkusMusic_v210"
local function getSearchRoots()
    local roots = {}
    if SoundService then table.insert(roots, SoundService) end
    if parent then table.insert(roots, parent) end
    local lp = Players.LocalPlayer
    if lp then
        table.insert(roots, lp)
        local pg = lp:FindFirstChild("PlayerGui"); if pg then table.insert(roots, pg) end
    end
    if workspace then table.insert(roots, workspace) end
    return roots
end
local function isOurMusic(d)
    if not d or not d:IsA("Sound") then return false end
    if d.Name == MUSIC_TAG or d.Name == "TAkusMusic" or d.Name == "TAkusMusic_v202" then return true end
    local attrOk, attr = pcall(function() return d:GetAttribute("TAkusMusic") end)
    if attrOk and attr == true then return true end
    local idOk, id = pcall(function() return d.SoundId end)
    if idOk and type(id) == "string" then
        if id == MUSIC_ID or id == "rbxassetid://1836640373" then return true end
    end
    return false
end
stopMusic = function()
    if musicSound then
        local s = musicSound; musicSound = nil
        pcall(function() s:Stop() end); pcall(function() s:Destroy() end)
    end
    for _, root2 in ipairs(getSearchRoots()) do
        local ok, list = pcall(function() return root2:GetDescendants() end)
        if ok and list then
            for _, d in ipairs(list) do
                if isOurMusic(d) then pcall(function() d:Stop() end); pcall(function() d:Destroy() end) end
            end
        end
    end
end
local function startMusic()
    if not musicEnabled then return end
    if musicSound and musicSound.Parent and musicSound.IsPlaying then return end
    stopMusic()
    local s = Instance.new("Sound")
    s.Name = MUSIC_TAG; s:SetAttribute("TAkusMusic", true)
    s.SoundId = MUSIC_ID; s.Volume = MUSIC_VOLUME; s.Looped = true
    s.Parent = SoundService; musicSound = s
    pcall(function() s:Play() end)
end
stopMusic()
musicButton.MouseButton1Click:Connect(function()
    musicEnabled = not musicEnabled
    if musicEnabled then
        musicButton.Text = "MUSIC: ON"; musicButton.BackgroundColor3 = Color3.fromRGB(60,150,110); startMusic()
    else
        musicButton.Text = "MUSIC: OFF"; musicButton.BackgroundColor3 = panel; stopMusic()
    end
end)

-- ===== RESUME STATE =====
local RESUME_FILE = "TAkusPrinter_resume.json"
local RESUME_KEY  = "_TAkusResumeState"

local function isValidResumeState(st)
    return st and st.saved
       and (st.N == 32 or st.N == 64)
       and type(st.pixelData) == "table"
       and #st.pixelData == st.N * st.N
       and type(st.origRot) == "table"
       and type(st.startCorner) == "table"
       and type(st.widthAxis) == "table"
       and type(st.depthAxis) == "table"
       and type(st.wallNormal) == "table"
end

local function saveResumeState(state)
    _G[RESUME_KEY] = state
    if writefile then pcall(function() writefile(RESUME_FILE, HttpService:JSONEncode(state)) end) end
end
local function loadResumeState()
    local st = _G[RESUME_KEY]
    if isValidResumeState(st) then return st end
    if readfile and isfile then
        local ok, exists = pcall(function() return isfile(RESUME_FILE) end)
        if ok and exists then
            local ok2, content = pcall(function() return readfile(RESUME_FILE) end)
            if ok2 and content then
                local ok3, tbl = pcall(function() return HttpService:JSONDecode(content) end)
                if ok3 and isValidResumeState(tbl) then _G[RESUME_KEY] = tbl; return tbl end
            end
        end
    end
    return nil
end
local function clearResumeState()
    _G[RESUME_KEY] = nil
    if delfile then pcall(function() delfile(RESUME_FILE) end) end
end

stopButton.MouseButton1Click:Connect(function()
    if isPrinting then
        cancelRequested = true
        status.Text = "Status: Cancelling..."
        status.TextColor3 = Color3.fromRGB(255,180,100)
    end
end)

-- ===== MAIN PRINT =====
local function doPrint(resumeState)
    if isPrinting then return end
    if not resumeState then
        if not pixelData or not pixelDataResolution or pixelDataResolution ~= resolution then
            status.Text = "Status: Fetch an image first"; status.TextColor3 = Color3.fromRGB(255,150,100); return
        end
        local N0 = resolution
        if #pixelData ~= N0 * N0 then
            status.Text = "Status: Pixel data does not match resolution"; status.TextColor3 = Color3.fromRGB(255,150,100); return
        end
    end

    local N = resumeState and resumeState.N or resolution
    if resumeState then
        if type(resumeState.pixelData) ~= "table" or #resumeState.pixelData ~= N * N then
            status.Text = "Status: Resume state corrupt"
            status.TextColor3 = Color3.fromRGB(255,110,110)
            clearResumeState()
            return
        end
        pixelData = resumeState.pixelData
        pixelDataResolution = resumeState.N
        orientation = resumeState.orientation or "Vertical"
        resolution = resumeState.N
        updateResolutionUI()
        drawPixels(pixelData, resolution)
    end

    isPrinting = true
    cancelRequested = false
    printButton.Text = "PLACING..."
    stopButton.Visible = true
    resolution32.Active = false
    resolution64.Active = false
    status.Text = "Status: Preparing grid..."
    status.TextColor3 = muted
    if timerLabel then timerLabel.Text = "00:00" end
    if etaLabel then etaLabel.Text = "ETA --:--" end
    if musicEnabled then startMusic() end

    local currentProgress = 0
    local lastShownEta = math.huge

    task.spawn(function()
        local pinning = false
        local currentHoverCF = nil
        local pinHrp, pinHum = nil, nil
        local savedOrigCF, savedOrigAnchored, savedOrigPlatform
        local camConn, savedCamType, savedCamCFrame
        local camLock = { active = false, cf = nil }
        local deathConn = nil
        local state = nil
        local printStartTime = tick()
        local lastNetOwnerAt = 0

        task.spawn(function()
            while isPrinting do
                local elapsed = tick() - printStartTime
                if timerLabel and timerLabel.Parent then timerLabel.Text = fmtTime(elapsed) end
                if etaVisible and etaLabel and etaLabel.Parent then
                    if currentProgress > 0.03 and currentProgress < 0.999 then
                        local remaining = elapsed * (1 - currentProgress) / currentProgress
                        if remaining > lastShownEta then remaining = lastShownEta end
                        if remaining < 0 then remaining = 0 end
                        lastShownEta = remaining
                        etaLabel.Text = "ETA " .. fmtTime(remaining)
                    elseif currentProgress >= 0.999 then
                        lastShownEta = 0
                        etaLabel.Text = "ETA 00:00"
                    else
                        etaLabel.Text = "ETA --:--"
                    end
                end
                task.wait(0.25)
            end
            if timerLabel and timerLabel.Parent then timerLabel.Text = fmtTime(tick() - printStartTime) end
            if etaLabel and etaLabel.Parent then etaLabel.Text = "ETA --:--" end
        end)

        local IS_64 = (N >= 64)
        local fast = fastMode
        local paintChunkWidth = 2

        local cfg = IS_64 and {
            chunkW = 16,
            chunkWait = 0.025, chunkClose = 0.035, chunkUltra = 0.045,
            jumpDist = 80, jumpSettle = 0.02,
            cornerWait = 0.06, buildDelay = 0.008, paintDelay = 0.015, uiColorWait = 0.005,
            doubleFire = false, lineSettle = 0.06, paintSettle = 0.06,
            fixSettle = 0.25, fixFire = 0.12,
            skipLineVerify = false,
            sweepWait = 0.30,
            paintStallLimit = PAINT_STALL_LIMIT,
        } or {
            chunkW = 2,
            chunkWait = CHUNK_MOVE_WAIT, chunkClose = CHUNK_MOVE_CLOSE, chunkUltra = CHUNK_MOVE_ULTRA,
            jumpDist = 80, jumpSettle = 0.02,
            cornerWait = CORNER_WAIT, buildDelay = BUILD_DELAY, paintDelay = PAINT_DELAY, uiColorWait = 0.012,
            doubleFire = true, lineSettle = LINE_SETTLE, paintSettle = PAINT_SETTLE,
            fixSettle = FIX_SETTLE_WAIT, fixFire = FIX_FIRE_WAIT,
            skipLineVerify = false,
            sweepWait = 0.45,
            paintStallLimit = PAINT_STALL_LIMIT,
        }

        local activePaintTol          = fast and 0.02 or PAINT_MATCH_TOL
        local activeLineRetries       = fast and 2  or LINE_RETRIES
        local activeBuildSweepCap     = fast and 5  or (IS_64 and BUILD_SWEEPS_64 or BUILD_SWEEPS_32)
        local activeBuildStall        = fast and 3  or SWEEP_STALL_LIMIT
        local activePaintSweepCap     = fast and 8  or (IS_64 and PAINT_SWEEPS_64 or PAINT_SWEEPS_32)
        local activePaintStall        = fast and 5  or PAINT_STALL_LIMIT
        local activeFinalCap          = fast and 15 or FINAL_PAINT_CAP
        local activeFixBuildAttempts  = fast and 2  or FIX_MAX_ATTEMPTS_BUILD
        local activeFixPaintAttempts  = fast and 3  or FIX_MAX_ATTEMPTS_PAINT

        if fast then
            cfg.chunkWait     = 0.012
            cfg.chunkClose    = 0.018
            cfg.chunkUltra    = 0.025
            cfg.cornerWait    = 0.03
            cfg.buildDelay    = 0.004
            cfg.paintDelay    = 0.012
            cfg.uiColorWait   = 0.006
            cfg.doubleFire    = true
            cfg.lineSettle    = 0.03
            cfg.paintSettle   = 0.05
            cfg.fixSettle     = 0.10
            cfg.fixFire       = 0.05
            cfg.skipLineVerify = true
            cfg.sweepWait     = 0.20
            cfg.paintStallLimit = 5
        end

        local ok, err = pcall(function()
            local player = Players.LocalPlayer
            local char = getChar()
            local hrp = char:WaitForChild("HumanoidRootPart", 5)
            local hum = char:FindFirstChildOfClass("Humanoid")
            if not hrp then error("No HumanoidRootPart") end
            pinHrp, pinHum = hrp, hum

            local origCF = hrp.CFrame
            savedOrigCF = origCF
            savedOrigAnchored = hrp.Anchored
            savedOrigPlatform = hum and hum.PlatformStand
            local origRot = origCF - origCF.Position

            do
                local cam = workspace.CurrentCamera
                if cam then savedCamType = cam.CameraType; savedCamCFrame = cam.CFrame end
            end

            if hum then
                deathConn = hum.Died:Connect(function()
                    print("[T-Akus] Character died - cancelling print & unlocking camera")
                    cancelRequested = true
                    camLock.active = false
                    if camConn then pcall(function() camConn:Disconnect() end); camConn = nil end
                    pcall(function() RunService:UnbindFromRenderStep("TAkusCamLock") end)
                    local camNow = workspace.CurrentCamera
                    if camNow and savedCamType then
                        if savedCamCFrame then camNow.CFrame = savedCamCFrame end
                        camNow.CameraType = savedCamType
                    end
                end)
            end

            local widthAxis, depthAxis, wallNormal, startCorner, origRotUse
            if resumeState then
                widthAxis = t2v(resumeState.widthAxis)
                depthAxis = t2v(resumeState.depthAxis)
                wallNormal = t2v(resumeState.wallNormal)
                startCorner = t2v(resumeState.startCorner)
                origRotUse = t2cf(resumeState.origRot)
                origRot = origRotUse
            else
                local look = origCF.LookVector
                local flatLook = Vector3.new(look.X, 0, look.Z)
                if flatLook.Magnitude < 0.01 then flatLook = Vector3.new(0,0,-1) end
                flatLook = flatLook.Unit
                local right = origCF.RightVector
                local flatRight = Vector3.new(right.X, 0, right.Z)
                if flatRight.Magnitude < 0.01 then flatRight = Vector3.new(1,0,0) end
                flatRight = flatRight.Unit
                local useXForWidth = math.abs(flatRight.X) >= math.abs(flatRight.Z)
                if useXForWidth then
                    widthAxis = Vector3.new(1,0,0); depthAxis = Vector3.new(0,0,1)
                    if depthAxis:Dot(flatLook) < 0 then depthAxis = -depthAxis end
                    wallNormal = -depthAxis
                else
                    widthAxis = Vector3.new(0,0,1); depthAxis = Vector3.new(1,0,0)
                    if depthAxis:Dot(flatLook) < 0 then depthAxis = -depthAxis end
                    wallNormal = -depthAxis
                end
                local probePos = origCF.Position + flatLook * 4
                local rp = RaycastParams.new()
                rp.FilterType = Enum.RaycastFilterType.Exclude
                rp.FilterDescendantsInstances = {char}
                local res = workspace:Raycast(probePos + Vector3.new(0,8,0), Vector3.new(0,-40,0), rp)
                local groundY = res and res.Position.Y or (probePos.Y - 2.5)
                local baseY = math.floor(groundY) + 0.5
                local baseX = toHalf(probePos.X); local baseZ = toHalf(probePos.Z)
                local halfSpan = N / 2 - 0.5
                startCorner = Vector3.new(baseX, baseY, baseZ) - widthAxis * halfSpan
                origRotUse = origRot
            end

            local function enforceCam()
                if not camLock.active then return end
                local c = workspace.CurrentCamera
                if not c then return end
                pcall(function()
                    if c.CameraType ~= Enum.CameraType.Scriptable then c.CameraType = Enum.CameraType.Scriptable end
                    c.CFrame = camLock.cf
                end)
            end

            -- Camera zoomed out so 32x32 fits in vertical FOV
            do
                local centerOffset = (N - 1) / 2
                local gridCenter
                if orientation == "Vertical" then
                    gridCenter = startCorner + widthAxis * centerOffset + Vector3.new(0, centerOffset, 0)
                else
                    gridCenter = startCorner + widthAxis * centerOffset + depthAxis * centerOffset
                end
                local camPos
                if orientation == "Vertical" then
                    local backDist = N * 0.95
                    local upDist   = N * 0.35
                    camPos = gridCenter + wallNormal * backDist + Vector3.new(0, upDist, 0)
                else
                    local backDist = N * 0.65
                    local upDist   = N * 1.10
                    camPos = gridCenter + Vector3.new(0, upDist, 0) + wallNormal * backDist
                end
                camLock.cf = CFrame.lookAt(camPos, gridCenter)
                camLock.active = true
                enforceCam()
                camConn = RunService.RenderStepped:Connect(enforceCam)
                pcall(function()
                    RunService:UnbindFromRenderStep("TAkusCamLock")
                    RunService:BindToRenderStep("TAkusCamLock", Enum.RenderPriority.Last.Value, enforceCam)
                end)
                task.spawn(function()
                    while pinning and camLock.active do
                        task.wait(0.3)
                        if pinning and camLock.active then enforceCam() end
                    end
                end)
            end

            if not resumeState then
                state = {
                    saved = true, timestamp = tick(), N = N, orientation = orientation,
                    pixelData = pixelData, origRot = cf2t(origRotUse),
                    startCorner = v2t(startCorner), widthAxis = v2t(widthAxis),
                    depthAxis = v2t(depthAxis), wallNormal = v2t(wallNormal),
                    progressY = -1, phase = "init",
                }
                saveResumeState(state)
            else
                state = resumeState
            end

            currentHoverCF = origCF
            pinning = true
            pcall(function() hrp:SetNetworkOwner(player) end)
            lastNetOwnerAt = tick()

            task.spawn(function()
                while pinning do
                    if pinHrp and pinHrp.Parent and currentHoverCF then
                        if pinHrp.Anchored then pinHrp.Anchored = false end
                        if pinHum and pinHum.PlatformStand ~= true then pinHum.PlatformStand = true end
                        if tick() - lastNetOwnerAt > 0.5 then
                            pcall(function() pinHrp:SetNetworkOwner(player) end)
                            lastNetOwnerAt = tick()
                        end
                        pinHrp.CFrame = currentHoverCF
                        pinHrp.AssemblyLinearVelocity = Vector3.zero
                        pinHrp.AssemblyAngularVelocity = Vector3.zero
                    end
                    task.wait(0.02)
                end
            end)

            local function setHoverCF(cf)
                if not hrp or not hrp.Parent then return end
                currentHoverCF = cf
                hrp.Anchored = false
                if hum then hum.PlatformStand = true end
                hrp.CFrame = cf
                hrp.AssemblyLinearVelocity = Vector3.zero
                hrp.AssemblyAngularVelocity = Vector3.zero
            end

            local targets = {}
            local lines = {}
            for row = N - 1, 0, -1 do
                local yIndex = N - 1 - row
                lines[yIndex] = {}
                for col = 0, N - 1 do
                    local idx = row * N + col + 1
                    local px = pixelData[idx]
                    local r = math.clamp(tonumber(px[1]) or 0, 0, 255)
                    local g = math.clamp(tonumber(px[2]) or 0, 0, 255)
                    local b = math.clamp(tonumber(px[3]) or 0, 0, 255)
                    local a = math.clamp(tonumber(px[4]) or 255, 0, 255)
                    if a >= ALPHA_THRESHOLD then
                        local pos
                        if orientation == "Vertical" then pos = startCorner + widthAxis * col + Vector3.new(0, yIndex, 0)
                        else pos = startCorner + widthAxis * col + depthAxis * yIndex end
                        pos = Vector3.new(toHalf(pos.X), toHalf(pos.Y), toHalf(pos.Z))
                        local t = { pos = pos, color = Color3.fromRGB(r,g,b), col = col, yIndex = yIndex, index = #targets + 1 }
                        table.insert(targets, t)
                        table.insert(lines[yIndex], t)
                    end
                end
            end

            for y = 0, N - 1 do
                if y % 2 == 1 and lines[y] then
                    local rev = {}
                    for i = #lines[y], 1, -1 do table.insert(rev, lines[y][i]) end
                    lines[y] = rev
                end
            end

            local totalTargets = #targets
            status.Text = string.format("Status: %d pixels to build%s", totalTargets, resumeState and " (resume)" or "")

            local bricksRoot = workspace:FindFirstChild("Bricks") or workspace:WaitForChild("Bricks", 5)
            if not bricksRoot then error("No workspace.Bricks") end
            local myBricks = getMyBricks(3)

            local existingBefore = {}
            if not resumeState then
                for _, b in ipairs(getAllBricks()) do existingBefore[b] = true end
            end

            local buildTool = equipToolFast("Build")
            if not buildTool then error("Build tool not found") end
            local buildEvent = getEventFromTool(buildTool)
            if not buildEvent then error("Build.Script.Event missing") end
            forceBuildUI(BUILD_MODE)
            task.wait(0.05)

            hrp.Anchored = false
            pcall(function() hrp:SetNetworkOwner(Players.LocalPlayer) end)
            if hum then hum.PlatformStand = true end

            local upVert = Vector3.new(0, VERT_UP, 0)
            local function hoverNormal(pos)
                local offset
                if orientation == "Vertical" then offset = wallNormal * VERT_BACK_NORMAL + upVert
                else offset = Vector3.new(0, FLAT_UP_NORMAL, 0) end
                setHoverCF(CFrame.new(pos + offset) * origRotUse)
            end
            local function hoverClose(pos)
                local offset
                if orientation == "Vertical" then offset = wallNormal * VERT_BACK_CLOSE + upVert
                else offset = Vector3.new(0, FLAT_UP_CLOSE, 0) end
                setHoverCF(CFrame.new(pos + offset) * origRotUse)
            end
            local function hoverUltra(pos)
                local offset
                if orientation == "Vertical" then offset = wallNormal * VERT_BACK_ULTRA + upVert
                else offset = Vector3.new(0, FLAT_UP_ULTRA, 0) end
                setHoverCF(CFrame.new(pos + offset) * origRotUse)
            end
            local function hoverCorner(pos)
                local offset
                if orientation == "Vertical" then offset = wallNormal * CORNER_VERT_BACK + Vector3.new(0, CORNER_VERT_UP, 0)
                else offset = Vector3.new(0, CORNER_FLAT_UP, 0) end
                setHoverCF(CFrame.new(pos + offset) * origRotUse)
            end

            local built = {}
            local claimedBricks = {}
            local serverOffset = nil
            local serverOffsetAttempted = false

            local function markBuilt(b) pcall(function() b:SetAttribute("TAkusPrint", true) end) end

            local function detectServerOffset(pool)
                if serverOffset then return serverOffset end
                if serverOffsetAttempted then return nil end
                if not pool or #pool == 0 then return nil end
                serverOffsetAttempted = true
                local sampleCount = math.min(5, #pool)
                local bestD, bestB, bestT = math.huge, nil, nil
                for i = 1, sampleCount do
                    local b = pool[i]
                    for _, t in ipairs(targets) do
                        local d = (b.Position - t.pos).Magnitude
                        if d < bestD then bestD = d; bestB = b; bestT = t end
                    end
                end
                if bestB and bestD < 2.0 then
                    local raw = bestB.Position - bestT.pos
                    local off = Vector3.new(math.floor(raw.X * 2 + 0.5) / 2, math.floor(raw.Y * 2 + 0.5) / 2, math.floor(raw.Z * 2 + 0.5) / 2)
                    print(string.format("[T-Akus] Server offset: (%.1f,%.1f,%.1f)", off.X, off.Y, off.Z))
                    return off
                end
                return nil
            end

            local function scanGlobal()
                local pool = {}
                for _, b in ipairs(getAllBricks()) do
                    if not existingBefore[b] and not claimedBricks[b] then
                        table.insert(pool, b)
                    end
                end
                if not serverOffset then serverOffset = detectServerOffset(pool) end
                local off = serverOffset or Vector3.zero
                local used = {}
                local keyMap = {}
                for _, b in ipairs(pool) do
                    local x,y,z = q3(b.Position - off)
                    local tx = keyMap[x]; if not tx then tx = {}; keyMap[x] = tx end
                    local ty = tx[y]; if not ty then ty = {}; tx[y] = ty end
                    if not ty[z] then ty[z] = b end
                end
                for _, t in ipairs(targets) do
                    if not built[t.index] then
                        local x,y,z = q3(t.pos)
                        local tx = keyMap[x]
                        local b = tx and tx[y] and tx[y][z]
                        if b and not used[b] then
                            built[t.index] = b; claimedBricks[b] = true; used[b] = true
                            markBuilt(b)
                        end
                    end
                end
                local remaining = {}
                for _, t in ipairs(targets) do
                    if not built[t.index] then table.insert(remaining, t) end
                end
                for _, t in ipairs(remaining) do
                    if not built[t.index] then
                        local expected = t.pos + off
                        local bestB, bestD = nil, 0.45
                        for _, b in ipairs(pool) do
                            if not used[b] then
                                local d = (b.Position - expected).Magnitude
                                if d < bestD then bestD = d; bestB = b end
                            end
                        end
                        if bestB then
                            built[t.index] = bestB; claimedBricks[bestB] = true; used[bestB] = true
                            markBuilt(bestB)
                        end
                    end
                end
                local missing = {}
                for _, t in ipairs(targets) do
                    if not built[t.index] then table.insert(missing, t) end
                end
                return missing
            end

            local chunkWidth = cfg.chunkW

            local function fireOrdered(list, hoverMode)
                if #list == 0 then return end
                local i = 1
                while i <= #list do
                    if cancelRequested then break end
                    local t1 = list[i]
                    if built[t1.index] then
                        i = i + 1
                    else
                        local isCorner = (t1.col == 0 or t1.col == N - 1)
                        if isCorner then
                            local prevPos = currentHoverCF.Position
                            hoverCorner(t1.pos)
                            if (currentHoverCF.Position - prevPos).Magnitude > cfg.jumpDist then task.wait(cfg.jumpSettle) end
                            task.wait(cfg.cornerWait)
                            buildEvent:FireServer(hrp, Enum.NormalId.Top, t1.pos, BUILD_MODE)
                            rateLimitWait()
                            task.wait(cfg.buildDelay)
                            i = i + 1
                        else
                            local chunkStartCol = math.floor(t1.col / chunkWidth) * chunkWidth
                            local chunkItems = {}
                            while i <= #list do
                                local tc = list[i]
                                if tc.yIndex ~= t1.yIndex then break end
                                if tc.col == 0 or tc.col == N - 1 then break end
                                if math.floor(tc.col / chunkWidth) * chunkWidth ~= chunkStartCol then break end
                                if not built[tc.index] then table.insert(chunkItems, tc) end
                                i = i + 1
                            end
                            if #chunkItems > 0 then
                                local center = Vector3.zero
                                for _, tc in ipairs(chunkItems) do center = center + tc.pos end
                                center = center / #chunkItems
                                local prevPos = currentHoverCF.Position
                                if hoverMode == "ultra" then hoverUltra(center); task.wait(cfg.chunkUltra)
                                elseif hoverMode == "close" then hoverClose(center); task.wait(cfg.chunkClose)
                                else hoverNormal(center); task.wait(cfg.chunkWait) end
                                if (currentHoverCF.Position - prevPos).Magnitude > cfg.jumpDist then task.wait(cfg.jumpSettle) end
                                for _, tc in ipairs(chunkItems) do
                                    if cancelRequested then break end
                                    if not built[tc.index] then
                                        buildEvent:FireServer(hrp, Enum.NormalId.Top, tc.pos, BUILD_MODE)
                                        rateLimitWait()
                                        task.wait(cfg.buildDelay)
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if resumeState then
                status.Text = "Status: Resume - scanning existing bricks..."
                local initMissing = scanGlobal()
                print(string.format("[T-Akus] Resume: found %d built, %d missing",
                    totalTargets - #initMissing, #initMissing))
            end

            -- ========== BUILD PHASE ==========
            for y = 0, N - 1 do
                if cancelRequested then break end
                local line = lines[y]
                if line and #line > 0 then
                    local anyMissing = false
                    for _, t in ipairs(line) do
                        if not built[t.index] then anyMissing = true; break end
                    end
                    if anyMissing then
                        status.Text = string.format("Status: Building line %d/%d...", y + 1, N)
                        equipToolFast("Build")
                        fireOrdered(line, "normal")
                    end
                    currentProgress = math.min(0.45, 0.45 * ((y + 1) / N))
                    if state then
                        state.progressY = y; state.phase = "build"
                        if y % (IS_64 and 8 or 4) == 0 then
                            state.timestamp = tick()
                            saveResumeState(state)
                        end
                    end
                    if anyMissing and not cfg.skipLineVerify then
                        task.wait(cfg.lineSettle)
                        local missing = scanGlobal()
                        local function lineMissing()
                            local lm = {}
                            for _, t in ipairs(missing) do
                                if t.yIndex == y then table.insert(lm, t) end
                            end
                            return lm
                        end
                        local lm = lineMissing()
                        local retry = 0
                        while #lm > 0 and retry < activeLineRetries and not cancelRequested do
                            retry = retry + 1
                            fireOrdered(lm, "close")
                            task.wait(cfg.lineSettle)
                            missing = scanGlobal()
                            lm = lineMissing()
                        end
                    end
                end
            end

            currentProgress = 0.48

            local missing = scanGlobal()
            local sweep = 0
            local stallCount = 0
            local lastMissingCount = #missing
            while #missing > 0 and not cancelRequested do
                sweep = sweep + 1
                if sweep > activeBuildSweepCap then
                    print(string.format("[T-Akus] build sweeps done (%d)", activeBuildSweepCap))
                    break
                end
                local hoverMode = (sweep >= 2) and "ultra" or "close"
                status.Text = string.format("Status: Build sweep %d/%d (%d)...", sweep, activeBuildSweepCap, #missing)

                local byRow = {}
                for _, t in ipairs(missing) do
                    local ry = t.yIndex
                    byRow[ry] = byRow[ry] or {}
                    table.insert(byRow[ry], t)
                end
                for y = 0, N - 1 do
                    if cancelRequested then break end
                    local rowList = byRow[y]
                    if rowList and #rowList > 0 then
                        table.sort(rowList, function(a,b)
                            if y % 2 == 1 then return a.col > b.col else return a.col < b.col end
                        end)
                        fireOrdered(rowList, hoverMode)
                        task.wait(cfg.lineSettle)
                    end
                end

                task.wait(cfg.sweepWait)
                missing = scanGlobal()
                print(string.format("[T-Akus] build sweep %d: %d missing (hover=%s)", sweep, #missing, hoverMode))
                if #missing >= lastMissingCount then
                    stallCount = stallCount + 1
                    if stallCount >= activeBuildStall then
                        print("[T-Akus] build sweeps stalled")
                        break
                    end
                else stallCount = 0 end
                lastMissingCount = #missing
            end

            -- ===== Stationary gapfill (build) =====
            if #missing > 0 and not cancelRequested then
                status.Text = string.format("Status: Stationary gapfill (%d)...", #missing)
                table.sort(missing, function(a,b)
                    local ac = (a.col == 0 or a.col == N - 1 or a.yIndex == N - 1) and 0 or 1
                    local bc = (b.col == 0 or b.col == N - 1 or b.yIndex == N - 1) and 0 or 1
                    if ac ~= bc then return ac < bc end
                    if a.yIndex ~= b.yIndex then return a.yIndex > b.yIndex end
                    return a.col < b.col
                end)
                for _, t in ipairs(missing) do
                    if cancelRequested then break end
                    if not built[t.index] then
                        local fixed = false
                        for attempt = 1, activeFixBuildAttempts do
                            if cancelRequested then break end
                            local dist = FIX_DISTANCES[attempt] or 2.5
                            local standPos
                            if orientation == "Vertical" then standPos = t.pos + wallNormal * dist + Vector3.new(0, FIX_VERT_UP, 0)
                            else standPos = t.pos + Vector3.new(0, FIX_FLAT_UP + (attempt - 1) * 0.5, 0) end
                            local faceCF = CFrame.lookAt(standPos, t.pos)
                            setHoverCF(faceCF)
                            task.wait(cfg.fixSettle)
                            buildEvent:FireServer(hrp, Enum.NormalId.Top, t.pos, BUILD_MODE)
                            rateLimitWait()
                            task.wait(cfg.fixFire)
                            scanGlobal()
                            if built[t.index] then
                                fixed = true
                                print(string.format("[T-Akus] gapfill build row=%d col=%d attempt=%d -> SUCCESS", t.yIndex, t.col, attempt))
                                break
                            end
                        end
                        if not fixed then
                            print(string.format("[T-Akus] gapfill build row=%d col=%d -> STILL MISSING", t.yIndex, t.col))
                        end
                    end
                end
                missing = scanGlobal()
            end

            local builtCount = 0
            for _, t in ipairs(targets) do
                if built[t.index] then builtCount = builtCount + 1 end
            end
            if builtCount == 0 then error("No bricks placed — image may be fully transparent") end

            -- ========== PAINT PHASE ==========
            equipToolFast("Paint")
            local paintTool = equipToolFast("Paint")
            if not paintTool then error("Paint tool not found") end
            local paintEvent = getEventFromTool(paintTool)
            if not paintEvent then error("Paint.Script.Event missing") end
            task.wait(0.20)

            local pg = player:FindFirstChild("PlayerGui")
            local pui = pg and pg:FindFirstChild("Paint")
            if pui then
                pcall(function() pui.Enabled = true end)
                local picker = pui:FindFirstChild("PickerUI")
                if picker and picker:IsA("GuiObject") and picker.Visible then picker.Visible = false end
            end

            forcePaintMaterialSmooth()
            task.wait(0.05)

            local paintMode = "normal"
            if pui then
                local btn = pui:FindFirstChild("Button")
                local t = readBtnText(btn)
                if t ~= "" then paintMode = t end
            end
            print("[T-Akus] Paint mode from UI: " .. tostring(paintMode))

            local paintMater = PAINT_MATER_FORCED
            local paintSpray = "0"
            if pui then
                local mui = pui:FindFirstChild("MaterUI")
                local sp = mui and mui:FindFirstChild("Spray")
                local inp = sp and sp:FindFirstChild("Input")
                if inp and inp.Text and inp.Text ~= "" then paintSpray = inp.Text end
            end

            local materialAttempts = {}
            local materialFireCount = 0
            local canFireMaterial = (paintMode ~= "material") and (not fast)

            -- Safe material lookup: game display names ("Smooth", "tiles", ...)
            -- are not all valid Roblox Enum.Material members.
            local MATERIAL_ENUM_MAP = {
                smooth   = Enum.Material.SmoothPlastic,
                plastic  = Enum.Material.Plastic,
                tiles    = Enum.Material.SmoothPlastic,
                bricks   = Enum.Material.Brick,
                planks   = Enum.Material.WoodPlanks,
                concrete = Enum.Material.Concrete,
            }
            local function resolveMaterialEnum(name)
                if not name then return Enum.Material.Plastic end
                local okEnum, m = pcall(function() return Enum.Material[name] end)
                if okEnum and m then return m end
                return MATERIAL_ENUM_MAP[string.lower(tostring(name))] or Enum.Material.SmoothPlastic
            end
            local targetMatEnum = resolveMaterialEnum(PAINT_MATER_FORCED)

            local function isTargetMaterial(brick)
                if not brick or not brick.Parent then return false end
                local m = brick.Material
                if m == targetMatEnum then return true end
                local n = m.Name
                if PAINT_MATER_FORCED == "Smooth" and (n == "SmoothPlastic" or n == "Plastic") then
                    return true
                end
                return false
            end

            local function needsMaterial(brick, target)
                if not brick or not brick.Parent then return false end
                if isTargetMaterial(brick) then return false end
                local attempts = materialAttempts[target.index] or 0
                return attempts < MAX_MATERIAL_ATTEMPTS
            end

            local function fireMaterialOperation(brick, target)
                if not canFireMaterial then return end
                if not needsMaterial(brick, target) then return end
                paintEvent:FireServer(
                    brick,
                    Enum.NormalId.Top,
                    brick.Position,
                    "material",
                    target.color,
                    PAINT_MATER_FORCED,
                    ""
                )
                rateLimitWait()
                materialAttempts[target.index] = (materialAttempts[target.index] or 0) + 1
                materialFireCount = materialFireCount + 1
            end

            local paintedOnce = {}
            local paintAttempts = {}

            local function colorMatches(brick, targetColor, tol)
                tol = tol or activePaintTol
                local c = brick.Color
                local diff = math.max(math.abs(c.R-targetColor.R), math.abs(c.G-targetColor.G), math.abs(c.B-targetColor.B))
                return diff <= tol
            end

            local function paintBrick(brick, color, index, targetRef)
                setUiColor(color)
                task.wait(cfg.uiColorWait)
                local face = (orientation == "Vertical") and faceForNormal(wallNormal) or Enum.NormalId.Top
                local u = FACE_OFFSETS[face] or Vector3.new(0,1,0)
                local half = brick.Size * 0.5
                local hitPos = brick.Position + Vector3.new(u.X*half.X, u.Y*half.Y, u.Z*half.Z)

                paintEvent:FireServer(brick, face, hitPos, paintMode, color, PAINT_MATER_FORCED, paintSpray)
                rateLimitWait()
                if cfg.doubleFire then
                    task.wait(PAINT_DOUBLE_GAP)
                    paintEvent:FireServer(brick, face, hitPos, paintMode, color, PAINT_MATER_FORCED, paintSpray)
                    rateLimitWait()
                end

                if targetRef then
                    task.wait(MATERIAL_FIRE_GAP)
                    fireMaterialOperation(brick, targetRef)
                end

                if index then
                    paintedOnce[index] = true
                    paintAttempts[index] = (paintAttempts[index] or 0) + 1
                end
            end

            local function needsPaint(brick, target)
                if not brick or not brick.Parent then return false end
                local idx = target.index
                if not paintedOnce[idx] then return true end
                local attempts = paintAttempts[idx] or 0
                if attempts >= MAX_ATTEMPTS_PER_BRICK then
                    return not colorMatches(brick, target.color, PAINT_MATCH_TOL_LOOSE)
                end
                return not colorMatches(brick, target.color)
            end

            local function paintOrdered(entries, hoverMode)
                if #entries == 0 then return end
                local i = 1
                while i <= #entries do
                    if cancelRequested then break end
                    local e1 = entries[i]
                    if not needsPaint(e1.brick, e1.target) then
                        if canFireMaterial and needsMaterial(e1.brick, e1.target) then
                            fireMaterialOperation(e1.brick, e1.target)
                        end
                        i = i + 1
                    else
                        local isCorner = (e1.target.col == 0 or e1.target.col == N - 1)
                        if isCorner then
                            local prevPos = currentHoverCF.Position
                            hoverCorner(e1.brick.Position)
                            if (currentHoverCF.Position - prevPos).Magnitude > cfg.jumpDist then task.wait(cfg.jumpSettle) end
                            task.wait(cfg.cornerWait)
                            paintBrick(e1.brick, e1.target.color, e1.target.index, e1.target)
                            task.wait(cfg.paintDelay)
                            i = i + 1
                        else
                            local chunkStartCol = math.floor(e1.target.col / paintChunkWidth) * paintChunkWidth
                            local chunkItems = {}
                            while i <= #entries do
                                local ec = entries[i]
                                if ec.target.yIndex ~= e1.target.yIndex then break end
                                if math.floor(ec.target.col / paintChunkWidth) * paintChunkWidth ~= chunkStartCol then break end
                                if needsPaint(ec.brick, ec.target) or (canFireMaterial and needsMaterial(ec.brick, ec.target)) then
                                    table.insert(chunkItems, ec)
                                end
                                i = i + 1
                            end
                            if #chunkItems > 0 then
                                local center = Vector3.zero
                                for _, ec in ipairs(chunkItems) do center = center + ec.brick.Position end
                                center = center / #chunkItems
                                local prevPos = currentHoverCF.Position
                                if hoverMode == "ultra" then hoverUltra(center); task.wait(cfg.chunkUltra)
                                elseif hoverMode == "close" then hoverClose(center); task.wait(cfg.chunkClose)
                                else hoverNormal(center); task.wait(cfg.chunkWait) end
                                if (currentHoverCF.Position - prevPos).Magnitude > cfg.jumpDist then task.wait(cfg.jumpSettle) end
                                for _, ec in ipairs(chunkItems) do
                                    if cancelRequested then break end
                                    if needsPaint(ec.brick, ec.target) then
                                        paintBrick(ec.brick, ec.target.color, ec.target.index, ec.target)
                                        task.wait(cfg.paintDelay)
                                    elseif canFireMaterial and needsMaterial(ec.brick, ec.target) then
                                        fireMaterialOperation(ec.brick, ec.target)
                                        task.wait(MATERIAL_FIRE_GAP)
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if resumeState then
                local preColor, preMat = 0, 0
                for _, t in ipairs(targets) do
                    local b = built[t.index]
                    if b and b.Parent then
                        if colorMatches(b, t.color) then
                            paintedOnce[t.index] = true
                            preColor = preColor + 1
                        end
                        if isTargetMaterial(b) then
                            preMat = preMat + 1
                        end
                    end
                end
                print(string.format("[T-Akus] Resume: %d/%d color-ok, %d/%d %s",
                    preColor, totalTargets, preMat, totalTargets, PAINT_MATER_FORCED))
            end

            -- ===== MAIN PAINT LOOP =====
            for y = 0, N - 1 do
                if cancelRequested then break end
                local line = lines[y]
                if line and #line > 0 then
                    local entries = {}
                    for _, t in ipairs(line) do
                        local b = built[t.index]
                        if b and b.Parent then table.insert(entries, {target = t, brick = b}) end
                    end
                    if #entries > 0 then
                        local anyWork = false
                        for _, e in ipairs(entries) do
                            if needsPaint(e.brick, e.target) or (canFireMaterial and needsMaterial(e.brick, e.target)) then
                                anyWork = true; break
                            end
                        end
                        if anyWork then
                            status.Text = string.format("Status: Painting line %d/%d...", y + 1, N)
                            equipToolFast("Paint")
                            forcePaintMaterialSmooth()
                            paintOrdered(entries, "normal")
                            if not cfg.skipLineVerify then
                                task.wait(cfg.paintSettle)
                                local missed = {}
                                for _, e in ipairs(entries) do
                                    if needsPaint(e.brick, e.target) then
                                        table.insert(missed, e)
                                    end
                                end
                                local r = 0
                                while #missed > 0 and r < activeLineRetries and not cancelRequested do
                                    r = r + 1
                                    forcePaintMaterialSmooth()
                                    paintOrdered(missed, "close")
                                    task.wait(cfg.paintSettle)
                                    local nextMissed = {}
                                    for _, e in ipairs(missed) do
                                        if needsPaint(e.brick, e.target) then
                                            table.insert(nextMissed, e)
                                        end
                                    end
                                    missed = nextMissed
                                end
                            end
                        end
                        currentProgress = math.min(0.92, 0.48 + 0.44 * ((y + 1) / N))
                        if state then
                            state.progressY = y; state.phase = "paint"
                            if y % (IS_64 and 8 or 4) == 0 then
                                state.timestamp = tick()
                                saveResumeState(state)
                            end
                        end
                    end
                end
            end

            currentProgress = 0.93

            -- ===== PAINT SWEEPS =====
            local paintSweep = 0
            local paintStall = 0
            local lastPaintMissed = math.huge
            while not cancelRequested do
                paintSweep = paintSweep + 1
                if paintSweep > activePaintSweepCap then
                    print(string.format("[T-Akus] paint sweeps done (%d)", activePaintSweepCap))
                    break
                end
                local missedEntries = {}
                for _, t in ipairs(targets) do
                    local b = built[t.index]
                    if needsPaint(b, t) then
                        table.insert(missedEntries, {target = t, brick = b})
                    end
                end
                if #missedEntries == 0 then
                    print(string.format("[T-Akus] paint sweep %d: 0 missed", paintSweep))
                    break
                end
                status.Text = string.format("Status: Paint sweep %d/%d (%d missed)...", paintSweep, activePaintSweepCap, #missedEntries)
                currentProgress = math.min(0.98, 0.93 + paintSweep * 0.005)

                local byRow = {}
                for _, e in ipairs(missedEntries) do
                    local ry = e.target.yIndex
                    byRow[ry] = byRow[ry] or {}
                    table.insert(byRow[ry], e)
                end
                local hoverMode = (paintSweep >= 2) and "ultra" or "close"
                for y = 0, N - 1 do
                    if cancelRequested then break end
                    local rowList = byRow[y]
                    if rowList and #rowList > 0 then
                        table.sort(rowList, function(a,b)
                            if y % 2 == 1 then return a.target.col > b.target.col else return a.target.col < b.target.col end
                        end)
                        forcePaintMaterialSmooth()
                        paintOrdered(rowList, hoverMode)
                        task.wait(cfg.paintSettle)
                    end
                end
                task.wait(cfg.sweepWait)
                print(string.format("[T-Akus] paint sweep %d: retried %d", paintSweep, #missedEntries))
                if #missedEntries >= lastPaintMissed then
                    paintStall = paintStall + 1
                    if paintStall >= activePaintStall then
                        print("[T-Akus] paint sweeps stalled")
                        break
                    end
                else paintStall = 0 end
                lastPaintMissed = #missedEntries
            end

            -- ===== Stationary gapfill (paint) =====
            if not cancelRequested then
                local stillMissed = {}
                for _, t in ipairs(targets) do
                    local b = built[t.index]
                    if needsPaint(b, t) then
                        table.insert(stillMissed, {target = t, brick = b})
                    end
                end
                if #stillMissed > 0 then
                    status.Text = string.format("Status: Stationary gapfill (%d)...", #stillMissed)
                    table.sort(stillMissed, function(a,b)
                        local ac = (a.target.col == 0 or a.target.col == N - 1 or a.target.yIndex == N - 1) and 0 or 1
                        local bc = (b.target.col == 0 or b.target.col == N - 1 or b.target.yIndex == N - 1) and 0 or 1
                        if ac ~= bc then return ac < bc end
                        if a.target.yIndex ~= b.target.yIndex then return a.target.yIndex > b.target.yIndex end
                        return a.target.col < b.target.col
                    end)
                    forcePaintMaterialSmooth()
                    for _, e in ipairs(stillMissed) do
                        if cancelRequested then break end
                        local b = e.brick
                        if needsPaint(b, e.target) then
                            local fixed = false
                            for attempt = 1, activeFixPaintAttempts do
                                if cancelRequested then break end
                                local dist = FIX_DISTANCES[attempt] or 2.5
                                local standPos
                                if orientation == "Vertical" then standPos = b.Position + wallNormal * dist + Vector3.new(0, FIX_VERT_UP, 0)
                                else standPos = b.Position + Vector3.new(0, FIX_FLAT_UP + (attempt - 1) * 0.5, 0) end
                                local faceCF = CFrame.lookAt(standPos, b.Position)
                                setHoverCF(faceCF)
                                task.wait(cfg.fixSettle)
                                setUiColor(e.target.color)
                                task.wait(0.03)
                                paintBrick(b, e.target.color, e.target.index, e.target)
                                task.wait(cfg.fixFire)
                                if not needsPaint(b, e.target) then
                                    fixed = true
                                    print(string.format("[T-Akus] gapfill paint row=%d col=%d attempt=%d -> SUCCESS", e.target.yIndex, e.target.col, attempt))
                                    break
                                end
                            end
                            if not fixed then
                                print(string.format("[T-Akus] gapfill paint row=%d col=%d -> STILL MISSED", e.target.yIndex, e.target.col))
                            end
                        end
                    end
                end
            end

            -- ===== Final repaint pass =====
            if not cancelRequested and activeFinalCap > 0 then
                local finalPass = 0
                local finalStall = 0
                local lastFinalMissed = math.huge
                while not cancelRequested do
                    finalPass = finalPass + 1
                    if finalPass > activeFinalCap then
                        print(string.format("[T-Akus] final paint cap %d reached", activeFinalCap))
                        break
                    end
                    local stillMissed = {}
                    for _, t in ipairs(targets) do
                        local b = built[t.index]
                        if needsPaint(b, t) then
                            table.insert(stillMissed, {target = t, brick = b})
                        end
                    end
                    if #stillMissed == 0 then break end
                    status.Text = string.format("Status: Final repaint %d (%d missed)...", finalPass, #stillMissed)
                    forcePaintMaterialSmooth()
                    for _, e in ipairs(stillMissed) do
                        if cancelRequested then break end
                        local b = e.brick
                        if needsPaint(b, e.target) then
                            local standPos
                            if orientation == "Vertical" then standPos = b.Position + wallNormal * 2.0 + Vector3.new(0, FIX_VERT_UP, 0)
                            else standPos = b.Position + Vector3.new(0, FIX_FLAT_UP, 0) end
                            local faceCF = CFrame.lookAt(standPos, b.Position)
                            local prevPos = currentHoverCF.Position
                            setHoverCF(faceCF)
                            if (currentHoverCF.Position - prevPos).Magnitude > cfg.jumpDist then task.wait(cfg.jumpSettle) end
                            task.wait(cfg.fixSettle * 0.75)
                            paintBrick(b, e.target.color, e.target.index, e.target)
                            task.wait(cfg.fixFire * 0.75)
                        end
                    end
                    task.wait(0.7)
                    if #stillMissed >= lastFinalMissed then
                        finalStall = finalStall + 1
                        if finalStall >= SWEEP_STALL_LIMIT then
                            print("[T-Akus] final paint stalled")
                            break
                        end
                    else finalStall = 0 end
                    lastFinalMissed = #stillMissed
                end
            end

            -- ===== Material catch-up pass =====
            if not cancelRequested and canFireMaterial then
                local matNeeded = {}
                for _, t in ipairs(targets) do
                    local b = built[t.index]
                    if b and b.Parent and needsMaterial(b, t) then
                        table.insert(matNeeded, {target = t, brick = b})
                    end
                end
                if #matNeeded > 0 then
                    status.Text = string.format("Status: Material pass (%d)...", #matNeeded)
                    forcePaintMaterialSmooth()
                    for _, e in ipairs(matNeeded) do
                        if cancelRequested then break end
                        local b = e.brick
                        if b and b.Parent and needsMaterial(b, e.target) then
                            local standPos
                            if orientation == "Vertical" then standPos = b.Position + wallNormal * VERT_BACK_CLOSE + Vector3.new(0, FIX_VERT_UP, 0)
                            else standPos = b.Position + Vector3.new(0, FLAT_UP_CLOSE, 0) end
                            local faceCF = CFrame.lookAt(standPos, b.Position)
                            local prevPos = currentHoverCF.Position
                            setHoverCF(faceCF)
                            if (currentHoverCF.Position - prevPos).Magnitude > cfg.jumpDist then task.wait(cfg.jumpSettle) end
                            task.wait(0.025)
                            fireMaterialOperation(b, e.target)
                            task.wait(MATERIAL_FIRE_GAP)
                        end
                    end
                end
            end

            print(string.format("[T-Akus] material fires: %d", materialFireCount))

            currentProgress = 1

            local finalMissed = 0
            for _, t in ipairs(targets) do
                local b = built[t.index]
                if needsPaint(b, t) then finalMissed = finalMissed + 1 end
            end

            local elapsed = tick() - printStartTime
            if cancelRequested then
                status.Text = "Status: Cancelled"
                status.TextColor3 = Color3.fromRGB(255,180,100)
            elseif finalMissed > 0 or #missing > 0 then
                status.Text = string.format("Status: Done in %s (built %d, %d gaps, %d paint missed)", fmtTime(elapsed), builtCount, #missing, finalMissed)
                status.TextColor3 = Color3.fromRGB(255,190,120)
            else
                status.Text = string.format("Status: DONE in %s! Built %d, painted %d", fmtTime(elapsed), builtCount, builtCount)
                status.TextColor3 = Color3.fromRGB(90,230,160)
            end
            print(string.format("[T-Akus] finished in %.1fs: built=%d gaps=%d paintMissed=%d materialFires=%d", elapsed, builtCount, #missing, finalMissed, materialFireCount))

            if finalMissed == 0 and #missing == 0 and not cancelRequested then
                clearResumeState()
            end
        end)

        pinning = false
        camLock.active = false
        task.wait(0.03)
        if pinHrp and pinHrp.Parent then
            if savedOrigCF then pinHrp.CFrame = savedOrigCF end
            pinHrp.Anchored = savedOrigAnchored
            pinHrp.AssemblyLinearVelocity = Vector3.zero
            if pinHum then pinHum.PlatformStand = savedOrigPlatform end
        end
        if camConn then camConn:Disconnect(); camConn = nil end
        pcall(function() RunService:UnbindFromRenderStep("TAkusCamLock") end)
        do
            local camNow = workspace.CurrentCamera
            if camNow and savedCamType then
                if savedCamCFrame then camNow.CFrame = savedCamCFrame end
                camNow.CameraType = savedCamType
            end
        end
        if deathConn then pcall(function() deathConn:Disconnect() end); deathConn = nil end

        if not ok then
            status.Text = "Status: "..tostring(err)
            status.TextColor3 = Color3.fromRGB(255,110,110)
            print("[T-Akus] PRINT ERROR: "..tostring(err))
        end

        isPrinting = false
        cancelRequested = false
        currentProgress = 0
        printButton.Text = "PLACE " .. tostring(resolution) .. "×" .. tostring(resolution)
        stopButton.Visible = false
        resolution32.Active = true
        resolution64.Active = true
        orientationButton.Text = "Orient: " .. orientation
        resumeButton.BackgroundColor3 = loadResumeState() and Color3.fromRGB(155,65,35) or panel
        if etaLabel then etaLabel.Text = "ETA --:--" end
    end)
end

-- ===== BUTTONS =====
printButton.MouseButton1Click:Connect(function() doPrint(nil) end)

resumeButton.MouseButton1Click:Connect(function()
    if isPrinting then return end
    local st = loadResumeState()
    if not st or not st.saved then
        status.Text = "Status: No resume state"; status.TextColor3 = Color3.fromRGB(255,150,100); return
    end
    print("[T-Akus] Resuming print (N=" .. tostring(st.N) .. ", progressY=" .. tostring(st.progressY) .. ", phase=" .. tostring(st.phase) .. ")")
    doPrint(st)
end)

local function setResolution(newResolution)
    if busy or isPrinting then return end
    if newResolution ~= 32 and newResolution ~= 64 then return end
    if resolution == newResolution then return end
    resolution = newResolution
    clearPreview()
    pixelData = nil; pixelDataResolution = nil
    updateResolutionUI()
    status.Text = "Status: Selected " .. tostring(resolution) .. "x" .. tostring(resolution)
    status.TextColor3 = muted
end
resolution32.MouseButton1Click:Connect(function() setResolution(32) end)
resolution64.MouseButton1Click:Connect(function() setResolution(64) end)

-- ===== PC HOTKEYS =====
local function isTypingInBox()
    local ok, focused = pcall(function() return UserInputService:GetFocusedTextBox() end)
    return ok and focused ~= nil
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if isTypingInBox() then return end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end

    if input.KeyCode == HOTKEY_TOGGLE then
        local wasVisible = main.Visible
        main.Visible = not wasVisible
        restore.Visible = wasVisible
    elseif input.KeyCode == HOTKEY_STOP then
        if isPrinting then
            cancelRequested = true
            status.Text = "Status: Cancelling (F3)..."
            status.TextColor3 = Color3.fromRGB(255,180,100)
        end
    end
end)

if UserInputService.KeyboardEnabled then
    print("[T-Akus] PC mode detected - hotkeys: F2=Toggle GUI, F3=Stop")
end

-- ===== FETCH =====
local function resolveImageUrl(raw)
    raw = tostring(raw or ""):match("^%s*(.-)%s*$")
    if raw == "" then error("Empty image source") end
    local id = raw:match("rbxassetid://(%d+)") or raw:match("asset/%?id=(%d+)") or raw:match("catalog/(%d+)") or raw:match("^%d+$")
    if id then
        print("[T-Akus] Resolving Roblox asset/decal ID:", id)
        local endpoints = {
            "https://thumbnails.roblox.com/v1/assets?assetIds=" .. id .. "&size=420x420&format=Png",
            "https://thumbnails.roproxy.com/v1/assets?assetIds=" .. id .. "&size=420x420&format=Png"
        }
        local lastErr
        for _, ep in ipairs(endpoints) do
            for attempt = 1, 3 do
                local ok, ret = pcall(function()
                    local res = http({Url = ep, Method = "GET"})
                    if not res then error("No response") end
                    local body = res.Body or res.body
                    if type(body) ~= "string" then error("No body") end
                    local data = HttpService:JSONDecode(body)
                    local entry = data and data.data and data.data[1]
                    if entry and entry.imageUrl then return entry.imageUrl end
                    error("No imageUrl in response")
                end)
                if ok then return ret else lastErr = ret; task.wait(0.35) end
            end
        end
        error("Could not resolve asset ID " .. id .. ": " .. tostring(lastErr))
    end
    return raw
end

fetch.MouseButton1Click:Connect(function()
    if busy or isPrinting then return end
    local rawInput = urlBox.Text
    if rawInput == "" then
        status.Text = "Status: Paste a URL or Decal ID first"; status.TextColor3 = Color3.fromRGB(255,150,100); return
    end
    if not http then
        status.Text = "Status: HTTP request function not found"; status.TextColor3 = Color3.fromRGB(255,100,100); return
    end
    local requestedResolution = resolution
    local expectedPixels = requestedResolution * requestedResolution
    busy = true; fetch.Text = "FETCHING..."
    resolution32.Active = false; resolution64.Active = false
    status.Text = "Status: Resolving image source..."; status.TextColor3 = muted
    task.spawn(function()
        local success, result = pcall(function()
            local imageUrl = resolveImageUrl(rawInput)
            status.Text = "Status: Contacting image service..."; status.TextColor3 = muted
            local endpoint = SERVICE .. "/pixels?size=" .. tostring(requestedResolution) .. "&url=" .. HttpService:UrlEncode(imageUrl)
            local response = http({Url = endpoint, Method = "GET"})
            if not response then error("No HTTP response") end
            local code = tonumber(response.StatusCode or response.Status or 0) or 0
            local body = response.Body or response.body
            if type(body) ~= "string" then error("Response body missing") end
            if code < 200 or code >= 300 then error("HTTP " .. tostring(code) .. ": " .. tostring(body)) end
            local jsonOK, data = pcall(function() return HttpService:JSONDecode(body) end)
            if not jsonOK then error("Invalid JSON response: " .. tostring(data)) end
            if type(data) ~= "table" then error("Invalid response structure") end
            if data.ok ~= true then error(tostring(data.error or "Image service error")) end
            if tonumber(data.width) ~= requestedResolution then error("Incorrect image width") end
            if tonumber(data.height) ~= requestedResolution then error("Incorrect image height") end
            if type(data.pixels) ~= "table" then error("Pixel data missing") end
            if #data.pixels ~= expectedPixels then
                error("Expected " .. tostring(expectedPixels) .. " pixels, received " .. tostring(#data.pixels))
            end
            for i = 1, expectedPixels do
                local pixel = data.pixels[i]
                if type(pixel) ~= "table" then error("Invalid pixel at index " .. tostring(i)) end
                for channel = 1,4 do
                    local value = tonumber(pixel[channel])
                    if not value or value < 0 or value > 255 then error("Invalid RGBA value at pixel " .. tostring(i)) end
                end
            end
            return data.pixels
        end)
        if not gui.Parent then return end
        if success then
            pixelData = result; pixelDataResolution = requestedResolution
            drawPixels(result, requestedResolution)
            status.Text = "Status: Image loaded - " .. tostring(expectedPixels) .. " pixels"
            status.TextColor3 = Color3.fromRGB(90,230,160)
            print("[T-Akus] Loaded " .. tostring(requestedResolution) .. "x" .. tostring(requestedResolution))
        else
            status.Text = "Status: " .. tostring(result); status.TextColor3 = Color3.fromRGB(255,110,110)
            warn("[T-Akus] Fetch error:", result)
        end
        fetch.Text = "FETCH IMAGE"
        resolution32.Active = true; resolution64.Active = true
        busy = false
    end)
end)

updateResolutionUI()
resumeButton.BackgroundColor3 = loadResumeState() and Color3.fromRGB(155,65,35) or panel

print("========================================")
print("Execution success!")
print("Credits:")
print("Alexki (YUMMYEQW)")
print("T-Akus Clan")
print("========================================")
print("[T-Akus] V1.10 loaded")
print("[T-Akus] GUI parented to " .. parent:GetFullName())

end)

if not okLoad then
    print("[T-Akus] LOAD ERROR: " .. tostring(errLoad))
end