local SOURCE = [=[
return function(INITIAL_SNAPSHOT, ENGINE_SOURCE)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
local env = getgenv and getgenv() or _G
local key = "LocalAvatarDisguise"
local VERSION = "0.0.0.0.19"
local LOG_PREFIX = "[SSCR " .. VERSION .. "]"
local startedAt = os.clock()
local logBuffer = {}
local logRevision = 0
local function log(level, category, ...)
    local fields = {string.format("%s [%s] [%s] [+%.2fs]", LOG_PREFIX, level, category, os.clock() - startedAt)}
    for i = 1, select("#", ...) do
        table.insert(fields, tostring(select(i, ...)))
    end
    local message = table.concat(fields, " ")
    table.insert(logBuffer, {level = level, text = message})
    if #logBuffer > 300 then table.remove(logBuffer, 1) end
    logRevision = logRevision + 1
    if level == "WARN" or level == "ERROR" then warn(message) else print(message) end
end
local function vec(v)
    return string.format("(%.2f, %.2f, %.2f)", v.X, v.Y, v.Z)
end
local function objectName(obj)
    return obj and obj:GetFullName() or "nil"
end
log("INFO", "BOOT", "Avatar Changer", "PlaceId=" .. tostring(game.PlaceId), "UserId=" .. tostring(player.UserId))


if env.LocalAvatarReplicatedIdle then env.LocalAvatarReplicatedIdle:Stop() end
if env[key] then env[key]:Stop() end

local state = {
    connections = {}, avatarConnections = {}, hidden = {}, tracks = {},
    version = 0, stopped = false, exportCount = 0,
    animationMode = "auto", animationRevision = 0
}
env[key] = state
state.release = VERSION

function state:ClearAvatar()
    log("INFO", "CLEANUP", "Clearing visual model", objectName(self.model), "connections=" .. #self.avatarConnections)
    if self.unbindVisualRender then self.unbindVisualRender() self.unbindVisualRender = nil end
    for _, c in ipairs(self.avatarConnections) do c:Disconnect() end
    table.clear(self.avatarConnections)
    if self.sharedTrack then
        pcall(function() self.sharedTrack:Stop(0.15) self.sharedTrack:Destroy() end)
        self.sharedTrack = nil
    end
    if self.sharedAnimation then self.sharedAnimation:Destroy() self.sharedAnimation = nil end
    for _, track in pairs(self.tracks) do
        pcall(function() track:Stop(0) track:Destroy() end)
    end
    table.clear(self.tracks)
    if self.model then self.model:Destroy() self.model = nil end
    if self.visualFolder then self.visualFolder:Destroy() self.visualFolder = nil end
    for object, transparency in pairs(self.hidden) do
        if object.Parent then
            pcall(function() object.LocalTransparencyModifier = transparency end)
        end
    end
    table.clear(self.hidden)
end

function state:Clear() self:ClearAvatar() end

function state:Stop()
    log("INFO", "STOP", "Closing interface")
    self.stopped = true
    self.version = self.version + 1
    self.selectedSnapshot = nil
    if self.clearExtraPreview then self.clearExtraPreview() end
    if self.clearPreview then self.clearPreview() end
    self:ClearAvatar()
    for _, c in ipairs(self.connections) do c:Disconnect() end
    if self.gui then self.gui:Destroy() end
    if env[key] == self then env[key] = nil end
end

local function connect(signal, callback, avatar)
    local c = signal:Connect(callback)
    table.insert(avatar and state.avatarConnections or state.connections, c)
    return c
end

local function create(class, properties, parent)
    local object = Instance.new(class)
    for property, value in pairs(properties) do object[property] = value end
    object.Parent = parent
    return object
end

local function corner(object)
    create("UICorner", {CornerRadius = UDim.new(0, 9)}, object)
end

local gui = create("ScreenGui", {
    Name = "LocalAvatarChanger", ResetOnSpawn = false, DisplayOrder = 100,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling
}, player:WaitForChild("PlayerGui"))
state.gui = gui
gui:SetAttribute("ScriptVersion", VERSION)

local window = create("Frame", {
    Size = UDim2.fromOffset(300, 383), Position = UDim2.new(0.5, -150, 0.12, 0),
    BackgroundColor3 = Color3.fromRGB(24, 25, 32), BorderSizePixel = 0, Active = true
}, gui)
corner(window)
create("UIStroke", {Color = Color3.fromRGB(66, 68, 85)}, window)
local title = create("TextLabel", {
    Size = UDim2.new(1, -52, 0, 42), Position = UDim2.fromOffset(14, 0),
    BackgroundTransparency = 1, Text = "Avatar Changer\n" .. VERSION, Active = true,
    Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = Color3.new(1, 1, 1),
    TextXAlignment = Enum.TextXAlignment.Left
}, window)
local close = create("TextButton", {
    Size = UDim2.fromOffset(32, 32), Position = UDim2.new(1, -38, 0, 5),
    BackgroundTransparency = 1, Text = "X", Font = Enum.Font.GothamBold,
    TextSize = 25, TextColor3 = Color3.fromRGB(185, 188, 205)
}, window)
local input = create("TextBox", {
    Size = UDim2.new(1, -28, 0, 42), Position = UDim2.fromOffset(14, 49),
    BackgroundColor3 = Color3.fromRGB(35, 37, 48), BorderSizePixel = 0,
    Text = INITIAL_SNAPSHOT and INITIAL_SNAPSHOT.Username or "",
    PlaceholderText = "Roblox username / UserId", ClearTextOnFocus = false,
    Font = Enum.Font.Gotham, TextSize = 15, TextColor3 = Color3.new(1, 1, 1)
}, window)
corner(input)

local function button(text, x, y, width, parent)
    local b = create("TextButton", {
        Size = UDim2.fromOffset(width or 131, 36), Position = UDim2.fromOffset(x, y),
        BackgroundColor3 = text == "Apply" and Color3.fromRGB(111, 83, 230)
            or Color3.fromRGB(47, 49, 63), BorderSizePixel = 0,
        Text = text, Font = Enum.Font.GothamBold, TextSize = 13,
        TextColor3 = Color3.new(1, 1, 1)
    }, parent or window)
    corner(b)
    return b
end
local applyButton = button("Apply", 14, 101)
local restoreButton = button("Restore", 155, 101)
local saveButton = button("Save script", 14, 146)
local copyButton = button("Copy script", 155, 146)
local idsButton = button("View all IDs", 14, 191)
local previewButton = button("3D Preview", 155, 191)
local animationButton = button("Animations", 14, 236)
local historyButton = button("History", 155, 236)
local favoriteButton = button("Favorite +", 14, 281)
local favoritesButton = button("Favorites", 155, 281)
local status = create("TextLabel", {
    Size = UDim2.new(1, -28, 0, 52), Position = UDim2.fromOffset(14, 324),
    BackgroundTransparency = 1, Text = "Apply an avatar to capture its IDs.",
    TextWrapped = true, Font = Enum.Font.Gotham, TextSize = 12,
    TextColor3 = Color3.fromRGB(180, 185, 200)
}, window)

local function setStatus(message, failed)
    if state.stopped then return end
    status.Text = message
    if state.onStatus then state.onStatus(message, failed) end
    log(failed and "ERROR" or "INFO", "STATUS", message)
    status.TextColor3 = failed and Color3.fromRGB(255, 130, 145)
        or Color3.fromRGB(180, 185, 200)
end

local dragging, dragStart, startPosition
connect(title.InputBegan, function(event)
    if event.UserInputType == Enum.UserInputType.Touch
        or event.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging, dragStart, startPosition = event, event.Position, window.Position
    end
end)
connect(UserInputService.InputChanged, function(event)
    if dragging and (event == dragging or (
        dragging.UserInputType == Enum.UserInputType.MouseButton1
        and event.UserInputType == Enum.UserInputType.MouseMovement)) then
        local delta = event.Position - dragStart
        window.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X,
            startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
    end
end)
connect(UserInputService.InputEnded, function(event)
    if event == dragging then dragging = nil end
end)

local preview = create("Frame", {
    Size = UDim2.new(0.9, 0, 0.8, 0), Position = UDim2.new(0.05, 0, 0.1, 0),
    BackgroundColor3 = Color3.fromRGB(24, 25, 32), BorderSizePixel = 0,
    Visible = false, ZIndex = 10
}, gui)
corner(preview)
local previewTitle = create("TextLabel", {
    Size = UDim2.new(1, -110, 0, 40), Position = UDim2.fromOffset(14, 0),
    BackgroundTransparency = 1, Text = "Export", Font = Enum.Font.GothamBold,
    TextSize = 15, TextColor3 = Color3.new(1, 1, 1),
    TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11
}, preview)
local previewClose = button("Close", 0, 0, 80, preview)
previewClose.Position = UDim2.new(1, -94, 0, 5)
previewClose.ZIndex = 11
local previewScroll = create("ScrollingFrame", {
    Size = UDim2.new(1, -28, 1, -62), Position = UDim2.fromOffset(14, 48),
    BackgroundColor3 = Color3.fromRGB(15, 17, 23), BorderSizePixel = 0,
    ScrollBarThickness = 6, CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 11
}, preview)
local previewText = create("TextBox", {
    Size = UDim2.new(1, -14, 0, 100), Position = UDim2.fromOffset(7, 5),
    AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
    Text = "", TextEditable = true, ClearTextOnFocus = false, MultiLine = true,
    TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top, Font = Enum.Font.Code,
    TextSize = 13, TextColor3 = Color3.fromRGB(215, 220, 235), ZIndex = 12
}, previewScroll)
connect(previewClose.Activated, function() preview.Visible = false end)
local function showText(name, text)
    previewTitle.Text, previewText.Text = name, text
    previewScroll.CanvasPosition = Vector2.zero
    preview.Visible = true
end

local properties = {
    "BackAccessory", "BodyTypeScale", "ClimbAnimation", "DepthScale", "Face",
    "FaceAccessory", "FallAnimation", "FrontAccessory", "GraphicTShirt",
    "HairAccessory", "HatAccessory", "Head", "HeadColor", "HeadScale",
    "HeightScale", "IdleAnimation", "JumpAnimation", "LeftArm", "LeftArmColor",
    "LeftLeg", "LeftLegColor", "MoodAnimation", "NeckAccessory", "Pants",
    "ProportionScale", "RightArm", "RightArmColor", "RightLeg", "RightLegColor",
    "RunAnimation", "Shirt", "ShouldersAccessory", "StaticFacialAnimation",
    "SwimAnimation", "Torso", "TorsoColor", "UseAvatarSettings", "WaistAccessory",
    "WalkAnimation", "WidthScale"
}
local childProperties = {
    AccessoryDescription = {"AssetId", "AccessoryType", "IsLayered", "Order",
        "Position", "Rotation", "Scale", "Puffiness"},
    BodyPartDescription = {"AssetId", "BodyPart", "Color", "HeadShape"}
}

local function pack(value)
    local kind = typeof(value)
    if kind == "Color3" then
        return {__type = "Color3", Values = {value.R, value.G, value.B}}
    elseif kind == "Vector3" then
        return {__type = "Vector3", Values = {value.X, value.Y, value.Z}}
    elseif kind == "EnumItem" then
        return {__type = "EnumItem", Enum = tostring(value.EnumType):gsub("^Enum%.", ""), Name = value.Name}
    elseif kind == "table" then
        local result = {}
        for k, item in pairs(value) do result[k] = pack(item) end
        return result
    elseif kind == "string" or kind == "number" or kind == "boolean" then
        return value
    end
    error("Unsupported snapshot value: " .. kind)
end

local function unpackValue(value)
    if type(value) ~= "table" then return value end
    if value.__type == "Color3" then return Color3.new(value.Values[1], value.Values[2], value.Values[3]) end
    if value.__type == "Vector3" then return Vector3.new(value.Values[1], value.Values[2], value.Values[3]) end
    if value.__type == "EnumItem" then return Enum[value.Enum][value.Name] end
    local result = {}
    for k, item in pairs(value) do result[k] = unpackValue(item) end
    return result
end

local function capture(description, username, userId, rigType)
    local snapshot = {
        Version = 1, Username = username, UserId = userId, RigType = rigType.Name,
        CapturedAt = os.date("!%Y-%m-%dT%H:%M:%SZ"), Properties = {}, Children = {},
        Accessories = pack(description:GetAccessories(true)),
        Emotes = pack(description:GetEmotes()),
        EquippedEmotes = pack(description:GetEquippedEmotes())
    }
    for _, property in ipairs(properties) do
        local ok, value = pcall(function() return description[property] end)
        if ok then snapshot.Properties[property] = pack(value) end
    end
    for _, child in ipairs(description:GetChildren()) do
        local list = childProperties[child.ClassName]
        if list then
            local record = {ClassName = child.ClassName, Properties = {}}
            for _, property in ipairs(list) do
                local ok, value = pcall(function() return child[property] end)
                if ok then record.Properties[property] = pack(value) end
            end
            table.insert(snapshot.Children, record)
        end
    end
    return snapshot
end

local function restoreDescription(snapshot)
    assert(snapshot.Version == 1, "Unsupported snapshot version.")
    local description = Instance.new("HumanoidDescription")
    for property, value in pairs(snapshot.Properties) do
        local ok, err = pcall(function() description[property] = unpackValue(value) end)
        if not ok then warn("Snapshot property " .. property .. ": " .. tostring(err)) end
    end
    description:SetAccessories(unpackValue(snapshot.Accessories or {}), true)
    description:SetEmotes(unpackValue(snapshot.Emotes or {}))
    description:SetEquippedEmotes(unpackValue(snapshot.EquippedEmotes or {}))
    local used = {}
    for _, record in ipairs(snapshot.Children or {}) do
        local p = record.Properties
        local selected
        for _, child in ipairs(description:GetChildren()) do
            if not used[child] and child.ClassName == record.ClassName then
                if record.ClassName == "AccessoryDescription" then
                    if child.AssetId == p.AssetId
                        and child.AccessoryType == unpackValue(p.AccessoryType) then selected = child end
                elseif record.ClassName == "BodyPartDescription" then
                    if child.BodyPart == unpackValue(p.BodyPart) then selected = child end
                end
                if selected then break end
            end
        end
        if not selected then selected = Instance.new(record.ClassName) end
        used[selected] = true
        for property, value in pairs(p) do
            local ok, err = pcall(function() selected[property] = unpackValue(value) end)
            if not ok then warn("Snapshot child " .. property .. ": " .. tostring(err)) end
        end
        selected.Parent = description
    end
    return description
end

local defaults = {
    R15 = {idle = 507766666, walk = 507777826, run = 507767714, jump = 507765000,
        fall = 507767968, climb = 507765644, swim = 507784897, swimidle = 507785072, sit = 2506281703},
    R6 = {idle = 180435571, walk = 180426354, run = 180426354, jump = 125750702,
        fall = 180436148, climb = 180436334, sit = 178130996}
}
local animationProperties = {idle = "IdleAnimation", walk = "WalkAnimation", run = "RunAnimation",
    jump = "JumpAnimation", fall = "FallAnimation", climb = "ClimbAnimation", swim = "SwimAnimation"}
local function owningPart(attachment)
    local parent = attachment and attachment.Parent
    while parent and not parent:IsA("BasePart") do parent = parent.Parent end
    return parent
end
local function copySnapshot(snap)
    return HttpService:JSONDecode(HttpService:JSONEncode(snap))
end
local function safeDescription(desc)
    if state.settings and state.settings.safeMode then
        desc:SetAccessories({},true)
        for _,c in ipairs(desc:GetChildren()) do
            if c:IsA("AccessoryDescription") then c:Destroy() end
        end
    end
end
local function loadAvatar(target)
    if type(target) == "string" then
        target = target:match("^%s*(.-)%s*$"):gsub("^@", "")
        if target == "" then setStatus("Enter a Roblox username.", true) return end
    end
    state.version = state.version + 1
    local version = state.version
    log("INFO", "APPLY", "request=" .. version, type(target) == "table" and ("snapshot @" .. tostring(target.Username)) or ("target=" .. target))
    state.selectedSnapshot = nil
    favoriteButton.Text = "Favorite +"
    state:ClearAvatar()
    setStatus(type(target) == "table" and "Loading saved avatar..." or "Loading @" .. target .. "...")
    local model, description
    local function cancelled() return state.stopped or version ~= state.version end
    local ok, err = pcall(function()
        local snapshot, rigType
        if type(target) == "table" then
            snapshot = target
            description = restoreDescription(snapshot)
            rigType = Enum.HumanoidRigType[snapshot.RigType]
        else
            local userId = target:match("^%d+$") and tonumber(target) or Players:GetUserIdFromNameAsync(target)
            assert(userId and userId > 0, "Invalid UserId.")
            target = Players:GetNameFromUserIdAsync(userId)
            log("INFO", "PROFILE", "Resolved @" .. target, "id=" .. userId)
            description = Players:GetHumanoidDescriptionFromUserIdAsync(userId)
            log("INFO", "PROFILE", "Description loaded", "accessories=" .. #description:GetAccessories(true))
            rigType = Enum.HumanoidRigType.R15
            local infoOk, info = pcall(function() return Players:GetCharacterAppearanceInfoAsync(userId) end)
            if infoOk and info.playerAvatarType == "R6" then rigType = Enum.HumanoidRigType.R6 end
            snapshot = capture(description, target, userId, rigType)
        end
        if cancelled() then return end
        local character = player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        local root = character and character:FindFirstChild("HumanoidRootPart")
        assert(humanoid and root, "Your character is not ready.")
        log("INFO", "REAL", "Before model creation", "rig=" .. humanoid.RigType.Name, "position=" .. vec(root.Position),
            "velocity=" .. vec(root.AssemblyLinearVelocity), "state=" .. humanoid:GetState().Name, "hip=" .. humanoid.HipHeight)
        log("INFO", "MODEL", "Creating rig", rigType.Name)
        safeDescription(description)
        model = Players:CreateHumanoidModelFromDescriptionAsync(description, rigType)
        log("INFO", "MODEL", "Created", "descendants=" .. #model:GetDescendants())
        if cancelled() or player.Character ~= character then model:Destroy() model = nil return end
        local visualHumanoid = model:FindFirstChildOfClass("Humanoid")
        local visualRoot = model:FindFirstChild("HumanoidRootPart")
        assert(visualHumanoid and visualRoot, "Avatar model is incomplete.")
        model.Name = "LocalAvatar_" .. snapshot.Username
        visualHumanoid.EvaluateStateMachine = false
        visualHumanoid.AutoRotate = false
        visualHumanoid.RequiresNeck = false
        visualHumanoid.BreakJointsOnDeath = false
        visualHumanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
        local parts, bodyParts, headParts, animationIds = {}, {}, {}, {}
        local bodySet = {}
        local animate = model:FindFirstChild("Animate")
        for name, fallback in pairs(defaults[rigType.Name]) do
            local property = animationProperties[name]
            local id = property and description[property] or 0
            animationIds[name] = "rbxassetid://" .. tostring(id > 0 and id or fallback)
            local folder = animate and animate:FindFirstChild(name)
            local animation = folder and folder:FindFirstChildWhichIsA("Animation", true)
            if animation and animation.AnimationId ~= "" then animationIds[name] = animation.AnimationId end
            if snapshot.AnimationIds and snapshot.AnimationIds[name] then animationIds[name] = snapshot.AnimationIds[name] end
        end
        local function preparePart(part)
            part.Anchored = part == visualRoot
            part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
            part.Massless = part ~= visualRoot
        end
        for _, object in ipairs(model:GetDescendants()) do
            if object:IsA("BaseScript") then object:Destroy()
            elseif object:IsA("BasePart") then
                preparePart(object)
                table.insert(parts, object)
                if object.Parent == model then
                    table.insert(bodyParts, object)
                    bodySet[object] = true
                    if object.Name == "Head" then headParts[object] = true end
                end
            elseif object:IsA("AnimationConstraint") then
                object.IsKinematic = true
                object.Enabled = true
            end
        end
        visualRoot.Transparency = 1

        local function jointParts(joint)
            if joint:IsA("AnimationConstraint") then
                return owningPart(joint.Attachment0), owningPart(joint.Attachment1)
            elseif joint:IsA("JointInstance") or joint:IsA("WeldConstraint") then
                return joint.Part0, joint.Part1
            end
        end
        local function connectedParts()
            local graph = {}
            for _, part in ipairs(parts) do
                if part.Parent then graph[part] = {} end
            end
            for _, joint in ipairs(model:GetDescendants()) do
                local a, b = jointParts(joint)
                if graph[a] and graph[b] then
                    table.insert(graph[a], b)
                    table.insert(graph[b], a)
                end
            end
            local visited, queue, index = {[visualRoot] = true}, {visualRoot}, 1
            while index <= #queue do
                local current = queue[index]
                index = index + 1
                for _, other in ipairs(graph[current] or {}) do
                    if not visited[other] then
                        visited[other] = true
                        table.insert(queue, other)
                    end
                end
            end
            return visited
        end
        local connected = connectedParts()
        log("INFO", "RIG", "parts=" .. #parts, "bodyParts=" .. #bodyParts)
        local needsRepair = false
        for _, part in ipairs(bodyParts) do
            if not connected[part] then needsRepair = true break end
        end
        if needsRepair and rigType == Enum.HumanoidRigType.R15 then
            log("WARN", "RIG", "Rebuilding body attachments")
            visualHumanoid:BuildRigFromAttachments()
            connected = connectedParts()
        end
        for _, part in ipairs(bodyParts) do
            assert(connected[part], "Missing native rig connection: " .. part.Name)
        end

        local function findBodyAttachment(name)
            for _, body in ipairs(bodyParts) do
                local direct = body:FindFirstChild(name)
                if direct and direct:IsA("Attachment") then return direct, body end
                for _, child in ipairs(body:GetDescendants()) do
                    if child:IsA("Attachment") and child.Name == name then return child, body end
                end
            end
        end
        local skippedAccessories = {}
        local function skipAccessory(accessory, reason)
            table.insert(skippedAccessories, accessory.Name)
            log("WARN", "ACCESSORY", "Skipping", accessory.Name, reason)
            for _, item in ipairs(accessory:GetDescendants()) do headParts[item] = nil end
            accessory:Destroy()
        end
        for _, accessory in ipairs(model:GetChildren()) do
            if accessory:IsA("Accessory") then
                local repairOk, repairErr = pcall(function()
                local handle = accessory:FindFirstChild("Handle")
                local targetBody
                if handle and handle:IsA("BasePart") then
                    for _, joint in ipairs(model:GetDescendants()) do
                        local a, b = jointParts(joint)
                        if a == handle and bodySet[b] then targetBody = b break end
                        if b == handle and bodySet[a] then targetBody = a break end
                    end
                    if not connected[handle] then
                        for _, attachment in ipairs(handle:GetChildren()) do
                            if attachment:IsA("Attachment") then
                                local match, body = findBodyAttachment(attachment.Name)
                                if match then
                                    local weld = Instance.new("AnimationConstraint")
                                    weld.Name = "AvatarAccessoryAttachment"
                                    weld.Attachment0, weld.Attachment1 = match, attachment
                                    weld.IsKinematic = true
                                    weld.Parent = handle
                                    targetBody = body
                                    break
                                end
                            end
                        end
                    end
                    if targetBody and targetBody.Name == "Head" then
                        for _, part in ipairs(accessory:GetDescendants()) do
                            if part:IsA("BasePart") then headParts[part] = true end
                        end
                    end
                end
                end)
                if not repairOk then skipAccessory(accessory, repairErr) end
            end
        end
        connected = connectedParts()
        for _, accessory in ipairs(model:GetChildren()) do
            if accessory:IsA("Accessory") then
                local handle = accessory:FindFirstChild("Handle")
                if not handle or not handle:IsA("BasePart") or not connected[handle] then
                    skipAccessory(accessory, "Unresolved attachment")
                end
            end
        end
        for _, object in ipairs(model:GetDescendants()) do
            if object:IsA("AnimationConstraint") then
                object.IsKinematic = true
                object.Enabled = true
            end
        end
        -- Measure the actual lowest body point, ignoring oversized accessories.
        local function bodyHeightFromRoot(rig, rootPart, h)
            local bottom = math.huge
            for _, p in ipairs(rig:GetChildren()) do
                if p:IsA("BasePart") and p ~= rootPart
                    and (p.Name:find("Leg") or p.Name:find("Foot")) then
                    local cf, half = p.CFrame, p.Size * 0.5
                    local extent = math.abs(cf.RightVector.Y) * half.X
                        + math.abs(cf.UpVector.Y) * half.Y + math.abs(cf.LookVector.Y) * half.Z
                    bottom = math.min(bottom, p.Position.Y - extent)
                end
            end
            local fallback = h.HipHeight + rootPart.Size.Y * 0.5
            if h.RigType == Enum.HumanoidRigType.R6 then
                local leg = rig:FindFirstChild("Left Leg")
                fallback = fallback + (leg and leg.Size.Y or 2)
            end
            local measured = rootPart.Position.Y - bottom
            if measured > 0.1 and measured < 30 then return measured end
            return math.clamp(fallback, 0.5, 30)
        end
        local visualHeight = bodyHeightFromRoot(model, visualRoot, visualHumanoid)
        local originalHeight = bodyHeightFromRoot(character, root, humanoid)
        local baseOffset = math.clamp(visualHeight - originalHeight, -4, 4)
        local groundCorrection = 0
        local pivotOffset = visualRoot.CFrame:ToObjectSpace(model:GetPivot())
        local function desiredRootFrame()
            local look = root.CFrame.LookVector
            local direction = Vector3.new(look.X, 0, look.Z)
            if direction.Magnitude < 0.001 then direction = Vector3.new(0, 0, -1) end
            local position = root.Position + Vector3.new(0, humanoid.Sit and 0 or baseOffset + groundCorrection, 0)
            return CFrame.lookAt(position, position + direction.Unit)
        end
        -- A camera-local folder keeps the decorative rig out of ordinary workspace
        -- character scans. It remains a descendant of Workspace for animations.
        local visualFolder = Instance.new("Folder")
        visualFolder.Name = "LocalAvatarVisuals"
        visualFolder.Parent = workspace.CurrentCamera or workspace
        state.visualFolder = visualFolder
        model:PivotTo(desiredRootFrame() * pivotOffset)
        model.Parent = visualFolder
        state.model = model
        log("INFO", "SYNC", "Full-rig pivot; PostSimulation + post-camera render; visual foot alignment")
        log("INFO", "MODEL", "Parented", objectName(model), "root=" .. vec(visualRoot.Position),
            "expected=" .. vec(desiredRootFrame().Position), "real=" .. vec(root.Position))
        -- Reapply once after the rig has entered Workspace, since the engine can
        -- initialize humanoid parts and constraints when parenting the model.
        for _, object in ipairs(model:GetDescendants()) do
            if object:IsA("BasePart") then preparePart(object) end
        end
        local function followCharacter()
            if not root.Parent or not model.Parent or player.Character ~= character then return end
            local camera = workspace.CurrentCamera
            if camera and visualFolder.Parent ~= camera then visualFolder.Parent = camera end
            if not visualRoot.Anchored then
                log("WARN", "PHYSICS", "Visual root lost anchor; restoring")
                visualRoot.Anchored = true
            end
            -- Move the entire visual rig together, preserving the current animated pose.
            -- Moving only the root can leave constrained limbs one physics step behind.
            local desired = desiredRootFrame()
            local current = visualRoot.CFrame
            if (current.Position - desired.Position).Magnitude > 0.0001
                or current.LookVector:Dot(desired.LookVector) < 0.999999 then
                model:PivotTo(desired * current:ToObjectSpace(model:GetPivot()))
            end
        end
        local cameraRay = RaycastParams.new()
        cameraRay.FilterType = Enum.RaycastFilterType.Exclude
        cameraRay.FilterDescendantsInstances = {character, visualFolder}
        cameraRay.IgnoreWater = true
        cameraRay.RespectCanCollide = true
        -- Correct only the decorative rig. Never change the actual root, HipHeight,
        -- collision properties or camera when aligning the visual feet to the floor.
        local footParts = {}
        local footNames = visualHumanoid.RigType == Enum.HumanoidRigType.R6
            and {"Left Leg", "Right Leg"} or {"LeftFoot", "RightFoot"}
        for _, name in ipairs(footNames) do
            local foot = model:FindFirstChild(name)
            if foot and foot:IsA("BasePart") then table.insert(footParts, foot) end
        end
        local function footBottom()
            local bottom = math.huge
            for _, foot in ipairs(footParts) do
                if foot.Parent then
                    local cf, half = foot.CFrame, foot.Size * 0.5
                    local extent = math.abs(cf.RightVector.Y)*half.X
                        + math.abs(cf.UpVector.Y)*half.Y + math.abs(cf.LookVector.Y)*half.Z
                    bottom = math.min(bottom, foot.Position.Y - extent)
                end
            end
            if bottom == math.huge then return nil end
            return bottom
        end
        local nominalHeight = humanoid.HipHeight + root.Size.Y * 0.5
        if humanoid.RigType == Enum.HumanoidRigType.R6 then
            local leg = character:FindFirstChild("Left Leg")
            nominalHeight = nominalHeight + (leg and leg.Size.Y or 2)
        end
        nominalHeight = math.clamp(nominalHeight, 0.5, 30)
        local groundElapsed, lastGroundLog = 0, -math.huge
        local groundTarget, floorY, measuredGap = 0, nil, nil
        local lastGroundMode
        local function updateGround(dt)
            if not root.Parent or not model.Parent or player.Character ~= character then return end
            dt = math.clamp(dt or 1/60, 0, 0.1)
            local movement = humanoid:GetState()
            local grounded = humanoid.Health > 0 and not humanoid.Sit and not humanoid.PlatformStand
                and humanoid.FloorMaterial ~= Enum.Material.Air
                and (movement == Enum.HumanoidStateType.Running
                    or movement == Enum.HumanoidStateType.RunningNoPhysics
                    or movement == Enum.HumanoidStateType.Landed)
                and root.AssemblyLinearVelocity.Y < 3
            local mode = "air_or_seated"
            if state.settings and state.settings.groundSnap == false then
                grounded = false
                mode = "disabled"
            end
            if not grounded then
                groundCorrection, groundTarget, floorY, measuredGap = 0, 0, nil, nil
                groundElapsed = 1
            else
                groundElapsed = groundElapsed + dt
                if groundElapsed >= 1/30 or floorY == nil then
                    groundElapsed = 0
                    local hit = workspace:Raycast(root.Position + Vector3.new(0, 0.15, 0),
                        Vector3.new(0, -(nominalHeight + 0.9), 0), cameraRay)
                    local actualDepth = hit and (root.Position.Y - hit.Position.Y)
                    if hit and hit.Normal.Y > 0.35 and math.abs(actualDepth - nominalHeight) <= 0.8 then
                        floorY = hit.Position.Y
                    else
                        floorY = nil
                    end
                end
                local bottom = footBottom()
                local depth = bottom and (visualRoot.Position.Y - bottom)
                if floorY and depth and depth > 0.1 and depth < 30 and math.abs(depth - visualHeight) < 3 then
                    local uncorrectedBottom = root.Position.Y + baseOffset - depth
                    measuredGap = uncorrectedBottom - floorY
                    groundTarget = math.clamp(0.015 - measuredGap, -2, 2)
                    if math.abs(groundTarget) < 0.025 then groundTarget = 0 end
                    mode = "grounded"
                else
                    groundTarget, measuredGap = 0, nil
                    mode = floorY and "invalid_feet" or "no_valid_floor"
                end
                -- Frame-rate independent smoothing avoids snapping on uneven ground.
                groundCorrection = groundCorrection + (groundTarget-groundCorrection)*(1-math.exp(-22*dt))
                if math.abs(groundCorrection-groundTarget) < 0.005 then groundCorrection = groundTarget end
            end
            local now = os.clock()
            if mode ~= lastGroundMode or now-lastGroundLog >= 1 then
                lastGroundMode, lastGroundLog = mode, now
                if not state.settings or state.settings.debug or mode == "invalid_feet" then
                    log("INFO","GROUND","mode="..mode,"feet="..#footParts,
                        "floorY="..tostring(floorY),"rawGap="..(measuredGap and string.format("%.3f",measuredGap) or "nil"),
                        "correction="..string.format("%.3f",groundCorrection),
                        "target="..string.format("%.3f",groundTarget),
                        "estimatedGap="..(measuredGap and string.format("%.3f",measuredGap+groundCorrection) or "nil"))
                end
            end
        end
        local lastCameraWarning = -math.huge
        local function checkCamera()
            local camera = workspace.CurrentCamera
            if not camera or not humanoid.Parent then return end
            local subject = camera.CameraSubject
            if subject and subject:IsDescendantOf(model) then
                log("WARN", "CAMERA", "Unexpected visual camera subject", objectName(subject), "restoring real humanoid")
                camera.CameraSubject = humanoid
                subject = humanoid
            end
            -- Do not interfere with cutscenes, spectating or scripted cameras.
            if camera.CameraType == Enum.CameraType.Scriptable then return end
            if subject ~= humanoid and subject ~= root and subject ~= character:FindFirstChild("Head") then return end
            local head = character:FindFirstChild("Head")
            local focus = head and head.Position or root.Position
            local position = camera.CFrame.Position
            local floor = workspace:Raycast(root.Position, Vector3.new(0, -math.clamp(originalHeight + 1.5, 2, 32), 0), cameraRay)
            if floor and humanoid.FloorMaterial ~= Enum.Material.Air
                and position.Y < floor.Position.Y + 0.05 then
                local direction = position - focus
                if direction.Magnitude > 0.05 then
                    local hit = workspace:Raycast(focus, direction, cameraRay)
                    local safePosition
                    if hit then
                        safePosition = focus + direction.Unit * math.max(0.1, hit.Distance - 0.3)
                    else
                        safePosition = Vector3.new(position.X, floor.Position.Y + 0.35, position.Z)
                    end
                    if safePosition.Y < floor.Position.Y + 0.1 then
                        safePosition = Vector3.new(safePosition.X, floor.Position.Y + 0.35, safePosition.Z)
                    end
                    if (safePosition - focus).Magnitude > 0.05 then
                        camera.CFrame = CFrame.lookAt(safePosition, focus)
                        camera.Focus = CFrame.new(focus)
                    end
                end
                if os.clock() - lastCameraWarning > 2 then
                    lastCameraWarning = os.clock()
                    log("WARN", "CAMERA", string.format("Camera recovery | real Y=%.2f | visual Y=%.2f | camera Y=%.2f | floor Y=%.2f",
                        root.Position.Y, visualRoot.Position.Y, position.Y, floor.Position.Y))
                end
            end
        end
        log("INFO", "HEIGHT", string.format("Camera isolation v3 | real=%s | visual=%s | height %.2f / %.2f | offset %.2f",
            tostring(humanoid.RigType), tostring(visualHumanoid.RigType), originalHeight, visualHeight, baseOffset))
        connect(model.DescendantAdded, function(object)
            if object:IsA("BasePart") then
                preparePart(object)
                table.insert(parts, object)
            elseif object:IsA("AnimationConstraint") then
                object.IsKinematic = true
                object.Enabled = true
            elseif object:IsA("BaseScript") then
                object:Destroy()
            end
        end, true)
        local animator = visualHumanoid:FindFirstChildOfClass("Animator")
        if not animator then animator = Instance.new("Animator") animator.Parent = visualHumanoid end
        local failedAnimations = {}
        local function getTrack(name)
            if state.settings and state.settings.safeMode then return nil end
            if state.tracks[name] then return state.tracks[name] end
            if failedAnimations[name] or not animationIds[name] then return nil end
            local animation = Instance.new("Animation")
            animation.Name, animation.AnimationId, animation.Parent = name, animationIds[name], model
            local trackOk, track = pcall(function() return animator:LoadAnimation(animation) end)
            if trackOk then
                track.Looped = name ~= "jump"
                track.Priority = name == "idle" and Enum.AnimationPriority.Idle or Enum.AnimationPriority.Movement
                state.tracks[name] = track
                log("INFO", "ANIMATION", "Track loaded", name, animationIds[name])
                return track
            end
            failedAnimations[name] = true
            animation:Destroy()
            log("WARN", "ANIMATION", "Load failed", name, animationIds[name], track)
            return nil
        end
        getTrack("idle")
        -- Do not load or play animations on the real character.
        -- All custom animation tracks are confined to the visual rig.
        local sharedStatus = "Local only | " .. VERSION
        local currentAnimation
        local function play(name, speed)
            if state.settings and state.settings.safeMode then
                if currentAnimation and state.tracks[currentAnimation] then state.tracks[currentAnimation]:Stop(.15) end
                currentAnimation=nil
                return
            end
            local track = getTrack(name)
            if not track then name = "idle" track = getTrack(name) end
            if not track then return end
            if currentAnimation ~= name then
                local previous = currentAnimation and state.tracks[currentAnimation]
                if previous then previous:Stop(0.15) end
                currentAnimation = name
                log("INFO", "ANIMATION", "Playing", name, "id=" .. tostring(animationIds[name]))
                track:Play(0.15)
            elseif track.Looped and not track.IsPlaying then track:Play(0.15) end
            local desiredSpeed = speed or 1
            if math.abs(track.Speed - desiredSpeed) > 0.02 then track:AdjustSpeed(desiredSpeed) end
        end
        local function hide(object)
            if object:IsA("BasePart") or object:IsA("Decal") then
                if state.hidden[object] ~= nil then return end
                local ok, original = pcall(function() return object.LocalTransparencyModifier end)
                if not ok then return end
                state.hidden[object] = original
                object.LocalTransparencyModifier = 1
                -- Camera transparency is reconciled in the render callback,
                -- avoiding recursive property-change feedback with the native camera.
            end
        end
        for _, object in ipairs(character:GetDescendants()) do hide(object) end
        local hiddenCount = 0
        for _ in pairs(state.hidden) do hiddenCount = hiddenCount + 1 end
        log("INFO", "VISIBILITY", "Original character hidden locally", "objects=" .. hiddenCount)
        connect(character.DescendantAdded, hide, true)
        connect(humanoid.StateChanged, function(old, new)
            log("INFO", "HUMANOID", old.Name .. " -> " .. new.Name, "real=" .. vec(root.Position), "velocity=" .. vec(root.AssemblyLinearVelocity))
        end, true)
        connect(humanoid.Died, function()
            log("WARN", "HUMANOID", "Real character died", "real=" .. vec(root.Position))
        end, true)
        -- Sample the actual character after physics, not before it.
        connect(RunService.PostSimulation, function(dt)
            updateGround(dt)
            followCharacter()
        end, true)
        -- Align again immediately before display, after the native camera update.
        local renderName = "LocalAvatarVisualCamera_" .. HttpService:GenerateGUID(false)
        RunService:BindToRenderStep(renderName, Enum.RenderPriority.Camera.Value + 1, function()
            if state.stopped or not root.Parent or not model.Parent or player.Character ~= character then return end
            followCharacter()
            checkCamera()
            for object in pairs(state.hidden) do
                if object.Parent and object.LocalTransparencyModifier ~= 1 then
                    object.LocalTransparencyModifier = 1
                end
            end
        end)
        state.unbindVisualRender = function() RunService:UnbindFromRenderStep(renderName) end
        play("idle")
        local lastFirstPerson, elapsed, lastRevision = nil, 0, -1
        local lastDiagnostic = 0
        local lastRootY = root.Position.Y
        local lastState, lastSubject
        local locomotion = "idle"
        local diagnosticStart = os.clock()
        connect(RunService.PreRender, function(dt)
            if not root.Parent or not model.Parent or player.Character ~= character then return end
            local movementState = humanoid:GetState()
            local camera, head = workspace.CurrentCamera, character:FindFirstChild("Head")
            local firstPerson = not not (camera and head and (camera.CFrame.Position - head.Position).Magnitude < 1)
            if firstPerson ~= lastFirstPerson then
                lastFirstPerson = firstPerson
                for part in pairs(headParts) do
                    if part.Parent then part.LocalTransparencyModifier = firstPerson and 1 or 0 end
                end
            end
            elapsed = elapsed + dt
            if elapsed < 1 / 20 and lastRevision == state.animationRevision then return end
            elapsed = 0
            local now = os.clock()
            local expected = desiredRootFrame().Position
            local drift = (visualRoot.Position - expected).Magnitude
            local subject = camera and camera.CameraSubject
            local unusual = drift > 1 or math.abs(root.Position.Y - lastRootY) > 4
            local interval = now - diagnosticStart < 15 and 0.5 or 2
            if (not state.settings or state.settings.debug or unusual) and (now - lastDiagnostic >= interval or ((unusual or subject ~= lastSubject) and now - lastDiagnostic >= 0.25)) then
                lastDiagnostic = now
                local camType = camera and camera.CameraType.Name or "nil"
                log(unusual and "WARN" or "INFO", "MOTION",
                    "real=" .. vec(root.Position), "visual=" .. vec(visualRoot.Position),
                    "expected=" .. vec(expected), "drift=" .. string.format("%.2f", drift),
                    "velocity=" .. vec(root.AssemblyLinearVelocity), "visualVelocity=" .. vec(visualRoot.AssemblyLinearVelocity),
                    "state=" .. movementState.Name, "floor=" .. humanoid.FloorMaterial.Name,
                    "health=" .. humanoid.Health, "visualAnchored=" .. tostring(visualRoot.Anchored),
                    "realAnchored=" .. tostring(root.Anchored), "cameraType=" .. camType,
                    "camera=" .. (camera and vec(camera.CFrame.Position) or "nil"),
                    "subject=" .. objectName(subject), "animation=" .. tostring(currentAnimation))
                lastRootY, lastSubject, lastState = root.Position.Y, subject, movementState
            end
            if lastRevision ~= state.animationRevision then
                lastRevision = state.animationRevision
                local previous = currentAnimation and state.tracks[currentAnimation]
                if previous then previous:Stop(0.15) end
                currentAnimation = nil
            end
            if humanoid.Health <= 0 then
                for _, track in pairs(state.tracks) do if track.IsPlaying then track:Stop(0.15) end end
                return
            end
            local velocity = root.AssemblyLinearVelocity
            local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
            local moving = humanoid.MoveDirection.Magnitude > 0.05
            if state.animationMode ~= "auto" then
                play(state.animationMode, 1)
                return
            end
            if humanoid.Sit then play("sit")
            elseif movementState == Enum.HumanoidStateType.Jumping then play("jump")
            elseif movementState == Enum.HumanoidStateType.Freefall then play("fall")
            elseif movementState == Enum.HumanoidStateType.Climbing then play("climb", math.clamp(math.abs(velocity.Y) / 5, 0, 3))
            elseif movementState == Enum.HumanoidStateType.Swimming then
                if velocity.Magnitude > 1 then play("swim", math.clamp(velocity.Magnitude / 10, 0.2, 3)) else play("swimidle") end
            elseif moving and speed > (locomotion == "idle" and 0.65 or 0.35) then
                -- Hysteresis prevents walk/run tracks from alternating near the speed threshold.
                local nextMode = (locomotion == "run" and speed >= 9 or speed > 11) and "run" or "walk"
                if nextMode ~= locomotion then
                    log("INFO", "LOCOMOTION", locomotion .. " -> " .. nextMode, "speed=" .. string.format("%.2f", speed))
                    locomotion = nextMode
                end
                play(locomotion, math.clamp(speed / (locomotion == "run" and 16 or 8), 0.2, 3))
            else
                if locomotion ~= "idle" then log("INFO", "LOCOMOTION", locomotion .. " -> idle") end
                locomotion = "idle"
                play("idle")
            end
        end, true)
        snapshot.AnimationIds = animationIds
        state.selectedSnapshot = snapshot
        input.Text = snapshot.Username
        state.skippedAccessories = skippedAccessories
        if state.recordHistory then state.recordHistory(snapshot) end
        if state.onApplied then state.onApplied(snapshot) end
        setStatus("Applied @" .. snapshot.Username .. " | " .. tostring(#snapshot.Accessories)
            .. " captured, " .. tostring(#skippedAccessories) .. " skipped\n" .. sharedStatus)
    end)
    if description then description:Destroy() end
    if not ok then
        if model then model:Destroy() end
        if not cancelled() then
            state:ClearAvatar()
            state.selectedSnapshot = nil
            setStatus(tostring(err):match("[^\n]+$") or "Loading failed.", true)
        end
        log("ERROR", "APPLY", err)
    end
end

local function longQuote(text)
    local equals = ""
    while (text .. "]" .. equals .. "]"):find("]" .. equals .. "]", 1, true) ~= #text + 1 do
        equals = equals .. "="
    end
    return "[" .. equals .. "[\n" .. text .. "]" .. equals .. "]"
end

local function inspectedSnapshot()
    local query = input.Text:match("^%s*(.-)%s*$"):gsub("^@", ""):lower()
    for _, snap in ipairs({state.draftSnapshot or false, state.previewSnapshot or false, state.selectedSnapshot or false}) do
        if snap and (query == snap.Username:lower() or query == tostring(snap.UserId)) then return snap end
    end
    return nil
end

-- Asset inspection follows the visible comparison side, independently of
-- the search target used by Apply, favorites and script exports.
local function visibleAssetSnapshot()
    local query = input.Text:match("^%s*(.-)%s*$"):gsub("^@", "")
    -- With no search, the only available avatar is the original character.
    local original = state.compareOriginal or query == ""
    if not original then
        local snapshot = inspectedSnapshot()
        if snapshot then return snapshot, nil, false end
        -- A typed but unresolved name must not be mistaken for the displayed avatar.
        if state.previewSnapshot or state.selectedSnapshot then
            return nil, "Search this avatar first.", false
        end
        original = true
    end
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return nil, "Original character unavailable." end
    local description
    local ok, result = pcall(function()
        description = humanoid:GetAppliedDescription()
        return capture(description, player.Name, player.UserId, humanoid.RigType)
    end)
    if description then description:Destroy() end
    if not ok then
        log("WARN", "ASSETS", "Original description unavailable", result)
        return nil, "Could not read original avatar."
    end
    return result, nil, true
end

local function exportScript()
    local snapshot = inspectedSnapshot()
    if not snapshot then setStatus("Search or apply an avatar before exporting.", true) return end
    local json = HttpService:JSONEncode(snapshot)
    return "local SNAPSHOT_JSON = " .. longQuote(json)
        .. "\nlocal SOURCE = " .. longQuote(ENGINE_SOURCE)
        .. "\nlocal compile = assert(loadstring, 'This script requires loadstring.')"
        .. "\nlocal run = assert(compile(SOURCE))()"
        .. "\nrun(game:GetService('HttpService'):JSONDecode(SNAPSHOT_JSON), SOURCE)\n"
end

local function idReport(snapshot)
    local lines = {"Username: " .. snapshot.Username, "UserId: " .. tostring(snapshot.UserId),
        "Rig: " .. snapshot.RigType, "Captured: " .. snapshot.CapturedAt, "", "BODY / CLOTHING / ANIMATION IDS"}
    local idProperties = {"Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg", "Face",
        "Shirt", "Pants", "GraphicTShirt", "IdleAnimation", "WalkAnimation", "RunAnimation",
        "JumpAnimation", "FallAnimation", "ClimbAnimation", "SwimAnimation", "MoodAnimation"}
    for _, name in ipairs(idProperties) do table.insert(lines, name .. ": " .. tostring(snapshot.Properties[name] or 0)) end
    table.insert(lines, "\nACCESSORIES: " .. tostring(#snapshot.Accessories))
    for index, entry in ipairs(unpackValue(snapshot.Accessories)) do
        table.insert(lines, tostring(index) .. ". " .. tostring(entry.AccessoryType)
            .. " | AssetId: " .. tostring(entry.AssetId) .. " | Layered: " .. tostring(entry.IsLayered)
            .. " | Order: " .. tostring(entry.Order or 0))
    end
    table.insert(lines, "\nSKIPPED IN LOCAL MODEL: " .. tostring(#(state.skippedAccessories or {})))
    for _, name in ipairs(state.skippedAccessories or {}) do table.insert(lines, name) end
    table.insert(lines, "\nRESOLVED PLAYBACK ANIMATIONS")
    local names = {}
    for name in pairs(snapshot.AnimationIds or {}) do table.insert(names, name) end
    table.sort(names)
    for _, name in ipairs(names) do table.insert(lines, name .. ": " .. snapshot.AnimationIds[name]) end
    table.insert(lines, "\nEMOTES")
    local emotes = unpackValue(snapshot.Emotes or {})
    local emoteNames = {}
    for name in pairs(emotes) do table.insert(emoteNames, name) end
    table.sort(emoteNames)
    for _, name in ipairs(emoteNames) do
        local ids = {}
        for _, id in ipairs(emotes[name]) do table.insert(ids, tostring(id)) end
        table.insert(lines, name .. ": " .. table.concat(ids, ", "))
    end
    table.insert(lines, "\nFULL SNAPSHOT JSON\n" .. HttpService:JSONEncode(snapshot))
    return table.concat(lines, "\n")
end


-- Local library: bounded history and favorites, with optional disk persistence.
local libraryPath = "avatar_changer_library_v2.json"
local library = {history = {}, favorites = {}}
local function normalizeList(list, limit)
    local result, seen = {}, {}
    if type(list) ~= "table" then return result end
    for _, entry in ipairs(list) do
        if type(entry) == "table" and type(entry.Username) == "string"
            and #entry.Username <= 32 and type(entry.UserId) == "number"
            and entry.UserId > 0 and not seen[entry.UserId] then
            seen[entry.UserId] = true
            table.insert(result, {Username = entry.Username, UserId = entry.UserId})
            if #result >= limit then break end
        end
    end
    return result
end
local stored = env.AvatarChangerLibraryV2
if type(readfile) == "function" then
    local ok, decoded = pcall(function()
        local raw = readfile(libraryPath)
        assert(#raw < 200000, "Library too large")
        return HttpService:JSONDecode(raw)
    end)
    if ok and type(decoded) == "table" then stored = decoded end
end
if type(stored) == "table" then
    library.history = normalizeList(stored.history, 30)
    library.favorites = normalizeList(stored.favorites, 60)
end
local function persistLibrary()
    env.AvatarChangerLibraryV2 = library
    if type(writefile) == "function" then
        local ok, err = pcall(function()
            writefile(libraryPath, HttpService:JSONEncode(library))
        end)
        if not ok then warn("[Avatar Changer] Library kept in memory: " .. tostring(err)) end
    end
end
local function favoriteIndex(userId)
    for i, entry in ipairs(library.favorites) do
        if entry.UserId == userId then return i end
    end
end
local function updateFavoriteButton()
    local snapshot = inspectedSnapshot()
    favoriteButton.Text = snapshot and favoriteIndex(snapshot.UserId) and "Favorite -" or "Favorite +"
end
state.recordHistory = function(snapshot)
    for i = #library.history, 1, -1 do
        if library.history[i].UserId == snapshot.UserId then table.remove(library.history, i) end
    end
    table.insert(library.history, 1, {Username = snapshot.Username, UserId = snapshot.UserId})
    while #library.history > 30 do table.remove(library.history) end
    persistLibrary()
    updateFavoriteButton()
end
connect(favoriteButton.Activated, function()
    local snapshot = inspectedSnapshot()
    if not snapshot then setStatus("Search or apply an avatar first.", true) return end
    local i = favoriteIndex(snapshot.UserId)
    if i then table.remove(library.favorites, i)
    else
        table.insert(library.favorites, 1, {Username = snapshot.Username, UserId = snapshot.UserId})
        while #library.favorites > 60 do table.remove(library.favorites) end
    end
    persistLibrary()
    updateFavoriteButton()
    setStatus(i and "Favorite removed." or "Favorite saved.")
end)

-- Shared modal for animation choices, avatar history, favorites, and 3D preview.
local modal = create("Frame", {
    Size = UDim2.new(0.88, 0, 0.76, 0), Position = UDim2.fromScale(0.5, 0.5),
    AnchorPoint = Vector2.new(0.5, 0.5),
    BackgroundColor3 = Color3.fromRGB(24, 25, 32), BorderSizePixel = 0,
    Visible = false, ZIndex = 20
}, gui)
corner(modal)
create("UISizeConstraint", {MaxSize = Vector2.new(650, 540)}, modal)
local modalTitle = create("TextLabel", {
    Size = UDim2.new(1, -100, 0, 40), Position = UDim2.fromOffset(12, 0),
    BackgroundTransparency = 1, Text = "", TextColor3 = Color3.new(1, 1, 1),
    Font = Enum.Font.GothamBold, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 21
}, modal)
local modalClose = button("Close", 0, 0, 80, modal)
modalClose.Position = UDim2.new(1, -90, 0, 4)
modalClose.ZIndex = 22
local list = create("ScrollingFrame", {
    Size = UDim2.new(1, -24, 1, -58), Position = UDim2.fromOffset(12, 48),
    BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5,
    CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 21
}, modal)
create("UIListLayout", {Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder}, list)
local viewport = create("ViewportFrame", {
    Size = UDim2.new(1, -24, 1, -98), Position = UDim2.fromOffset(12, 48),
    BackgroundColor3 = Color3.fromRGB(15, 17, 23), BorderSizePixel = 0, Visible = false,
    Active = true, ZIndex = 21, Ambient = Color3.fromRGB(170, 170, 180),
    LightColor = Color3.fromRGB(255, 246, 235), LightDirection = Vector3.new(-1, -1, -1)
}, modal)
corner(viewport)
local rotateButton = button("Auto rotate: ON", 0, 0, 145, modal)
rotateButton.Position = UDim2.new(0, 12, 1, -42)
rotateButton.Visible, rotateButton.ZIndex = false, 22
local hint = create("TextLabel", {
    Size = UDim2.new(1, -170, 0, 36), Position = UDim2.new(0, 160, 1, -42),
    BackgroundTransparency = 1, Text = "Drag to rotate", TextWrapped = true,
    TextColor3 = Color3.fromRGB(180, 185, 200), Font = Enum.Font.Gotham, TextSize = 12,
    Visible = false, ZIndex = 22
}, modal)
local world = create("WorldModel", {}, viewport)
local camera = create("Camera", {FieldOfView = 35}, viewport)
viewport.CurrentCamera = camera
local previewEpoch, yaw, autoRotate = 0, 0, true
local focus, distance, previewDrag, lastX, previewConnection
local previewBounds, previewZoom = nil, 1
local function clearPreview()
    previewEpoch = previewEpoch + 1
    if previewConnection then previewConnection:Disconnect() previewConnection = nil end
    if state.previewIdleTrack then
        local track=state.previewIdleTrack
        state.previewIdleTrack=nil
        pcall(function() track:Stop(0) track:Destroy() end)
    end
    world:ClearAllChildren()
    focus, distance, previewDrag = nil, nil, nil
    previewBounds, previewZoom = nil, 1
    -- A render reset must not erase the selected target's description or
    -- animation IDs. Explicit new searches invalidate the search cache instead.
    if state.stopped then state.previewSnapshot = nil end
end
state.clearPreview = clearPreview
local function updateCamera()
    if not focus then return end
    camera.CFrame = CFrame.lookAt(focus + Vector3.new(math.sin(yaw) * distance, distance * 0.12,
        math.cos(yaw) * distance), focus)
end
local function fitPreviewCamera()
    if not previewBounds then return end
    local vp = viewport.AbsoluteSize
    if vp.X < 2 or vp.Y < 2 then return end
    local aspect = vp.X / vp.Y
    local vertical = math.rad(camera.FieldOfView / 2)
    local horizontal = math.atan(math.tan(vertical) * aspect)
    local radius = previewBounds.Magnitude / 2
    distance = math.max(0.5, radius / math.sin(math.min(vertical, horizontal)) * 1.10) * previewZoom
    updateCamera()
end
connect(viewport:GetPropertyChangedSignal("AbsoluteSize"), fitPreviewCamera)
local function closeModal()
    if state.clearExtraPreview then state.clearExtraPreview() end
    if not state.openEmbeddedPreview then clearPreview() end
    modal.Visible = false
end
connect(modalClose.Activated, closeModal)
connect(rotateButton.Activated, function()
    autoRotate = not autoRotate
    rotateButton.Text = autoRotate and "Auto rotate: ON" or "Auto rotate: OFF"
end)
connect(viewport.InputBegan, function(event)
    if event.UserInputType == Enum.UserInputType.Touch or event.UserInputType == Enum.UserInputType.MouseButton1 then
        previewDrag, lastX = event, event.Position.X
    end
end)
connect(UserInputService.InputChanged, function(event)
    if previewDrag and (event == previewDrag or (previewDrag.UserInputType == Enum.UserInputType.MouseButton1
        and event.UserInputType == Enum.UserInputType.MouseMovement)) then
        yaw = yaw + (event.Position.X - lastX) * 0.012
        lastX = event.Position.X
        updateCamera()
    end
end)
connect(UserInputService.InputEnded, function(event)
    if event == previewDrag then previewDrag = nil end
end)
local function openModal(titleText, is3D)
    if state.clearExtraPreview then state.clearExtraPreview() end
    if not state.openEmbeddedPreview then clearPreview() end
    for _, child in ipairs(list:GetChildren()) do
        if child:IsA("GuiObject") then child:Destroy() end
    end
    modalTitle.Text = titleText
    list.CanvasPosition = Vector2.zero
    list.Visible = not is3D
    if not state.openEmbeddedPreview then
        viewport.Visible, rotateButton.Visible, hint.Visible = is3D, is3D, is3D
    else
        rotateButton.Visible = false
    end
    modal.Visible = true
end
local function rowButton(text, callback)
    local row = button(text, 0, 0, 100, list)
    row.Size = UDim2.new(1, -8, 0, 40)
    row.ZIndex = 22
    row.Activated:Connect(callback)
    return row
end
local function showLibrary(favorites)
    openModal(favorites and "Favorites" or "Avatar history", false)
    local entries = favorites and library.favorites or library.history
    if #entries == 0 then
        rowButton("No avatars yet", function() end)
    end
    for _, entry in ipairs(entries) do
        local selected = entry
        rowButton("@" .. selected.Username .. " | " .. tostring(selected.UserId), function()
            input.Text = tostring(selected.UserId)
            closeModal()
            task.spawn(loadAvatar, input.Text)
        end)
    end
    if #entries > 0 then
        rowButton(favorites and "Clear all favorites (confirm)" or "Clear history (confirm)", function()
            openModal("Confirm clearing " .. (favorites and "favorites" or "history"), false)
            rowButton("Confirm clear", function()
                table.clear(entries)
                persistLibrary()
                updateFavoriteButton()
                showLibrary(favorites)
            end)
            rowButton("Cancel", function() showLibrary(favorites) end)
        end)
    end
end
connect(historyButton.Activated, function() if state.openLibrary then state.openLibrary(false) else showLibrary(false) end end)
connect(favoritesButton.Activated, function() if state.openLibrary then state.openLibrary(true) else showLibrary(true) end end)
connect(animationButton.Activated, function()
    openModal("Local animation selector", false)
    local snapshot = state.selectedSnapshot
    local available = snapshot and snapshot.AnimationIds
    local choices = {"auto", "idle", "walk", "run", "jump", "fall", "climb", "swim", "swimidle", "sit"}
    for _, name in ipairs(choices) do
        if name == "auto" or not available or available[name] then
            local selected = name
            rowButton((state.animationMode == selected and "[Selected] " or "") .. selected, function()
                state.animationMode = selected
                state.animationRevision = state.animationRevision + 1
                animationButton.Text = selected == "auto" and "Animations" or "Anim: " .. selected
                closeModal()
                setStatus("Local animation: " .. selected)
            end)
        end
    end
end)
-- Static preview rigs have no physics step to assemble loose parts. Resolve
-- the rest pose from the rig joints/attachments before freezing the model.
local function assemblePreview(model)
    local root = assert(model:FindFirstChild("HumanoidRootPart"), "Missing preview root")
    local graph, body, parts = {}, {}, {}
    for _, item in ipairs(model:GetDescendants()) do
        if item:IsA("BaseScript") then
            item:Destroy()
        elseif item:IsA("BasePart") then
            item.CanCollide, item.CanTouch, item.CanQuery = false, false, false
            item.LocalTransparencyModifier = 0
            graph[item] = {}
            table.insert(parts, item)
            if item.Parent == model then body[item] = true end
        elseif item:IsA("Decal") then
            pcall(function() item.LocalTransparencyModifier = 0 end)
        end
    end
    local h = model:FindFirstChildOfClass("Humanoid")
    if h then
        h.EvaluateStateMachine = false
        h.AutoRotate = false
        h.RequiresNeck = false
    end
    local function edge(a,b,offset)
        if not graph[a] or not graph[b] or a==b then return end
        table.insert(graph[a], {part=b, offset=offset})
        table.insert(graph[b], {part=a, offset=offset:Inverse()})
    end
    local motors, constraints, welds = 0,0,0
    for _, j in ipairs(model:GetDescendants()) do
        if j:IsA("Motor6D") or j:IsA("Weld") or j:IsA("ManualWeld") then
            edge(j.Part0,j.Part1,j.C0*j.C1:Inverse())
            motors=motors+1
        elseif j:IsA("AnimationConstraint") or j:IsA("RigidConstraint") then
            local a,b=j.Attachment0,j.Attachment1
            if a and b and a.Parent:IsA("BasePart") and b.Parent:IsA("BasePart") then
                edge(a.Parent,b.Parent,a.CFrame*b.CFrame:Inverse())
                constraints=constraints+1
            end
        elseif j:IsA("WeldConstraint") then
            -- WeldConstraint has no exposed rest offset. Do not reuse a
            -- potentially broken world-space displacement for body joints.
            welds=welds+1
        end
    end
    -- Rig attachments provide a second source of rest transforms for R15.
    local bodyAttachments={}
    for part in pairs(body) do
        for _, a in ipairs(part:GetChildren()) do
            if a:IsA("Attachment") then
                local bucket=bodyAttachments[a.Name] or {}
                bodyAttachments[a.Name]=bucket
                table.insert(bucket,a)
            end
        end
    end
    for name,bucket in pairs(bodyAttachments) do
        if name:sub(-13)=="RigAttachment" and #bucket==2 then
            local a,b=bucket[1],bucket[2]
            edge(a.Parent,b.Parent,a.CFrame*b.CFrame:Inverse())
        end
    end
    -- Accessory attachments are resolved against the actual body, rather
    -- than leaving a disconnected Handle at its original asset position.
    for _, accessory in ipairs(model:GetChildren()) do
        if accessory:IsA("Accessory") then
            local handle=accessory:FindFirstChild("Handle")
            if handle and handle:IsA("BasePart") then
                for _, a in ipairs(handle:GetChildren()) do
                    local matches=a:IsA("Attachment") and bodyAttachments[a.Name]
                    if matches and #matches>0 then
                        local b=matches[1]
                        edge(b.Parent,handle,b.CFrame*a.CFrame:Inverse())
                        break
                    end
                end
            end
        end
    end
    local frames={[root]=CFrame.new()}
    local queue={root}
    local cursor=1
    while cursor<=#queue do
        local part=queue[cursor]
        cursor=cursor+1
        for _, link in ipairs(graph[part]) do
            if not frames[link.part] then
                frames[link.part]=frames[part]*link.offset
                table.insert(queue,link.part)
            end
        end
    end
    local missing, skipped={},{}
    for part in pairs(body) do
        if not frames[part] then table.insert(missing,part.Name) end
    end
    log(#missing>0 and "WARN" or "INFO","PREVIEW_RIG",
        "parts="..#parts,"assembled="..#queue,"joints="..motors,
        "constraints="..constraints,"weldConstraints="..welds,
        "missingBody="..table.concat(missing,","))
    if #missing>0 then return false,"Unconnected body: "..table.concat(missing,", ") end
    -- Freeze only after all desired positions have been calculated. Assign
    -- exact per-part frames, rather than relying on PivotTo to assemble joints.
    for _, part in ipairs(parts) do part.Anchored=true end
    for _, part in ipairs(parts) do
        if frames[part] then part.CFrame=frames[part]
        else
            part.LocalTransparencyModifier=1
            table.insert(skipped,part.Name)
        end
    end
    if #skipped>0 then
        log("WARN","PREVIEW_RIG","Disconnected visual parts hidden",table.concat(skipped,","))
    end
    root.Transparency=1
    return true
end

-- Shared animation engine for ViewportFrames. Only decorative models are changed.
local function prepareAnimatedPreview(model)
    local root=assert(model:FindFirstChild("HumanoidRootPart"),"Missing preview root")
    local h=assert(model:FindFirstChildOfClass("Humanoid"),"Missing preview humanoid")
    local rest={}
    for _,p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") then rest[p]=p.CFrame end
    end
    local converted,attached=0,0
    local motors={}
    local function remember(m)
        if m.Part0 and m.Part1 then
            motors[m.Part1]=motors[m.Part1] or {}
            motors[m.Part1][m.Part0]=true
        end
    end
    for _,j in ipairs(model:GetDescendants()) do if j:IsA("Motor6D") then remember(j) end end
    -- WorldModel supports Motor6D animation without physical constraint solving.
    -- Convert only this preview's upgraded R15 skeletal joints.
    for _,j in ipairs(model:GetDescendants()) do
        if j:IsA("AnimationConstraint") then
            local a,b=j.Attachment0,j.Attachment1
            local p0,p1=a and a.Parent,b and b.Parent
            if p0 and p1 and p0:IsA("BasePart") and p1:IsA("BasePart") then
                if p0.Parent==model and p1.Parent==model then
                    if not (motors[p1] and motors[p1][p0]) then
                        local m=Instance.new("Motor6D")
                        local name=a.Name:gsub("RigAttachment$","")
                        m.Name=name~="" and name or j.Name
                        m.Part0,m.Part1=p0,p1
                        m.C0,m.C1=a.CFrame,b.CFrame
                        m.Parent=p1
                        remember(m)
                        converted=converted+1
                    end
                else
                    local w=Instance.new("Weld")
                    w.Name="SSCRPreviewAttachment"
                    w.Part0,w.Part1=p0,p1
                    w.C0=p0.CFrame:ToObjectSpace(p1.CFrame)
                    w.C1=CFrame.new()
                    w.Parent=p1
                    attached=attached+1
                end
                j:Destroy()
            end
        elseif j:IsA("BallSocketConstraint") then
            j.Enabled=false
        end
    end
    -- If a rigid accessory was positioned by attachment matching alone,
    -- add a real weld so it follows the animated body.
    local linked={}
    for _,j in ipairs(model:GetDescendants()) do
        local p0,p1
        if j:IsA("JointInstance") or j:IsA("WeldConstraint") then p0,p1=j.Part0,j.Part1
        elseif j:IsA("RigidConstraint") then
            p0=j.Attachment0 and j.Attachment0.Parent
            p1=j.Attachment1 and j.Attachment1.Parent
        end
        if p0 and p1 then
            if p0.Parent==model then linked[p1]=true end
            if p1.Parent==model then linked[p0]=true end
        end
    end
    for _,acc in ipairs(model:GetChildren()) do
        if acc:IsA("Accessory") then
            local handle=acc:FindFirstChild("Handle")
            if handle and handle:IsA("BasePart") and handle.LocalTransparencyModifier<1 and not linked[handle] then
                for _,att in ipairs(handle:GetChildren()) do
                    if att:IsA("Attachment") then
                        for _,body in ipairs(model:GetChildren()) do
                            if body:IsA("BasePart") then
                                local match=body:FindFirstChild(att.Name)
                                if match and match:IsA("Attachment") then
                                    local weld=Instance.new("Weld")
                                    weld.Name="SSCRPreviewAccessoryWeld"
                                    weld.Part0,weld.Part1=body,handle
                                    weld.C0=body.CFrame:ToObjectSpace(handle.CFrame)
                                    weld.C1=CFrame.new()
                                    weld.Parent=handle
                                    linked[handle]=true
                                    attached=attached+1
                                    break
                                end
                            end
                        end
                        if linked[handle] then break end
                    end
                end
            end
        end
    end
    local count=0
    for _,j in ipairs(model:GetDescendants()) do if j:IsA("Motor6D") then count=count+1 end end
    assert(count>0,"No animatable Motor6D joints")
    for p,cf in pairs(rest) do
        if p.Parent then
            p.CFrame=cf
            p.Anchored=p==root or p.LocalTransparencyModifier>=1
            p.CanCollide,p.CanTouch,p.CanQuery=false,false,false
        end
    end
    root.Anchored=true
    h.EvaluateStateMachine=false
    h.AutoRotate=false
    local animator=h:FindFirstChildOfClass("Animator")
    if not animator then animator=Instance.new("Animator") animator.Parent=h end
    log("INFO","PREVIEW_ANIM","Prepared","motors="..count,"converted="..converted,"accessoryWelds="..attached)
    return animator,rest
end

local function playViewportAnimation(model,rig,mode,assetId,alive,report,onTrack)
    if state.settings and state.settings.safeMode then report("Safe Mode: animations disabled",false) return end
    local fallback=defaults[rig.Name] and defaults[rig.Name][mode]
    local candidates,seen={},{}
    local function add(value,source)
        local id=tonumber(tostring(value or ""):match("%d+"))
        if id and id>0 and not seen[id] then
            seen[id]=true
            table.insert(candidates,{id=id,source=source})
        end
    end
    if type(assetId)=="table" then
        for _,entry in ipairs(assetId) do add(entry.id,entry.source) end
    else
        add(assetId,"avatar")
    end
    add(fallback,"standard")
    if #candidates==0 then report("Animation unavailable for "..rig.Name,false) return end
    task.spawn(function()
        if not alive() then return end
        local ok,animator,rest=pcall(prepareAnimatedPreview,model)
        if not ok then
            if alive() then report("Rig setup failed: "..tostring(animator),false) end
            log("WARN","PREVIEW_ANIM","Rig setup failed",animator)
            return
        end
        for _,entry in ipairs(candidates) do
            if not alive() then return end
            local candidate=entry.id
            local source=entry.source or "avatar"
            if candidate==fallback then source="standard" end
            report("Loading "..mode.." | "..candidate.." ("..source..")",false)
            log("INFO","PREVIEW_ANIM","Trying",mode,candidate,"source="..source)
            local anim=Instance.new("Animation")
            anim.Name="SSCRViewport_"..mode
            anim.AnimationId="rbxassetid://"..candidate
            anim.Parent=model
            local track
            local loaded,err=pcall(function()
                track=animator:LoadAnimation(anim)
                track.Priority=mode=="idle" and Enum.AnimationPriority.Idle or Enum.AnimationPriority.Movement
                track.Looped=true
                track:Play(.12,1,1)
            end)
            if loaded then
                local provider=game:GetService("ContentProvider")
                local deadline=os.clock()+4
                local failure
                while alive() and track.Length<=0 and os.clock()<deadline do
                    local statusOk,status=pcall(function() return provider:GetAssetFetchStatus(anim.AnimationId) end)
                    if statusOk and (status.Name=="Failure" or status.Name=="TimedOut") then
                        failure=status.Name
                        break
                    end
                    task.wait(.08)
                end
                if alive() and track.Length>0 then
                    local start=track.TimePosition
                    task.wait(.15)
                    if alive() and track.IsPlaying and (track.TimePosition~=start or track.Length<.2) then
                        log("INFO","PREVIEW_ANIM","Playing",mode,candidate,"length="..string.format("%.3f",track.Length),
                            "time="..string.format("%.3f",track.TimePosition),source)
                        if onTrack then onTrack(track,candidate,source) end
                        report(mode.." | "..candidate.." ("..source..")",true)
                        return
                    end
                    err="Track did not advance"
                else err=failure or "Asset not loaded or preview closed" end
            end
            if track then pcall(function() track:Stop(0) track:Destroy() end) end
            anim:Destroy()
            if not alive() then return end
            log("WARN","PREVIEW_ANIM","Failed",mode,candidate,err)
        end
        if alive() then
            for p in pairs(rest) do if p.Parent then p.Anchored=true end end
            for p,cf in pairs(rest) do if p.Parent then p.CFrame=cf end end
            report("Animation unavailable; static preview",false)
        end
    end)
end

-- Resolve only from the displayed avatar's description and its generated rig.
-- Never use LocalPlayer.Character.Animate or the applied clone for an After preview.
local function resolvePreviewClips(model,desc,rig,snapshot,owner,mode)
    local candidates,seen={},{}
    local function add(value,source)
        local id=tonumber(tostring(value or ""):match("%d+"))
        if id and id>0 and not seen[id] then
            seen[id]=true
            table.insert(candidates,{id=id,source=source})
        end
    end
    -- The description can contain an animation catalog item rather than
    -- a directly playable clip. Prefer clips already resolved by Roblox.
    if snapshot and snapshot.AnimationIds then
        add(snapshot.AnimationIds[mode],"saved outfit")
    end
    local animate=model:FindFirstChild("Animate")
    local folder=animate and animate:FindFirstChild(mode)
    if folder then
        local animations={}
        for _,obj in ipairs(folder:GetDescendants()) do
            if obj:IsA("Animation") then table.insert(animations,obj) end
        end
        if folder:IsA("Animation") then table.insert(animations,folder) end
        table.sort(animations,function(a,b)
            local wa,wb=a:FindFirstChild("Weight"),b:FindFirstChild("Weight")
            local x=wa and wa:IsA("NumberValue") and wa.Value or 1
            local y=wb and wb:IsA("NumberValue") and wb.Value or 1
            if x==y then return a.Name<b.Name end
            return x>y
        end)
        for _,anim in ipairs(animations) do add(anim.AnimationId,"generated rig") end
    end
    local property=animationProperties[mode]
    local profileId=property and desc[property] or 0
    add(profileId,"profile")
    local fallback=defaults[rig.Name] and defaults[rig.Name][mode]
    add(fallback,"standard")
    local ids={}
    for _,entry in ipairs(candidates) do table.insert(ids,tostring(entry.id)..":"..entry.source) end
    log("INFO",mode=="idle" and "PREVIEW_IDLE" or "PREVIEW_ANIM","Avatar @"..owner,"mode="..mode,"description="..tostring(profileId),"candidates="..table.concat(ids,","))
    return candidates
end

local function startPreviewIdle(model,rig,candidates,epoch,owner)
    playViewportAnimation(model,rig,"idle",candidates,function()
        return not state.stopped and epoch==previewEpoch and model.Parent==world
    end,function(message,playing)
        hint.Text=message
    end,function(track,assetId,source)
        state.previewIdleTrack=track
        log("INFO","PREVIEW_IDLE","Showing @"..owner,"assetId="..assetId,"source="..source)
    end)
end

local function requestPreview(forceSearch)
    local query = input.Text:match("^%s*(.-)%s*$"):gsub("^@", "")
    if query == "" then
        if state.compareOriginal then query = player.Name else setStatus("Enter a username or UserId.", true) return end
    end
    local compareOriginal = state.compareOriginal==true
    -- Capture the matching target before clearing the old mannequin.
    local snapshot=not compareOriginal and not forceSearch and inspectedSnapshot() or nil
    if snapshot then snapshot=copySnapshot(snapshot) end
    if forceSearch and not compareOriginal then state.previewSnapshot=nil end
    if state.openEmbeddedPreview then state.openEmbeddedPreview() else openModal("3D preview - loading...", true) end
    hint.Text = "Loading avatar..."
    local epoch = previewEpoch
    task.spawn(function()
        local desc, model
        local ok, err = pcall(function()
            local rig
            local name, userId
            if compareOriginal then
                local h = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
                assert(h, "Original character unavailable")
                desc, rig, name = h:GetAppliedDescription(), h.RigType, player.Name .. " (original)"
                userId=player.UserId
            elseif snapshot and (query:lower() == snapshot.Username:lower() or query == tostring(snapshot.UserId)) then
                desc, rig, name = restoreDescription(snapshot), Enum.HumanoidRigType[snapshot.RigType], snapshot.Username
                userId = snapshot.UserId
            else
                userId = query:match("^%d+$") and tonumber(query) or Players:GetUserIdFromNameAsync(query)
                assert(userId and userId > 0, "Invalid UserId")
                name = Players:GetNameFromUserIdAsync(userId)
                desc = Players:GetHumanoidDescriptionFromUserIdAsync(userId)
                rig = Enum.HumanoidRigType.R15
                local infoOk, info = pcall(function() return Players:GetCharacterAppearanceInfoAsync(userId) end)
                if infoOk and info.playerAvatarType == "R6" then rig = Enum.HumanoidRigType.R6 end
            end
            if state.stopped or epoch ~= previewEpoch then return end
            local captured
            if not compareOriginal and userId then
                captured=capture(desc,name,userId,rig)
            end
            safeDescription(desc)
            model = Players:CreateHumanoidModelFromDescriptionAsync(desc, rig)
            if state.stopped or epoch ~= previewEpoch then return end
            local idleCandidates=resolvePreviewClips(model,desc,rig,snapshot,name,"idle")
            if captured then
                captured.AnimationIds=snapshot and snapshot.AnimationIds and copySnapshot(snapshot.AnimationIds) or {}
                -- Cache actual generated clips before AssemblePreview removes Animate.
                for mode in pairs(defaults[rig.Name]) do
                    local clips=mode=="idle" and idleCandidates or resolvePreviewClips(model,desc,rig,snapshot,name,mode)
                    for _,entry in ipairs(clips) do
                        if entry.source=="saved outfit" or entry.source=="generated rig" then
                            captured.AnimationIds[mode]="rbxassetid://"..entry.id
                            break
                        end
                    end
                end
                state.previewSnapshot=captured
                updateFavoriteButton()
            end
            local assembled, reason=assemblePreview(model)
            if not assembled then
                model:Destroy()
                model=nil
                if state.onPreview then state.onPreview(name,rig,desc) end
                if state.previewFallback and (userId or compareOriginal) then
                    state.previewFallback(userId or player.UserId,reason)
                    return
                end
                error(reason)
            end
            model.Parent = world
            viewport.CurrentCamera = camera
            camera.FieldOfView = 35
            -- Frame the actual body, not giant or displaced accessories.
            local rootPart = model:FindFirstChild("HumanoidRootPart")
            local headPart = model:FindFirstChild("Head")
            local origin = rootPart and rootPart.Position or headPart and headPart.Position or Vector3.zero
            local minPoint, maxPoint = nil, nil
            local bodyCount = 0
            for _, part in ipairs(model:GetChildren()) do
                if part:IsA("BasePart") and part ~= rootPart and part.Transparency < 1
                    and (part.Position-origin).Magnitude < 40 then
                    local cf, h = part.CFrame, part.Size*0.5
                    local r,u,l = cf.RightVector,cf.UpVector,cf.LookVector
                    local extent = Vector3.new(math.abs(r.X)*h.X+math.abs(u.X)*h.Y+math.abs(l.X)*h.Z,
                        math.abs(r.Y)*h.X+math.abs(u.Y)*h.Y+math.abs(l.Y)*h.Z,
                        math.abs(r.Z)*h.X+math.abs(u.Z)*h.Y+math.abs(l.Z)*h.Z)
                    local low,high=part.Position-extent,part.Position+extent
                    minPoint=minPoint and Vector3.new(math.min(minPoint.X,low.X),math.min(minPoint.Y,low.Y),math.min(minPoint.Z,low.Z)) or low
                    maxPoint=maxPoint and Vector3.new(math.max(maxPoint.X,high.X),math.max(maxPoint.Y,high.Y),math.max(maxPoint.Z,high.Z)) or high
                    bodyCount=bodyCount+1
                end
            end
            local fullCF,fullSize=model:GetBoundingBox()
            if minPoint and maxPoint then
                focus=(minPoint+maxPoint)*0.5
                previewBounds=maxPoint-minPoint
            else
                focus=origin
                previewBounds=Vector3.new(4,6,3)
            end
            previewZoom=1
            yaw=math.pi
            fitPreviewCamera()
            log("INFO","PREVIEW","@"..name,"bodyParts="..bodyCount,"body="..vec(previewBounds),
                "full="..vec(fullSize),"focus="..vec(focus),"fullCenter="..vec(fullCF.Position),
                "distance="..tostring(distance),"viewport="..tostring(viewport.AbsoluteSize))
            if not state.openEmbeddedPreview then modalTitle.Text = "3D preview @" .. name end
            hint.Text = "Drag to rotate"
            if state.onPreview then state.onPreview(name, rig, desc) end
            startPreviewIdle(model,rig,idleCandidates,epoch,name)
            local idlePaused=nil
            previewConnection = RunService.PreRender:Connect(function(dt)
                local visible=not state.previewIsVisible or state.previewIsVisible()
                local paused=not visible or (state.settings and state.settings.safeMode==true)
                local track=state.previewIdleTrack
                if track and idlePaused~=paused then
                    idlePaused=paused
                    track:AdjustSpeed(paused and 0 or 1)
                end
                if autoRotate and not previewDrag and visible then yaw = (yaw + dt * 0.55) % (math.pi * 2) updateCamera() end
            end)
        end)
        if desc then desc:Destroy() end
        if model and (not ok or state.stopped or epoch ~= previewEpoch) then model:Destroy() end
        if not ok and not state.stopped and epoch == previewEpoch then
            if not state.openEmbeddedPreview then modalTitle.Text = "Preview failed" end
            hint.Text = tostring(err):match("[^\n]+$") or "Unable to load avatar"
            if state.onPreviewError then state.onPreviewError(hint.Text) end
            warn("[Avatar Changer] Preview: " .. tostring(err))
        end
    end)
end
connect(previewButton.Activated, function() state.compareOriginal = false requestPreview() end)
connect(gui.Destroying, function()
    if not state.stopped then
        state.gui = nil
        state:Stop()
    end
end)


-- Separate function scopes keep Luau's 200-register limit independent of the engine.
-- Studio UI: reuse the existing engine controls and preview.
local function initStudio()
    local configPath = "sscr_studio_settings.json"
    local defaultsUI = {lang="en", theme="dark", accent="violet", compact=false,
        rotate=true, remember=true, respawn=true, debug=true, groundSnap=true, safeMode=false, shortcut="RightShift",
        width=460, height=610, x=40, y=80}
    local settings = table.clone(defaultsUI)
    local storedUI = env.SSCRStudioSettings
    if type(readfile) == "function" then
        local ok, value = pcall(function() return HttpService:JSONDecode(readfile(configPath)) end)
        if ok and type(value) == "table" then storedUI = value end
    end
    if type(storedUI) == "table" then
        for k,v in pairs(defaultsUI) do
            if type(storedUI[k]) == type(v) then settings[k] = storedUI[k] end
        end
    end
    if settings.lang ~= "fr" then settings.lang = "en" end
    if settings.theme ~= "light" then settings.theme = "dark" end
    local accents = {violet=Color3.fromRGB(120,86,232), blue=Color3.fromRGB(52,139,250),
        green=Color3.fromRGB(35,150,108), pink=Color3.fromRGB(201,82,150)}
    if not accents[settings.accent] then settings.accent="violet" end
    state.settings = settings
    local function saveUI()
        env.SSCRStudioSettings = settings
        if type(writefile) == "function" then
            local ok, err = pcall(function() writefile(configPath,HttpService:JSONEncode(settings)) end)
            if not ok then warn(LOG_PREFIX .. " settings save failed: " .. tostring(err)) end
        end
    end
    local function tr(en,fr) return settings.lang=="fr" and fr or en end
    local themed = {}
    local function paint(obj,role)
        themed[obj]=role
        return obj
    end
    local function palette()
        if settings.theme=="light" then
            return {bg=Color3.fromRGB(237,239,247), panel=Color3.fromRGB(255,255,255),
                control=Color3.fromRGB(219,225,238), text=Color3.fromRGB(32,38,53),
                muted=Color3.fromRGB(77,88,109), accent=accents[settings.accent]}
        end
        return {bg=Color3.fromRGB(17,19,27),panel=Color3.fromRGB(27,30,41),
            control=Color3.fromRGB(38,42,55),text=Color3.fromRGB(244,245,251),
            muted=Color3.fromRGB(172,179,199),accent=accents[settings.accent]}
    end
    local function recolor()
        local p=palette()
        for obj,role in pairs(themed) do
            if not obj.Parent then themed[obj]=nil
            elseif role=="text" then obj.TextColor3=p.text
            elseif role=="muted" then obj.TextColor3=p.muted
            else
                obj.BackgroundColor3=p[role]
                if obj:IsA("TextButton") or obj:IsA("TextBox") then
                    obj.TextColor3=role=="accent" and Color3.new(1,1,1) or p.text
                end
            end
        end
    end
    local function txt(parent,text,x,y,w,h,size,muted)
        return paint(create("TextLabel",{BackgroundTransparency=1,Position=UDim2.fromOffset(x,y),
            Size=UDim2.new(w, -x, 0,h),Text=text,Font=Enum.Font.Gotham,TextSize=size or 13,
            TextColor3=Color3.new(1,1,1),TextXAlignment=Enum.TextXAlignment.Left,
            TextTruncate=Enum.TextTruncate.AtEnd},parent),muted and "muted" or "text")
    end
    local function btn(parent,text,pos,size,accent)
        local b=button(text,0,0,100,parent)
        b.Position,b.Size=pos,size
        return paint(b,accent and "accent" or "control")
    end
    local function frame(parent,pos,size)
        return create("Frame",{Position=pos,Size=size,BackgroundTransparency=1},parent)
    end
    local function scroll(parent,pos,size)
        local v=create("ScrollingFrame",{Position=pos,Size=size,BackgroundTransparency=1,
            BorderSizePixel=0,ScrollBarThickness=4,CanvasSize=UDim2.new(),
            AutomaticCanvasSize=Enum.AutomaticSize.Y},parent)
        create("UIListLayout",{Padding=UDim.new(0,6),SortOrder=Enum.SortOrder.LayoutOrder},v)
        return v
    end
    local function clearRows(v)
        for _,c in ipairs(v:GetChildren()) do
            if c:IsA("GuiObject") then c:Destroy() end
        end
    end
    local function row(parent,text,callback)
        local b=btn(parent,text,UDim2.new(),UDim2.new(1,-6,0,36))
        b.Activated:Connect(callback)
        return b
    end
    local function viewportSize()
        return workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(800,650)
    end
    local function clampWindow()
        local v=viewportSize()
        local maxW,maxH=math.max(240,v.X-12),math.max(160,v.Y-65)
        local w=math.clamp(settings.width,math.min(320,maxW),maxW)
        local h=math.clamp(settings.height,math.min(440,maxH),maxH)
        settings.width,settings.height=w,h
        local x=math.clamp(settings.x,0,math.max(0,v.X-w))
        local y=math.clamp(settings.y,0,math.max(0,v.Y-h-36))
        settings.x,settings.y=x,y
        window.Position=UDim2.fromOffset(x,y)
        window.Size=UDim2.fromOffset(w,h)
    end
    if not settings.remember then
        settings.width,settings.height,settings.x,settings.y=460,610,40,80
    end
    paint(window,"bg")
    paint(title,"text")
    title.Text="SSCR Studio | " .. VERSION
    title.TextSize=15
    title.Size=UDim2.new(1,-92,0,42)
    paint(close,"control")
    local minimize=btn(window,"-",UDim2.new(1,-77,0,5),UDim2.fromOffset(32,32))
    local minimized=false
    local tabs=frame(window,UDim2.fromOffset(10,45),UDim2.new(1,-20,0,34))
    local pages=frame(window,UDim2.fromOffset(10,88),UDim2.new(1,-20,1,-127))
    local names={"Avatar","Editor","Library","Settings","Logs"}
    local page, tabButton = {}, {}
    local active="Avatar"
    for i,name in ipairs(names) do
        page[name]=frame(pages,UDim2.new(),UDim2.fromScale(1,1))
        page[name].Visible=i==1
        tabButton[name]=btn(tabs,name,UDim2.new((i-1)/#names,2,0,0),UDim2.new(1/#names,-4,1,0),i==1)
    end
    local footer=paint(status,"muted")
    footer.Position,footer.Size=UDim2.new(0,10,1,-37),UDim2.new(1,-42,0,33)
    footer.TextXAlignment=Enum.TextXAlignment.Left
    local progress=paint(create("Frame",{BorderSizePixel=0,Position=UDim2.new(0,10,1,-40),
        Size=UDim2.new(1,-20,0,3)},window),"control")
    local fill=paint(create("Frame",{BorderSizePixel=0,Size=UDim2.fromScale(0,1)},progress),"accent")
    local toast=paint(create("TextLabel",{Size=UDim2.new(1,-20,0,44),Position=UDim2.fromOffset(10,88),
        BackgroundColor3=Color3.fromRGB(38,42,55),BorderSizePixel=0,Visible=false,
        Text="",TextWrapped=true,Font=Enum.Font.GothamMedium,TextSize=12,ZIndex=30},window),"control")
    corner(toast)
    local toastRevision=0
    local function notify(message,failed)
        toastRevision=toastRevision+1
        local rev=toastRevision
        toast.Text=message
        toast.BackgroundColor3=failed and Color3.fromRGB(142,49,66) or palette().accent
        toast.TextColor3=Color3.new(1,1,1)
        toast.Visible=not minimized
        task.delay(3,function() if not state.stopped and rev==toastRevision then toast.Visible=false end end)
    end
    local resizeGrip=btn(window,"/",UDim2.new(1,-24,1,-22),UDim2.fromOffset(22,20))
    resizeGrip.Active=true
    local resizing,startSize,startPoint
    connect(resizeGrip.InputBegan,function(e)
        if e.UserInputType==Enum.UserInputType.MouseButton1 or e.UserInputType==Enum.UserInputType.Touch then
            resizing,startSize,startPoint=e,window.AbsoluteSize,e.Position
        end
    end)
    connect(UserInputService.InputChanged,function(e)
        if resizing and (e==resizing or (resizing.UserInputType==Enum.UserInputType.MouseButton1 and e.UserInputType==Enum.UserInputType.MouseMovement)) then
            local d=e.Position-startPoint
            settings.width,settings.height=startSize.X+d.X,startSize.Y+d.Y
            clampWindow()
        end
    end)
    connect(UserInputService.InputEnded,function(e)
        local changed = resizing==e
        if changed then resizing=nil end
        if e.UserInputType==Enum.UserInputType.MouseButton1 or e.UserInputType==Enum.UserInputType.Touch then
            if not minimized then
                changed = changed or settings.x~=window.Position.X.Offset or settings.y~=window.Position.Y.Offset
                if changed then
                    settings.x,settings.y=window.Position.X.Offset,window.Position.Y.Offset
                    clampWindow()
                    if settings.remember then saveUI() end
                end
            end
        end
    end)
    local function toggleMin()
        minimized=not minimized
        tabs.Visible,pages.Visible,footer.Visible,progress.Visible,resizeGrip.Visible=not minimized,not minimized,not minimized,not minimized,not minimized
        if minimized then toast.Visible=false window.Size=UDim2.fromOffset(settings.width,42) else clampWindow() end
        minimize.Text=minimized and "+" or "-"
    end
    connect(minimize.Activated,toggleMin)
    connect(UserInputService.InputBegan,function(e,processed)
        if not processed and not UserInputService:GetFocusedTextBox() and e.KeyCode.Name==settings.shortcut then
            toggleMin()
        end
    end)
    clampWindow()
    -- Permanent avatar viewport and controls.
    local a=page.Avatar
    local search=btn(a,"Search",UDim2.new(1,-86,0,0),UDim2.fromOffset(86,36),true)
    input.Parent=a
    input.Position,input.Size=UDim2.new(),UDim2.new(1,-94,0,36)
    paint(input,"control")
    local avatarPanel=paint(frame(a,UDim2.fromOffset(0,44),UDim2.new(1,0,1,-194)),"panel")
    avatarPanel.BackgroundTransparency=0
    corner(avatarPanel)
    viewport.Parent=avatarPanel
    viewport.Position,viewport.Size=UDim2.fromOffset(6,6),UDim2.new(1,-12,1,-52)
    viewport.Visible=true
    viewport.ZIndex=1
    paint(viewport,"bg")
    local fallbackImage=create("ImageLabel",{BackgroundTransparency=1,Size=UDim2.fromScale(1,1),
        ScaleType=Enum.ScaleType.Fit,Image="",Visible=false,ZIndex=3},viewport)
    state.previewFallback=function(userId,reason)
        fallbackImage.Image="rbxthumb://type=Avatar&id="..tostring(userId).."&w=420&h=420"
        fallbackImage.Visible=true
        hint.Text="2D fallback | "..tostring(reason)
        log("WARN","PREVIEW","Using public thumbnail",reason)
    end
    hint.Parent=avatarPanel
    hint.Position,hint.Size=UDim2.new(0,8,1,-40),UDim2.new(1,-16,0,16)
    hint.Visible,hint.ZIndex=true,2
    hint.Text="Search an avatar to preview"
    paint(hint,"muted")
    local controls=frame(avatarPanel,UDim2.new(0,6,1,-22),UDim2.new(1,-12,0,22))
    local zoomOut=btn(controls,"-",UDim2.new(0,0,0,0),UDim2.new(.2,-3,1,0))
    local zoomIn=btn(controls,"+",UDim2.new(.2,0,0,0),UDim2.new(.2,-3,1,0))
    local turn=btn(controls,"180",UDim2.new(.4,0,0,0),UDim2.new(.2,-3,1,0))
    local compare=btn(controls,"Before",UDim2.new(.6,0,0,0),UDim2.new(.4,0,1,0))
    connect(zoomOut.Activated,function() previewZoom=math.min(4,previewZoom*1.15) fitPreviewCamera() end)
    connect(zoomIn.Activated,function() previewZoom=math.max(.25,previewZoom/1.15) fitPreviewCamera() end)
    connect(turn.Activated,function() yaw=yaw+math.pi updateCamera() end)
    connect(compare.Activated,function()
        local query=input.Text:match("^%s*(.-)%s*$"):gsub("^@", "")
        -- No target yet: Before remains available; After requires a search.
        state.compareOriginal=query=="" or not state.compareOriginal
        compare.Text=state.compareOriginal and tr("After","Apres") or tr("Before","Avant")
        requestPreview()
    end)
    local details=txt(a,tr("No avatar selected","Aucun avatar"),0,0,1,24,14)
    details.Position=UDim2.new(0,0,1,-144)
    local info=txt(a,"",0,0,1,22,12,true)
    info.Position=UDim2.new(0,0,1,-120)
    local function place(b,x,y,w,accent)
        b.Parent=a
        b.Position,b.Size=UDim2.new(x,2,1,y),UDim2.new(w,-4,0,32)
        paint(b,accent and "accent" or "control")
    end
    place(applyButton,0,-94,.5,true)
    place(restoreButton,.5,-94,.5)
    place(saveButton,0,-58,1/3)
    place(copyButton,1/3,-58,1/3)
    place(idsButton,2/3,-58,1/3)
    place(animationButton,0,-22,.5)
    place(favoriteButton,.5,-22,.5)
    animationButton.Size=UDim2.new(.5,-4,0,20)
    favoriteButton.Size=UDim2.new(.5,-4,0,20)
    previewButton.Visible=false
    historyButton.Visible=false
    favoritesButton.Visible=false
    local assets=btn(a,"Assets",UDim2.new(1,-70,1,-144),UDim2.fromOffset(70,24))
    details.Size=UDim2.new(1,-76,0,24)
    connect(assets.Activated,function()
        if state.showAssets then state.showAssets() return end
        local snap,err,original=visibleAssetSnapshot()
        if not snap then setStatus(err or tr("Avatar unavailable.","Avatar indisponible."),true) return end
        local side=original and tr("Before","Avant") or tr("After","Apres")
        local entries=unpackValue(snap.Accessories or {})
        openModal(tr("Assets","Objets").." | "..side.." @"..snap.Username,false)
        log("INFO","ASSETS",side,"@"..snap.Username,"accessories="..#entries)
        if #entries==0 then
            local empty=rowButton(tr("No accessories","Aucun accessoire"),function() end)
            empty.Active=false
        end
        for _,entry in ipairs(entries) do
            local id=entry.AssetId
            local b=rowButton("       "..tostring(entry.AccessoryType).." | "..tostring(id),function()
                local clip=setclipboard or toclipboard
                if type(clip)=="function" then pcall(clip,tostring(id)) else showText("Asset ID",tostring(id)) end
            end)
            create("ImageLabel",{BackgroundTransparency=1,Position=UDim2.fromOffset(3,3),
                Size=UDim2.fromOffset(34,34),Image="rbxthumb://type=Asset&id="..tostring(id).."&w=150&h=150",ZIndex=23},b)
        end
    end)
    state.openEmbeddedPreview=function()
        clearPreview()
        fallbackImage.Visible=false
        fallbackImage.Image=""
        viewport.Visible=true
        hint.Text=tr("Loading avatar...","Chargement...")
        fill.Size=UDim2.fromScale(.35,1)
    end
    state.previewIsVisible=function() return active=="Avatar" and not minimized and not modal.Visible end
    state.onPreview=function(name,rig,desc)
        details.Text="@"..name
        info.Text=rig.Name.." | "..#desc:GetAccessories(true).." "..tr("accessories","accessoires")
        fill.Size=UDim2.fromScale(1,1)
        hint.Text=tr("Drag to rotate","Glisser pour tourner")
        setStatus(tr("Preview ready. Apply to wear.","Apercu pret. Applique pour porter."))
    end
    state.onPreviewError=function(message)
        fill.Size=UDim2.fromScale(0,1)
        log("WARN","PREVIEW",message)
        notify(message,true)
    end
    local function searchAvatar()
        state.draftSnapshot=nil
        state.compareOriginal=false
        compare.Text=tr("Before","Avant")
        requestPreview(true)
    end
    connect(search.Activated,searchAvatar)
    state.searchAvatar=searchAvatar
    state.onApplied=function(snapshot)
        details.Text="@"..snapshot.Username
        info.Text=snapshot.RigType.." | "..#snapshot.Accessories.." "..tr("accessories","accessoires")
        if active=="Avatar" then state.compareOriginal=false compare.Text=tr("Before","Avant") requestPreview() end
    end
    state.onRestored=function()
        state.compareOriginal=true
        compare.Text=tr("After","Apres")
        requestPreview()
    end
    state.onStatus=function(message,failed)
        local lower=message:lower()
        local loading=lower:find("loading",1,true) or lower:find("checking",1,true)
        local p=failed and 0 or loading and .25 or 1
        fill.Size=UDim2.fromScale(p,1)
        if not loading then notify(message,failed) end
    end
    -- Library page with filtering, sorting and lazy Roblox thumbnail URLs.
    local lib=page.Library
    local filter=paint(create("TextBox",{Position=UDim2.new(),Size=UDim2.new(1,-90,0,34),
        BackgroundColor3=Color3.new(),Text="",PlaceholderText="Search...",ClearTextOnFocus=false,
        Font=Enum.Font.Gotham,TextSize=14},lib),"control")
    corner(filter)
    local sort=btn(lib,"Recent",UDim2.new(1,-84,0,0),UDim2.fromOffset(84,34))
    local fav=btn(lib,"Favorites",UDim2.fromOffset(0,42),UDim2.new(.5,-4,0,32),true)
    local hist=btn(lib,"History",UDim2.new(.5,4,0,42),UDim2.new(.5,-4,0,32))
    local cards=scroll(lib,UDim2.fromOffset(0,82),UDim2.new(1,0,1,-82))
    local showingFavorites,alphabetical=true,false
    local function renderLibrary()
        clearRows(cards)
        paint(fav,showingFavorites and "accent" or "control")
        paint(hist,showingFavorites and "control" or "accent")
        local source=showingFavorites and library.favorites or library.history
        local entries=table.clone(source)
        if alphabetical then table.sort(entries,function(x,y) return x.Username:lower()<y.Username:lower() end) end
        local q=filter.Text:lower()
        for _,entry in ipairs(entries) do
            if q=="" or entry.Username:lower():find(q,1,true) or tostring(entry.UserId):find(q,1,true) then
                local b=row(cards,"          @"..entry.Username.."  |  "..entry.UserId,function()
                    input.Text=tostring(entry.UserId)
                    state.switchTab("Avatar")
                    searchAvatar()
                end)
                b.Size=UDim2.new(1,-6,0,48)
                create("ImageLabel",{BackgroundTransparency=1,Position=UDim2.fromOffset(4,4),
                    Size=UDim2.fromOffset(40,40),Image="rbxthumb://type=AvatarHeadShot&id="..entry.UserId.."&w=150&h=150"},b)
            end
        end
        if #entries==0 then row(cards,tr("No avatars","Aucun avatar"),function() end) end
        if #entries>0 then
            row(cards,tr("Manage / clear list","Gerer / vider la liste"),function() showLibrary(showingFavorites) end)
        end
        recolor()
    end
    connect(filter:GetPropertyChangedSignal("Text"),renderLibrary)
    connect(sort.Activated,function() alphabetical=not alphabetical sort.Text=alphabetical and "A-Z" or tr("Recent","Recents") renderLibrary() end)
    connect(fav.Activated,function() showingFavorites=true renderLibrary() end)
    connect(hist.Activated,function() showingFavorites=false renderLibrary() end)
    state.openLibrary=function(favorites) showingFavorites=favorites state.switchTab("Library") end
    -- Settings page.
    local settingsList=scroll(page.Settings,UDim2.new(),UDim2.fromScale(1,1))
    local function renderSettings()
        clearRows(settingsList)
        local function toggle(key,en,fr,callback)
            row(settingsList,tr(en,fr)..": "..(settings[key] and "ON" or "OFF"),function()
                settings[key]=not settings[key]
                if callback then callback() end
                saveUI()
                renderSettings()
            end)
        end
        row(settingsList,tr("Language","Langue")..": "..settings.lang:upper(),function()
            settings.lang=settings.lang=="en" and "fr" or "en"
            saveUI()
            state.localize()
            renderSettings()
        end)
        row(settingsList,tr("Theme","Theme")..": "..settings.theme,function()
            settings.theme=settings.theme=="dark" and "light" or "dark" saveUI() renderSettings()
        end)
        row(settingsList,tr("Accent color","Couleur accent")..": "..settings.accent,function()
            local order={"violet","blue","green","pink"}
            local i=table.find(order,settings.accent) or 1
            settings.accent=order[i%#order+1] saveUI() renderSettings()
        end)
        toggle("compact","Compact mode","Mode compact",function()
            settings.width=settings.compact and 350 or 460
            settings.height=settings.compact and 470 or 610
            clampWindow()
        end)
        toggle("rotate","Auto rotate","Rotation auto",function() autoRotate=settings.rotate end)
        toggle("remember","Remember window","Memoriser fenetre")
        toggle("respawn","Restore after respawn","Restaurer apres respawn")
        toggle("debug","Verbose motion logs","Logs mouvement")
        toggle("groundSnap","Ground alignment","Alignement au sol")
        row(settingsList,tr("Safe mode (no accessories or animations)","Mode sur (sans accessoires ni animations)")..": "..(settings.safeMode and "ON" or "OFF"),function()
            settings.safeMode=not settings.safeMode
            saveUI()
            if state.selectedSnapshot then task.spawn(loadAvatar,copySnapshot(state.selectedSnapshot)) end
            if state.compareOriginal or input.Text~="" then requestPreview() end
            renderSettings()
        end)
        row(settingsList,tr("Reset settings","Reinitialiser les reglages"),function()
            openModal(tr("Reset settings?","Reinitialiser les reglages ?"),false)
            rowButton(tr("Confirm reset","Confirmer"),function()
                local wasSafe=settings.safeMode
                for k,v in pairs(defaultsUI) do settings[k]=v end
                autoRotate=settings.rotate
                clampWindow()
                saveUI()
                state.localize()
                closeModal()
                renderSettings()
                if wasSafe and state.selectedSnapshot then task.spawn(loadAvatar,copySnapshot(state.selectedSnapshot)) end
                setStatus(tr("Settings reset.","Reglages reinitialises."))
            end)
            rowButton(tr("Cancel","Annuler"),closeModal)
        end)
        row(settingsList,tr("Performance monitor","Moniteur de performances"),function()
            if state.showPerformance then state.showPerformance() end
        end)
        row(settingsList,tr("Shortcut","Raccourci")..": "..settings.shortcut,function()
            local keys={"RightShift","RightControl","F8","F10"}
            settings.shortcut=keys[(table.find(keys,settings.shortcut) or 1)%#keys+1]
            saveUI() renderSettings()
        end)
        row(settingsList,tr("Check for updates","Verifier mises a jour"),function()
            setStatus(tr("Checking GitHub...","Verification GitHub..."))
            task.spawn(function()
                local ok,source=pcall(function()
                    return game:HttpGet("https://raw.githubusercontent.com/Jfdedit3/sscr/main/script.lua?t="..os.time())
                end)
                if state.stopped then return end
                local latest=ok and type(source)=="string" and source:match('local VERSION = "([%d%.]+)"')
                if not latest then setStatus(tr("Update check failed","Verification impossible"),true)
                elseif latest==VERSION then setStatus(tr("Up to date","A jour").." | "..VERSION)
                else setStatus(tr("GitHub version: ","Version GitHub : ")..latest.." | "..tr("Reload manually","Relance manuelle")) end
            end)
        end)
        recolor()
    end
    -- Bounded integrated console with severity filtering and exports.
    local lp=page.Logs
    local levels={"ALL","INFO","WARN","ERROR"}
    local selectedLevel="ALL"
    local filterBtns={}
    local logRows=scroll(lp,UDim2.fromOffset(0,42),UDim2.new(1,0,1,-84))
    local rendered=-1
    local function getLogText()
        local lines={}
        for _,entry in ipairs(logBuffer) do
            if selectedLevel=="ALL" or entry.level==selectedLevel then table.insert(lines,entry.text) end
        end
        return table.concat(lines,"\n")
    end
    local function renderLogs()
        clearRows(logRows)
        for _,entry in ipairs(logBuffer) do
            if selectedLevel=="ALL" or entry.level==selectedLevel then
                create("TextLabel",{BackgroundTransparency=1,Size=UDim2.new(1,-8,0,20),
                    AutomaticSize=Enum.AutomaticSize.Y,TextWrapped=true,Text=entry.text,
                    Font=Enum.Font.Code,TextSize=11,TextXAlignment=Enum.TextXAlignment.Left,
                    TextColor3=entry.level=="ERROR" and Color3.fromRGB(240,110,120)
                    or entry.level=="WARN" and Color3.fromRGB(218,169,72) or palette().text},logRows)
            end
        end
        rendered=logRevision
        task.defer(function()
            if logRows.Parent then logRows.CanvasPosition=Vector2.new(0,math.max(0,logRows.AbsoluteCanvasSize.Y-logRows.AbsoluteWindowSize.Y)) end
        end)
    end
    for i,level in ipairs(levels) do
        local b=btn(lp,level,UDim2.new((i-1)/4,2,0,0),UDim2.new(1/4,-4,0,34),i==1)
        filterBtns[level]=b
        connect(b.Activated,function()
            selectedLevel=level
            for name,obj in pairs(filterBtns) do paint(obj,name==level and "accent" or "control") end
            recolor() renderLogs()
        end)
    end
    local copyLog=btn(lp,"Copy",UDim2.new(0,0,1,-34),UDim2.new(1/3,-4,0,34))
    local saveLog=btn(lp,"Save TXT",UDim2.new(1/3,2,1,-34),UDim2.new(1/3,-4,0,34))
    local clearLog=btn(lp,"Clear",UDim2.new(2/3,2,1,-34),UDim2.new(1/3,-4,0,34))
    connect(copyLog.Activated,function()
        local clip=setclipboard or toclipboard
        if type(clip)=="function" then local ok=pcall(clip,getLogText()) if ok then return end end
        showText("Logs",getLogText())
    end)
    connect(saveLog.Activated,function()
        local name="SSCR_"..VERSION.."_"..os.time()..".txt"
        if type(writefile)=="function" then
            local ok=pcall(writefile,name,getLogText())
            if ok then setStatus("Saved: "..name) return end
        end
        showText("Logs",getLogText())
    end)
    connect(clearLog.Activated,function() table.clear(logBuffer) logRevision=logRevision+1 renderLogs() end)
    local timer=0
    connect(RunService.Heartbeat,function(dt)
        if active~="Logs" or minimized then return end
        timer=timer+dt
        if timer>.5 then timer=0 if rendered~=logRevision then renderLogs() end end
    end)

    -- Independent function register frame; a plain do/end block shares
    -- registers with the surrounding Studio initialization function.
    local function initEditor()
        local editor=scroll(page.Editor,UDim2.new(),UDim2.fromScale(1,1))
        local undo,redo,presets={},{},{}
        local presetPath="sscr_outfit_presets.json"
        local marketplace=game:GetService("MarketplaceService")
        local stats=game:GetService("Stats")
        local metadata={}
        local function validated(snap)
            assert(type(snap)=="table" and snap.Version==1,"Invalid snapshot version")
            assert(type(snap.Username)=="string" and #snap.Username<=64,"Invalid username")
            assert(type(snap.UserId)=="number" and snap.UserId>=1 and snap.UserId%1==0,"Invalid UserId")
            assert(snap.RigType=="R6" or snap.RigType=="R15","Invalid rig")
            assert(type(snap.Properties)=="table" and type(snap.Accessories)=="table" and #snap.Accessories<=100,"Invalid outfit")
            assert(type(snap.Children or {})=="table" and #(snap.Children or {})<=150,"Invalid children")
            for k in pairs(snap.Properties) do assert(table.find(properties,k),"Invalid property: "..tostring(k)) end
            for _,child in ipairs(snap.Children or {}) do
                assert(type(child)=="table" and type(child.Properties)=="table","Invalid child")
                local allowed=childProperties[child.ClassName]
                assert(allowed,"Invalid child class")
                for k in pairs(child.Properties) do assert(table.find(allowed,k),"Invalid child property: "..tostring(k)) end
            end
            for _,a in ipairs(unpackValue(snap.Accessories)) do
                assert(type(a)=="table" and type(a.AssetId)=="number" and a.AssetId>0 and a.AssetId%1==0,"Invalid accessory ID")
                assert(typeof(a.AccessoryType)=="EnumItem" and a.AccessoryType.EnumType==Enum.AccessoryType,"Invalid accessory type")
            end
            local d=restoreDescription(snap)
            local ok,result=pcall(capture,d,snap.Username,snap.UserId,Enum.HumanoidRigType[snap.RigType])
            d:Destroy()
            assert(ok,result)
            return result
        end
        local saved=env.SSCRPresets
        if type(readfile)=="function" then
            local ok,data=pcall(function()
                local raw=readfile(presetPath) assert(#raw<=2000000,"Presets too large")
                return HttpService:JSONDecode(raw)
            end)
            if ok then saved=data end
        end
        if type(saved)=="table" then
            for _,p in ipairs(saved) do
                if #presets>=30 then break end
                if type(p)=="table" and type(p.name)=="string" and type(p.snapshot)=="table" then table.insert(presets,p) end
            end
        end
        local function persist()
            env.SSCRPresets=presets
            if type(writefile)=="function" then
                local ok=pcall(function() writefile(presetPath,HttpService:JSONEncode(presets)) end)
                if not ok then setStatus("Presets saved in memory only.",true) end
            end
        end
        local function field(parent,placeholder,value,multiline)
            local b=paint(create("TextBox",{Size=UDim2.new(1,-8,0,multiline and 150 or 38),
                BackgroundColor3=palette().control,BorderSizePixel=0,Text=tostring(value or ""),
                PlaceholderText=placeholder,ClearTextOnFocus=false,MultiLine=multiline or false,
                TextWrapped=multiline or false,Font=Enum.Font.Gotham,TextSize=13,
                TextColor3=palette().text,ZIndex=23},parent),"control")
            corner(b) return b
        end
        local function guard(fn)
            return function()
                local ok,err=pcall(fn)
                if not ok then setStatus(tostring(err),true) end
            end
        end
        local function clipText(label,value)
            local clip=setclipboard or toclipboard
            if type(clip)=="function" and pcall(clip,value) then setStatus("Copied: "..label)
            else closeModal() showText(label,value) end
        end
        local function original()
            local h=player.Character and player.Character:FindFirstChildOfClass("Humanoid")
            assert(h,"Character unavailable")
            local d=h:GetAppliedDescription()
            local ok,snap=pcall(capture,d,player.Name,player.UserId,h.RigType)
            d:Destroy() assert(ok,snap)
            return snap
        end
        local function draft() return state.draftSnapshot or inspectedSnapshot() or original() end
        local function push(stack,snap)
            table.insert(stack,copySnapshot(snap))
            while #stack>30 do table.remove(stack,1) end
        end
        local function setDraft(snap,record)
            if record then
                local ok,old=pcall(draft)
                if ok then push(undo,old) end
                table.clear(redo)
            end
            state.draftSnapshot=copySnapshot(snap)
            input.Text=snap.Username
            updateFavoriteButton()
            state.compareOriginal=false
            compare.Text=tr("Before","Avant")
            log("INFO","EDITOR","Draft @"..snap.Username,"accessories="..#snap.Accessories)
        end
        local function previewDraft()
            closeModal()
            state.switchTab("Avatar")
            state.compareOriginal=false
            compare.Text=tr("Before","Avant")
            requestPreview()
        end
        local function edit(change,source)
            local desc
            local ok,err=pcall(function()
                local old=source or draft()
                desc=restoreDescription(old)
                change(desc,old)
                local new=capture(desc,old.Username,old.UserId,Enum.HumanoidRigType[old.RigType])
                setDraft(new,true)
            end)
            if desc then desc:Destroy() end
            if not ok then setStatus("Edit failed: "..tostring(err),true) return false end
            setStatus("Draft updated.")
            return true
        end
        local function entries(snap)
            local out={}
            for _,a in ipairs(unpackValue(snap.Accessories or {})) do
                local kind=typeof(a.AccessoryType)=="EnumItem" and a.AccessoryType.Name or tostring(a.AccessoryType)
                local cat=kind=="Hair" and "Hair" or kind=="Face" and "Face" or a.IsLayered and "Clothing" or "Accessories"
                table.insert(out,{id=a.AssetId,kind=kind,cat=cat})
            end
            for _,k in ipairs({"Shirt","Pants","GraphicTShirt","Head","Torso","LeftArm","RightArm","LeftLeg","RightLeg","Face","IdleAnimation","WalkAnimation","RunAnimation","JumpAnimation","FallAnimation","ClimbAnimation","SwimAnimation","MoodAnimation"}) do
                local id=snap.Properties[k]
                if type(id)=="number" and id>0 then
                    local cat=k:find("Animation") and "Animations" or (k=="Shirt" or k=="Pants" or k=="GraphicTShirt") and "Clothing" or k=="Face" and "Face" or "Body"
                    table.insert(out,{id=id,kind=k,cat=cat,property=k})
                end
            end
            return out
        end
        local function assetName(id)
            if metadata[id] then return metadata[id] end
            local ok,info=pcall(function() return marketplace:GetProductInfoAsync(id,Enum.InfoType.Asset) end)
            if ok and type(info)=="table" and type(info.Name)=="string" then
                local count=0 for _ in pairs(metadata) do count=count+1 end
                if count>=250 then table.clear(metadata) end
                metadata[id]=info.Name return info.Name
            end
            return tostring(id)
        end
        local function assetDiff(left,right)
            local old,new={},{}
            for _,e in ipairs(entries(left)) do old[e.kind..":"..e.id]=e end
            for _,e in ipairs(entries(right)) do new[e.kind..":"..e.id]=e end
            openModal("Asset comparison | Before / After",false)
            local count=0
            local function item(e,prefix)
                count=count+1
                local b=rowButton("       "..prefix.." | "..e.kind.." | "..(metadata[e.id] or tostring(e.id)),function()
                    clipText("Asset ID",tostring(e.id))
                end)
                create("ImageLabel",{BackgroundTransparency=1,Position=UDim2.fromOffset(3,3),Size=UDim2.fromOffset(34,34),
                    Image="rbxthumb://type=Asset&id="..e.id.."&w=150&h=150",ZIndex=23},b)
            end
            for k,e in pairs(old) do if not new[k] then item(e,"Before only") end end
            for k,e in pairs(new) do if not old[k] then item(e,"After only") end end
            for k,e in pairs(new) do if old[k] then item(e,"Common") end end
            if count==0 then rowButton("No assets to compare",function() end) end
            rowButton("Back to assets",function() state.showAssets() end)
        end
        function state.showAssets()
            local snap,err,isOriginal=visibleAssetSnapshot()
            if not snap then setStatus(err or "Avatar unavailable",true) return end
            local items=entries(snap)
            local category,query="All",""
            local function renderAssets()
                openModal("Assets | "..(isOriginal and "Before" or "After").." @"..snap.Username,false)
                local searchField=field(list,"Name / ID / type",query)
                local function filterAssets() query=searchField.Text:lower() renderAssets() end
                searchField.FocusLost:Connect(function(enter) if enter then filterAssets() end end)
                rowButton("Category: "..category,function()
                    local cats={"All","Hair","Face","Clothing","Accessories","Body","Animations"}
                    category=cats[(table.find(cats,category) or 1)%#cats+1] filterAssets()
                end)
                rowButton("Filter / search",filterAssets)
                rowButton("Copy all IDs",function()
                    local ids={} for _,e in ipairs(items) do table.insert(ids,tostring(e.id)) end
                    clipText("Asset IDs",table.concat(ids,","))
                end)
                rowButton("Export outfit JSON",function() clipText("Outfit JSON",HttpService:JSONEncode(snap)) end)
                rowButton("Edit this outfit",function() setDraft(snap,true) closeModal() state.switchTab("Editor") end)
                rowButton("Compare assets (Before / After)",guard(function()
                    local target=inspectedSnapshot()
                    assert(target,"Search an avatar first")
                    assetDiff(original(),target)
                end))
                local pending={}
                for _,entry in ipairs(items) do
                    local name=metadata[entry.id] or tostring(entry.id)
                    local function matches(nameText)
                        return query=="" or (nameText.." "..entry.kind.." "..entry.id):lower():find(query,1,true)~=nil
                    end
                    if (category=="All" or category==entry.cat) and (matches(name) or not metadata[entry.id]) then
                        local b=rowButton("        "..name.." | "..entry.kind.." | "..entry.id,guard(function()
                            openModal(entry.kind.." | "..entry.id,false)
                            create("ImageLabel",{BackgroundTransparency=1,Size=UDim2.new(1,-8,0,130),
                                ScaleType=Enum.ScaleType.Fit,Image="rbxthumb://type=Asset&id="..entry.id.."&w=420&h=420",ZIndex=23},list)
                            rowButton(metadata[entry.id] or tostring(entry.id),function() end)
                            rowButton("Copy ID",function() clipText("Asset ID",tostring(entry.id)) end)
                            rowButton("Copy catalog link",function() clipText("Catalog URL","https://www.roblox.com/catalog/"..entry.id) end)
                            rowButton("Remove from local draft",function()
                                if edit(function(desc)
                                    if entry.property then desc[entry.property]=0
                                    else
                                        local a=desc:GetAccessories(true)
                                        for i=#a,1,-1 do if a[i].AssetId==entry.id then table.remove(a,i) end end
                                        desc:SetAccessories(a,true)
                                        for _,c in ipairs(desc:GetChildren()) do
                                            if c:IsA("AccessoryDescription") and c.AssetId==entry.id then c:Destroy() end
                                        end
                                    end
                                end,snap) then previewDraft() end
                            end)
                            rowButton("Back",renderAssets)
                        end))
                        create("ImageLabel",{BackgroundTransparency=1,Position=UDim2.fromOffset(3,3),Size=UDim2.fromOffset(34,34),
                            Image="rbxthumb://type=Asset&id="..entry.id.."&w=150&h=150",ZIndex=23},b)
                        table.insert(pending,{entry=entry,button=b,matches=matches})
                        b.Visible=matches(name) or query==""
                    end
                end
                if #pending==0 then rowButton("No matching assets",function() end) end
                task.spawn(function()
                    for _,p in ipairs(pending) do
                        if state.stopped or not p.button.Parent or not modal.Visible then break end
                        local name=assetName(p.entry.id)
                        if p.button.Parent then
                            p.button.Text="        "..name.." | "..p.entry.kind.." | "..p.entry.id
                            p.button.Visible=p.matches(name)
                        end
                        task.wait(.04)
                    end
                end)
            end
            renderAssets()
        end
        local function addAccessory()
            openModal("Add accessory by asset ID",false)
            local id=field(list,"Asset ID","")
            local choices={"Hat","Hair","Face","Neck","Shoulder","Front","Back","Waist","TShirt","Shirt","Pants","Jacket","Sweater","Shorts","LeftShoe","RightShoe","DressSkirt"}
            local i=1
            local kindButton
            kindButton=rowButton("Type: "..choices[i],function() i=i%#choices+1 kindButton.Text="Type: "..choices[i] end)
            rowButton("Add to draft",guard(function()
                local n=tonumber(id.Text) assert(n and n>0 and n%1==0,"Invalid asset ID")
                local kind=Enum.AccessoryType[choices[i]] assert(kind,"Unsupported accessory type")
                if edit(function(desc)
                    local a=desc:GetAccessories(true)
                    for _,e in ipairs(a) do assert(e.AssetId~=n,"Already present") end
                    local item={AssetId=n,AccessoryType=kind,IsLayered=i>=9}
                    if item.IsLayered then item.Order=#a+1 item.Puffiness=0 end
                    table.insert(a,item) desc:SetAccessories(a,true)
                end) then previewDraft() end
            end))
        end
        -- Numeric fields retain their last valid value and accept French decimals.
        local function numberValue(text)
            local n=tonumber((tostring(text):gsub(",", ".")):match("^%s*(.-)%s*$"))
            if n and n==n and math.abs(n)<math.huge then return n end
        end
        local function scaleControl(key,initial,low,high)
            local p=palette()
            local holder=create("Frame",{Size=UDim2.new(1,-8,0,66),
                BackgroundTransparency=1,ZIndex=23},list)
            local label=paint(create("TextLabel",{Position=UDim2.fromOffset(4,0),
                Size=UDim2.new(1,-100,0,28),BackgroundTransparency=1,
                Text=key.." ("..low.." - "..high..")",TextXAlignment=Enum.TextXAlignment.Left,
                Font=Enum.Font.Gotham,TextSize=12,ZIndex=24},holder),"text")
            local box=field(holder,"Value","")
            box.Position=UDim2.new(1,-86,0,0)
            box.Size=UDim2.fromOffset(82,28)
            box.ZIndex=24
            local bar=paint(create("Frame",{Position=UDim2.fromOffset(8,42),
                Size=UDim2.new(1,-16,0,12),BorderSizePixel=0,Active=true,ZIndex=24},holder),"control")
            corner(bar)
            local fillBar=paint(create("Frame",{Size=UDim2.fromScale(0,1),
                BorderSizePixel=0,ZIndex=25},bar),"accent")
            corner(fillBar)
            local thumb=paint(create("Frame",{AnchorPoint=Vector2.new(.5,.5),
                Position=UDim2.fromScale(0,.5),Size=UDim2.fromOffset(16,16),
                BorderSizePixel=0,ZIndex=26},bar),"accent")
            corner(thumb)
            local value=math.clamp(numberValue(initial) or low,low,high)
            local function setValue(n)
                value=math.clamp(math.floor(n*100+.5)/100,low,high)
                box.Text=string.format("%.2f",value)
                local ratio=(value-low)/(high-low)
                fillBar.Size=UDim2.fromScale(ratio,1)
                thumb.Position=UDim2.fromScale(ratio,.5)
            end
            local function commitText()
                local parsed=numberValue(box.Text)
                if parsed then
                    if parsed<low or parsed>high then
                        log("INFO","EDITOR","Scale clamped",key,parsed,math.clamp(parsed,low,high))
                    end
                    setValue(parsed)
                else
                    log("INFO","EDITOR","Invalid or empty scale retained",key,value)
                    setValue(value)
                end
                return value
            end
            box.FocusLost:Connect(commitText)
            local changed,ended
            local function stopDrag()
                if changed then changed:Disconnect() changed=nil end
                if ended then ended:Disconnect() ended=nil end
            end
            local function fromX(x)
                if bar.AbsoluteSize.X>0 then
                    setValue(low+(high-low)*math.clamp((x-bar.AbsolutePosition.X)/bar.AbsoluteSize.X,0,1))
                end
            end
            bar.InputBegan:Connect(function(e)
                if e.UserInputType~=Enum.UserInputType.MouseButton1 and e.UserInputType~=Enum.UserInputType.Touch then return end
                stopDrag()
                fromX(e.Position.X)
                changed=UserInputService.InputChanged:Connect(function(nextInput)
                    if nextInput==e or (e.UserInputType==Enum.UserInputType.MouseButton1 and nextInput.UserInputType==Enum.UserInputType.MouseMovement) then
                        fromX(nextInput.Position.X)
                    end
                end)
                ended=UserInputService.InputEnded:Connect(function(nextInput)
                    if nextInput==e or (e.UserInputType==Enum.UserInputType.MouseButton1 and nextInput.UserInputType==Enum.UserInputType.MouseButton1) then stopDrag() end
                end)
            end)
            holder.Destroying:Connect(stopDrag)
            setValue(value)
            return {get=commitText,set=setValue}
        end
        local function propertiesEditor(body)
            local snap=draft()
            if body and snap.RigType~="R15" then setStatus("Body scales require R15.",true) return end
            openModal(body and "Body editor (R15)" or "Classic clothing",false)
            local keys=body and {"HeightScale","WidthScale","DepthScale","HeadScale","BodyTypeScale","ProportionScale"} or {"Shirt","Pants","GraphicTShirt"}
            local fields={}
            for _,k in ipairs(keys) do
                if body then
                    local unit=k=="BodyTypeScale" or k=="ProportionScale"
                    fields[k]=scaleControl(k,snap.Properties[k] or (unit and 0 or 1),unit and 0 or .5,unit and 1 or 2)
                else
                    rowButton(k,function() end)
                    fields[k]=field(list,k,snap.Properties[k] or 0)
                end
            end
            if body then
                rowButton("Reset proportions",function()
                    for k,f in pairs(fields) do f.set((k=="BodyTypeScale" or k=="ProportionScale") and 0 or 1) end
                end)
            end
            rowButton(body and "Save proportions" or "Save clothing (0 = remove)",guard(function()
                local values={}
                for k,f in pairs(fields) do
                    local n=body and f.get() or numberValue(f.Text)
                    if not n or (not body and (n<0 or n%1~=0)) then
                        setStatus("Enter a valid asset ID for "..k..".",true)
                        return
                    end
                    values[k]=n
                end
                if edit(function(desc)
                    for k,n in pairs(values) do
                        desc[k]=n
                        log("INFO","EDITOR","Property",k,n)
                    end
                end) then previewDraft() end
            end))
            recolor()
        end
        local function presetsUI()
            openModal("Outfit presets",false)
            local name=field(list,"Preset name (optional)","")
            rowButton("Save current draft",guard(function()
                local snapshot=draft()
                local titleText=name.Text:match("^%s*(.-)%s*$")
                if titleText=="" then
                    local used={}
                    for _,p in ipairs(presets) do used[p.name]=true end
                    local index=1
                    local base=snapshot.Username:sub(1,40)
                    repeat
                        titleText=base.." - Outfit "..index
                        index=index+1
                    until not used[titleText]
                end
                if #titleText>60 then setStatus("Preset name must be at most 60 bytes.",true) return end
                for i=#presets,1,-1 do if presets[i].name==titleText then table.remove(presets,i) end end
                table.insert(presets,1,{name=titleText,snapshot=copySnapshot(snapshot)})
                log("INFO","PRESET","Saved",titleText)
                while #presets>30 do table.remove(presets) end
                persist() presetsUI()
                setStatus("Preset saved: "..titleText)
            end))
            for i,p in ipairs(presets) do
                rowButton(p.name.." | @"..tostring(p.snapshot.Username),guard(function()
                    openModal(p.name,false)
                    rowButton("Load as draft",guard(function() setDraft(validated(p.snapshot),true) previewDraft() end))
                    rowButton("Delete preset",function() table.remove(presets,i) persist() presetsUI() end)
                    rowButton("Back",presetsUI)
                end))
            end
        end
        local function importJSON()
            openModal("Import outfit JSON",false)
            local box=field(list,"Paste SSCR snapshot JSON","",true)
            rowButton("Import into draft",guard(function()
                assert(#box.Text>0 and #box.Text<=500000,"Invalid JSON size")
                setDraft(validated(HttpService:JSONDecode(box.Text)),true)
                previewDraft()
            end))
        end
        -- Additional isolated viewports, cancelled and destroyed on dialog close.
        local extraEpoch=0
        local extraFrame,extraConnection
        local extraCleanup={}
        local modalLimit=modal:FindFirstChildOfClass("UISizeConstraint")
        local originalModalSize=modal.Size
        local originalModalMax=modalLimit and modalLimit.MaxSize
        state.clearExtraPreview=function()
            extraEpoch=extraEpoch+1
            if extraConnection then extraConnection:Disconnect() extraConnection=nil end
            for _,connection in ipairs(extraCleanup) do connection:Disconnect() end
            table.clear(extraCleanup)
            if extraFrame then extraFrame:Destroy() extraFrame=nil end
            modal.Size=originalModalSize
            if modalLimit and originalModalMax then modalLimit.MaxSize=originalModalMax end
        end
        local function extraView(parent,pos,size,snap,mode,epoch,controls,index,onPlaying)
            local vp=create("ViewportFrame",{Position=pos,Size=size,BackgroundColor3=palette().bg,
                Ambient=Color3.fromRGB(205,205,215),LightColor=Color3.new(1,1,1),
                LightDirection=Vector3.new(-1,-.65,-1),Active=true,BorderSizePixel=0,ZIndex=24},parent)
            corner(vp)
            local w=create("WorldModel",{},vp)
            local c=create("Camera",{FieldOfView=35},vp)
            vp.CurrentCamera=c
            local message=create("TextLabel",{BackgroundTransparency=1,Size=UDim2.fromScale(1,1),
                Text="Loading...",TextWrapped=true,TextColor3=palette().text,ZIndex=25},vp)
            task.spawn(function()
                local desc,model
                local ok,err=pcall(function()
                    desc=restoreDescription(snap) safeDescription(desc)
                    model=Players:CreateHumanoidModelFromDescriptionAsync(desc,Enum.HumanoidRigType[snap.RigType])
                    if epoch~=extraEpoch or state.stopped then return end
                    local clips=mode and resolvePreviewClips(model,desc,Enum.HumanoidRigType[snap.RigType],snap,snap.Username,mode)
                    local assembled,reason=assemblePreview(model) assert(assembled,reason)
                    model.Parent=w
                    local root=model:FindFirstChild("HumanoidRootPart")
                    local lo,hi
                    for _,part in ipairs(model:GetChildren()) do
                        if part:IsA("BasePart") and part~=root and part.Transparency<1 then
                            local r,u,l,h=part.CFrame.RightVector,part.CFrame.UpVector,part.CFrame.LookVector,part.Size*.5
                            local e=Vector3.new(math.abs(r.X)*h.X+math.abs(u.X)*h.Y+math.abs(l.X)*h.Z,
                                math.abs(r.Y)*h.X+math.abs(u.Y)*h.Y+math.abs(l.Y)*h.Z,
                                math.abs(r.Z)*h.X+math.abs(u.Z)*h.Y+math.abs(l.Z)*h.Z)
                            local a,b=part.Position-e,part.Position+e
                            lo=lo and Vector3.new(math.min(lo.X,a.X),math.min(lo.Y,a.Y),math.min(lo.Z,a.Z)) or a
                            hi=hi and Vector3.new(math.max(hi.X,b.X),math.max(hi.Y,b.Y),math.max(hi.Z,b.Z)) or b
                        end
                    end
                    local center=lo and (lo+hi)*.5 or root.Position
                    local bounds=lo and hi-lo or Vector3.new(4,6,3)
                    local function fit()
                        if not vp.Parent then return end
                        local aspect=math.max(.25,vp.AbsoluteSize.X/math.max(1,vp.AbsoluteSize.Y))
                        local v=math.rad(c.FieldOfView/2)
                        local yaw=controls and controls.angles[index] or 0
                        local zoom=controls and controls.zoom or 1
                        local horizontal=math.abs(math.cos(yaw))*bounds.X+math.abs(math.sin(yaw))*bounds.Z
                        local depth=math.abs(math.sin(yaw))*bounds.X+math.abs(math.cos(yaw))*bounds.Z
                        local distance=(math.max(bounds.Y/(2*math.tan(v)),horizontal/(2*math.tan(v)*aspect))*1.12+depth*.5)/zoom
                        distance=math.max(depth*.5+.5,distance)
                        c.CFrame=CFrame.lookAt(center+Vector3.new(math.sin(yaw)*distance,0,-math.cos(yaw)*distance),center)
                    end
                    if controls then controls.fits[index]=fit end
                    fit()
                    vp:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
                    if mode then
                        local badge=create("TextLabel",{Position=UDim2.new(0,3,1,-32),Size=UDim2.new(1,-6,0,29),
                            BackgroundColor3=palette().panel,BackgroundTransparency=.15,
                            TextColor3=palette().text,TextSize=12,TextWrapped=true,ZIndex=26},vp)
                        playViewportAnimation(model,Enum.HumanoidRigType[snap.RigType],mode,clips,function()
                            return not state.stopped and epoch==extraEpoch and model.Parent==w and vp.Parent~=nil
                        end,function(status,playing)
                            if epoch==extraEpoch and badge.Parent then
                                badge.Text=status
                            end
                        end,function(track,id,source)
                            if onPlaying and epoch==extraEpoch then onPlaying(id,source) end
                        end)
                    end
                    message.Visible=false
                end)
                if desc then desc:Destroy() end
                if model and (not ok or epoch~=extraEpoch or state.stopped) then model:Destroy() end
                if not ok and epoch==extraEpoch and vp.Parent then message.Text=tostring(err) message.Visible=true log("WARN","EDITOR_PREVIEW",err) end
            end)
            return vp
        end
        local comparisonModes={"idle","walk","run","jump","fall","climb","swim","swimidle","sit","mood","staticface"}
        local scaleKeys={"HeightScale","WidthScale","DepthScale","HeadScale","BodyTypeScale","ProportionScale"}
        local compareCategories={"Accessories","Clothing","Body parts"}
        local compareAnimationProperties=table.clone(animationProperties)
        compareAnimationProperties.mood="MoodAnimation"
        compareAnimationProperties.staticface="StaticFacialAnimation"
        local function numericId(value)
            local id=tonumber(tostring(value or ""):match("%d+"))
            return id and id>0 and id or nil
        end
        local function animationRecord(snap,mode)
            local p=compareAnimationProperties[mode]
            local catalog=p and numericId(snap.Properties[p]) or nil
            local clip=snap.AnimationIds and numericId(snap.AnimationIds[mode]) or nil
            local standard=defaults[snap.RigType] and numericId(defaults[snap.RigType][mode])
            return {catalogId=catalog,clipId=clip,standardClipId=not catalog and not clip and standard or nil}
        end
        local function animationValue(snap,mode)
            local a=animationRecord(snap,mode)
            if a.clipId then return tostring(a.clipId).." (clip)" end
            if a.catalogId then return tostring(a.catalogId).." (catalog)" end
            return a.standardClipId and tostring(a.standardClipId).." (standard)" or "-"
        end
        local function sameAnimation(a,b)
            -- Unresolved clip IDs are not proof of a different animation.
            if a.catalogId~=b.catalogId then return false end
            if a.clipId and b.clipId then return a.clipId==b.clipId end
            if not a.catalogId and not b.catalogId then
                return (a.clipId or a.standardClipId)==(b.clipId or b.standardClipId)
            end
            return true
        end
        local function animationLine(a)
            return "catalog: "..tostring(a.catalogId or "-").." | clip: "..tostring(a.clipId or "-")
                ..(a.standardClipId and " | standard: "..a.standardClipId or "")
        end
        local function rounded(v)
            local n=tonumber(v)
            return n and math.round(n*100)/100 or nil
        end
        local function scaleText(v)
            local n=rounded(v)
            return n and string.format("%.2f",n) or "-"
        end
        local function appearanceEntries(snap)
            local out={}
            for _,e in ipairs(entries(snap)) do
                if e.cat~="Animations" then
                    e.group=e.property and (e.cat=="Clothing" and "Clothing" or "Body parts")
                        or (e.cat=="Clothing" and "Clothing" or "Accessories")
                    e.key=e.kind..":"..tostring(e.id)
                    table.insert(out,e)
                end
            end
            return out
        end
        local function diffData(left,right)
            local old,new,rows={},{},{}
            local added,removed,common=0,0,0
            for _,e in ipairs(appearanceEntries(left)) do old[e.key]=e end
            for _,e in ipairs(appearanceEntries(right)) do new[e.key]=e end
            for key,e in pairs(old) do
                if new[key] then common=common+1 table.insert(rows,{e=e,status="Common"})
                else removed=removed+1 table.insert(rows,{e=e,status="Before only"}) end
            end
            for key,e in pairs(new) do
                if not old[key] then added=added+1 table.insert(rows,{e=e,status="After only"}) end
            end
            table.sort(rows,function(x,y)
                if x.e.group~=y.e.group then return x.e.group<y.e.group end
                if x.status~=y.status then
                    local rank={["Before only"]=1,["After only"]=2,Common=3}
                    return rank[x.status]<rank[y.status]
                end
                if x.e.kind~=y.e.kind then return x.e.kind<y.e.kind end
                return x.e.id<y.e.id
            end)
            local animChanges,bodyChanges=0,0
            for _,m in ipairs(comparisonModes) do if not sameAnimation(animationRecord(left,m),animationRecord(right,m)) then animChanges=animChanges+1 end end
            for _,k in ipairs(scaleKeys) do
                if rounded(left.Properties[k])~=rounded(right.Properties[k]) then bodyChanges=bodyChanges+1 end
            end
            return rows,added,removed,common,animChanges,bodyChanges
        end
        local function reportName(id)
            if not id then return nil end
            local name=assetName(id)
            return name~=tostring(id) and name or nil
        end
        local function namedAsset(e)
            return {id=e.id,kind=e.kind,category=e.group,property=e.property,name=reportName(e.id)}
        end
        local function namedAnimation(snap,mode)
            local r=animationRecord(snap,mode)
            r.catalogName=reportName(r.catalogId)
            r.clipName=reportName(r.clipId)
            r.standardClipName=reportName(r.standardClipId)
            return r
        end
        local function namedAnimationLine(r)
            return "catalog: "..tostring(r.catalogId or "-")..(r.catalogName and " ("..r.catalogName..")" or "")
                .." | clip: "..tostring(r.clipId or "-")..(r.clipName and " ("..r.clipName..")" or "")
                ..(r.standardClipId and " | standard: "..r.standardClipId or "")
        end
        local function makeDiffReport(left,right)
            local rows,added,removed,common,animChanges,bodyChanges=diffData(left,right)
            local report={schema="SSCR.diff.v1",before=copySnapshot(left),after=copySnapshot(right),
                summary={added=added,removed=removed,common=common,animationChanges=animChanges,proportionChanges=bodyChanges},
                assets={Accessories={},Clothing={},["Body parts"]={}},animations={},proportions={}}
            for _,r in ipairs(rows) do
                local e=namedAsset(r.e)
                e.status=r.status
                table.insert(report.assets[e.category],e)
            end
            for _,m in ipairs(comparisonModes) do
                local x,y=namedAnimation(left,m),namedAnimation(right,m)
                table.insert(report.animations,{mode=m,before=x,after=y,changed=not sameAnimation(x,y)})
            end
            for _,k in ipairs(scaleKeys) do
                local x,y=rounded(left.Properties[k]),rounded(right.Properties[k])
                table.insert(report.proportions,{property=k,before=x,after=y,changed=x~=y})
            end
            return report
        end
        local function diffText(report)
            local left,right=report.before,report.after
            local n=report.summary
            local lines={"Before: @"..left.Username,"After: @"..right.Username,
                "Rig: "..left.RigType.." -> "..right.RigType,
                "Appearance assets: +"..n.added.." / -"..n.removed.." / "..n.common.." common"}
            for _,group in ipairs(compareCategories) do
                table.insert(lines,"\n["..group.."]")
                for _,e in ipairs(report.assets[group]) do
                    table.insert(lines,e.status.." | "..e.kind.." | "..(e.name or "Name unavailable").." | ID: "..e.id)
                end
            end
            table.insert(lines,"\n[Animations - catalog IDs and clip IDs]")
            for _,r in ipairs(report.animations) do
                table.insert(lines,r.mode..(r.changed and " (changed)" or " (same / unresolved)").."\n  Before: "..namedAnimationLine(r.before).."\n  After: "..namedAnimationLine(r.after))
            end
            table.insert(lines,"\n[Body proportions]")
            for _,r in ipairs(report.proportions) do
                table.insert(lines,r.property..": "..scaleText(r.before).." -> "..scaleText(r.after)..(r.changed and "" or " (same)"))
            end
            return table.concat(lines,"\n")
        end
        local function avatarReport(snap)
            local lines={"Avatar: @"..snap.Username,"User ID: "..snap.UserId,"Rig: "..snap.RigType}
            local all=appearanceEntries(snap)
            for _,group in ipairs(compareCategories) do
                table.insert(lines,"\n["..group.."]")
                for _,e in ipairs(all) do
                    if e.group==group then table.insert(lines,e.kind.." | "..(reportName(e.id) or "Name unavailable").." | ID: "..e.id) end
                end
            end
            table.insert(lines,"\n[Animations]")
            for _,m in ipairs(comparisonModes) do table.insert(lines,m.." | "..namedAnimationLine(namedAnimation(snap,m))) end
            table.insert(lines,"\n[Body proportions]")
            for _,k in ipairs(scaleKeys) do table.insert(lines,k..": "..scaleText(snap.Properties[k])) end
            return table.concat(lines,"\n")
        end
        local function transferChoices(left,right)
            local rows=diffData(left,right)
            local out,seen={},{}
            for _,r in ipairs(rows) do
                if r.status~="Common" then
                    local e=r.e
                    if e.property then
                        local key="property:"..e.property
                        if not seen[key] then
                            seen[key]=true
                            table.insert(out,{key=key,group=e.group,property=e.property,
                                oldId=left.Properties[e.property],newId=right.Properties[e.property],
                                label=e.property..": "..tostring(left.Properties[e.property] or 0).." -> "..tostring(right.Properties[e.property] or 0),
                                incompatible=e.group=="Body parts" and left.RigType~=right.RigType})
                        end
                    else
                        table.insert(out,{key=r.status..":"..e.key,group=e.group,accessory=e,
                            add=r.status=="After only",label=(r.status=="After only" and "+ " or "- ")..e.kind.." | "..e.id})
                    end
                end
            end
            for _,m in ipairs(comparisonModes) do
                local x,y=animationRecord(left,m),animationRecord(right,m)
                if not sameAnimation(x,y) then
                    table.insert(out,{key="anim:"..m,group="Animations",mode=m,label=m..": "..animationValue(left,m).." -> "..animationValue(right,m),
                        incompatible=left.RigType~=right.RigType})
                end
            end
            for _,k in ipairs(scaleKeys) do
                if rounded(left.Properties[k])~=rounded(right.Properties[k]) then
                    table.insert(out,{key="scale:"..k,group="Proportions",property=k,label=k..": "..scaleText(left.Properties[k]).." -> "..scaleText(right.Properties[k]),
                        incompatible=left.RigType~="R15" or right.RigType~="R15"})
                end
            end
            return out
        end
        local function mergeSelected(left,right,choices,selected)
            local merged=copySnapshot(left)
            local count=0
            local accessories=merged.Accessories or {}
            local children=merged.Children or {}
            local changedAccessories=false
            local function accessoryKey(record)
                local a=record.AccessoryType
                return tostring(type(a)=="table" and a.Name or a)..":"..tostring(record.AssetId)
            end
            local function matchingChild(record,key)
                return record.ClassName=="AccessoryDescription" and accessoryKey(record.Properties)==key
            end
            for _,c in ipairs(choices) do
                if selected[c.key] and not c.incompatible then
                    count=count+1
                    if c.accessory then
                        changedAccessories=true
                        local key=c.accessory.key
                        for i=#accessories,1,-1 do if accessoryKey(accessories[i])==key then table.remove(accessories,i) end end
                        for i=#children,1,-1 do if matchingChild(children[i],key) then table.remove(children,i) end end
                        if c.add then
                            for _,a in ipairs(right.Accessories or {}) do
                                if accessoryKey(a)==key then table.insert(accessories,copySnapshot(a)) break end
                            end
                            for _,child in ipairs(right.Children or {}) do
                                if matchingChild(child,key) then table.insert(children,copySnapshot(child)) end
                            end
                        end
                    elseif c.mode then
                        local p=compareAnimationProperties[c.mode]
                        if p then merged.Properties[p]=right.Properties[p] end
                        merged.AnimationIds=merged.AnimationIds or {}
                        merged.AnimationIds[c.mode]=right.AnimationIds and right.AnimationIds[c.mode] or nil
                    elseif c.property then
                        local p=c.property
                        merged.Properties[p]=right.Properties[p]
                        if c.group=="Body parts" and p~="Face" then
                            local function matchBody(ch)
                                local part=ch.ClassName=="BodyPartDescription" and ch.Properties.BodyPart
                                return type(part)=="table" and part.Name==p
                            end
                            for i=#children,1,-1 do if matchBody(children[i]) then table.remove(children,i) end end
                            for _,ch in ipairs(right.Children or {}) do if matchBody(ch) then table.insert(children,copySnapshot(ch)) end end
                        end
                    end
                end
            end
            assert(count>0,"Select at least one compatible change")
            if changedAccessories then
                for _,k in ipairs({"BackAccessory","FaceAccessory","FrontAccessory","HairAccessory","HatAccessory","NeckAccessory","ShouldersAccessory","WaistAccessory"}) do merged.Properties[k]=nil end
                local order=0
                for _,a in ipairs(accessories) do
                    if a.IsLayered then
                        order=order+1 a.Order=order
                        for _,ch in ipairs(children) do if matchingChild(ch,accessoryKey(a)) then ch.Properties.Order=order end end
                    end
                end
            end
            merged.Accessories,merged.Children=accessories,children
            local desc=restoreDescription(merged)
            local ok,result=pcall(capture,desc,left.Username,left.UserId,Enum.HumanoidRigType[left.RigType])
            desc:Destroy()
            assert(ok,result)
            result.AnimationIds=merged.AnimationIds
            log("INFO","COMPARE","Selected changes merged",count)
            return result
        end
        local function previewModal(titleText,left,right,mode)
            if not right then
                openModal(titleText,false) list.Visible=false
                extraFrame=create("Frame",{BackgroundTransparency=1,Position=UDim2.fromOffset(12,48),
                    Size=UDim2.new(1,-24,1,-58),ZIndex=23},modal)
                extraView(extraFrame,UDim2.new(),UDim2.new(1,0,1,-24),left,mode,extraEpoch)
                create("TextLabel",{Position=UDim2.new(0,0,1,-24),Size=UDim2.new(1,0,0,24),BackgroundTransparency=1,
                    Text="@"..left.Username.." | "..(mode or left.RigType),TextColor3=palette().text,ZIndex=24},extraFrame)
                return
            end
            -- Preserve semantic Before/After even when the panes are swapped.
            local before,after=copySnapshot(left),copySnapshot(right)
            local selectedTab="Visual"
            local choices=transferChoices(before,after)
            local selected={}
            local reportCache,reportBusy
            local swapped,changesOnly,animate=false,false,not settings.safeMode
            local controls={angles={0,0},zoom=1,sync=true,fits={}}
            local draw
            local function refreshCameras()
                for _,fit in pairs(controls.fits) do fit() end
            end
            local function label(parent,text,pos,size,color,fontSize)
                return create("TextLabel",{Position=pos,Size=size,BackgroundTransparency=1,Text=text,
                    TextColor3=color or palette().text,TextSize=fontSize or 13,Font=Enum.Font.Gotham,
                    TextWrapped=true,ZIndex=25},parent)
            end
            local function action(parent,text,x,y,w,h,callback,accent)
                local b=btn(parent,text,UDim2.new(x,2,y,0),UDim2.new(w,-4,0,h),accent)
                b.ZIndex=26 b.TextScaled=true
                create("UITextSizeConstraint",{MinTextSize=8,MaxTextSize=13},b)
                b.Activated:Connect(callback)
                return b
            end
            draw=function()
                openModal("Avatar Comparison",false)
                list.Visible=false
                modal.Size=UDim2.fromScale(.94,.90)
                if modalLimit then modalLimit.MaxSize=Vector2.new(1000,760) end
                extraFrame=create("Frame",{BackgroundTransparency=1,Position=UDim2.fromOffset(10,44),
                    Size=UDim2.new(1,-20,1,-52),ZIndex=23},modal)
                local holder=extraFrame
                local epoch=extraEpoch
                controls.fits={}
                local rows,added,removed,common,animChanges,bodyChanges=diffData(before,after)
                local tabsFrame=create("Frame",{BackgroundTransparency=1,Size=UDim2.new(1,0,0,32),ZIndex=24},holder)
                for i,name in ipairs({"Visual","Assets","Animations","Transfer"}) do
                    action(tabsFrame,name,(i-1)/4,0,1/4,30,function() selectedTab=name draw() end,selectedTab==name)
                end
                local content=create("Frame",{Position=UDim2.fromOffset(0,38),Size=UDim2.new(1,0,1,-154),
                    BackgroundTransparency=1,ZIndex=24},holder)
                local footer=create("Frame",{Position=UDim2.new(0,0,1,-112),Size=UDim2.new(1,0,0,112),
                    BackgroundTransparency=1,ZIndex=24},holder)
                label(footer,"+"..added.." added  |  -"..removed.." removed  |  "..common.." common  |  "..animChanges.." anim  |  "..bodyChanges.." body",
                    UDim2.new(),UDim2.new(1,0,0,26),palette().muted,12)
                local bottom=create("Frame",{Position=UDim2.fromOffset(0,29),Size=UDim2.new(1,0,0,25),BackgroundTransparency=1,ZIndex=24},footer)
                local function exportReport(kind)
                    if reportBusy then setStatus("Another report is being prepared.") return end
                    reportBusy=true
                    setStatus("Resolving asset names...")
                    task.spawn(function()
                        local ok,result=pcall(function()
                            if kind=="Before" then return avatarReport(before) end
                            if kind=="After" then return avatarReport(after) end
                            reportCache=reportCache or makeDiffReport(before,after)
                            return kind=="JSON" and HttpService:JSONEncode(reportCache) or diffText(reportCache)
                        end)
                        reportBusy=false
                        if state.stopped then return end
                        if not ok then setStatus("Report error: "..tostring(result),true) return end
                        if kind=="JSON" and type(writefile)=="function" then
                            local path="sscr_diff_"..os.time()..".json"
                            local saved=pcall(writefile,path,result)
                            if saved then setStatus("Saved: "..path) end
                        end
                        clipText(kind.." comparison",result)
                    end)
                end
                action(bottom,"Copy Before",0,0,1/3,25,function() exportReport("Before") end)
                action(bottom,"Copy After",1/3,0,1/3,25,function() exportReport("After") end)
                action(bottom,"Copy Diff",2/3,0,1/3,25,function() exportReport("Diff") end)
                local actions2=create("Frame",{Position=UDim2.fromOffset(0,57),Size=UDim2.new(1,0,0,25),BackgroundTransparency=1,ZIndex=24},footer)
                action(actions2,"Export Diff JSON",0,0,.34,25,function() exportReport("JSON") end)
                action(actions2,"Apply selected",.34,0,.33,25,guard(function()
                    local result=mergeSelected(before,after,choices,selected)
                    setDraft(result,true)
                    closeModal()
                    task.spawn(loadAvatar,copySnapshot(result))
                end),true)
                action(actions2,"Apply After",.67,0,.33,25,guard(function()
                    setDraft(after,false) closeModal() task.spawn(loadAvatar,copySnapshot(after))
                end),true)
                local note=label(footer,"Rig: "..before.RigType.." > "..after.RigType.." | Transfer uses Before as base",
                    UDim2.fromOffset(0,85),UDim2.new(1,0,0,25),palette().muted,11)
                if selectedTab=="Visual" then
                    local toolsBar=create("Frame",{Size=UDim2.new(1,0,0,30),BackgroundTransparency=1,ZIndex=24},content)
                    action(toolsBar,"Swap",0,0,1/6,28,function()
                        swapped=not swapped
                        controls.angles[1],controls.angles[2]=controls.angles[2],controls.angles[1]
                        draw()
                    end)
                    local syncButton
                    syncButton=action(toolsBar,controls.sync and "Sync ON" or "Sync OFF",1/6,0,1/6,28,function()
                        controls.sync=not controls.sync
                        if controls.sync then controls.angles[2]=controls.angles[1] refreshCameras() end
                        syncButton.Text=controls.sync and "Sync ON" or "Sync OFF"
                    end,controls.sync)
                    action(toolsBar,"Zoom -",2/6,0,1/6,28,function() controls.zoom=math.max(.65,controls.zoom/1.12) refreshCameras() end)
                    action(toolsBar,"Zoom +",3/6,0,1/6,28,function() controls.zoom=math.min(1.7,controls.zoom*1.12) refreshCameras() end)
                    action(toolsBar,"Reset",4/6,0,1/6,28,function()
                        controls.zoom=1 controls.angles={0,0} refreshCameras()
                    end)
                    action(toolsBar,animate and "Idle ON" or "Idle OFF",5/6,0,1/6,28,function()
                        if settings.safeMode then setStatus("Disable Safe Mode to animate previews.",true) return end
                        animate=not animate draw()
                    end,animate)
                    local cards=create("Frame",{Position=UDim2.fromOffset(0,34),Size=UDim2.new(1,0,1,-34),BackgroundTransparency=1,ZIndex=24},content)
                    local drag,dragIndex,lastX
                    for i,snap in ipairs(swapped and {after,before} or {before,after}) do
                        local isBefore=(i==1 and not swapped) or (i==2 and swapped)
                        local pane=create("Frame",{Position=UDim2.new((i-1)*.5,3,0,0),
                            Size=UDim2.new(.5,-6,1,0),BackgroundColor3=palette().panel,BorderSizePixel=0,ZIndex=24},cards)
                        corner(pane)
                        label(pane,(isBefore and "BEFORE" or "AFTER").."  @"..snap.Username,UDim2.fromOffset(3,0),
                            UDim2.new(1,-6,0,26),isBefore and palette().muted or palette().accent,13)
                        local info=label(pane,snap.RigType.." | "..#appearanceEntries(snap).." assets\nIdle: "..animationValue(snap,"idle"),
                            UDim2.new(0,3,1,-44),UDim2.new(1,-6,0,44),palette().text,11)
                        local vp=extraView(pane,UDim2.fromOffset(4,27),UDim2.new(1,-8,1,-73),snap,animate and "idle" or nil,epoch,controls,i,function(id)
                            if info.Parent then info.Text=snap.RigType.." | "..#appearanceEntries(snap).." assets\nPlaying Idle: "..id end
                        end)
                        vp.InputBegan:Connect(function(e)
                            if e.UserInputType==Enum.UserInputType.MouseButton1 or e.UserInputType==Enum.UserInputType.Touch then
                                drag=e dragIndex=i lastX=e.Position.X
                            end
                        end)
                    end
                    table.insert(extraCleanup,UserInputService.InputChanged:Connect(function(e)
                        if not drag or not (e==drag or (drag.UserInputType==Enum.UserInputType.MouseButton1 and e.UserInputType==Enum.UserInputType.MouseMovement)) then return end
                        local delta=(e.Position.X-lastX)*.012 lastX=e.Position.X
                        controls.angles[dragIndex]=(controls.angles[dragIndex]+delta)%(math.pi*2)
                        if controls.sync then controls.angles[3-dragIndex]=controls.angles[dragIndex] end
                        refreshCameras()
                    end))
                    table.insert(extraCleanup,UserInputService.InputEnded:Connect(function(e)
                        if drag and (e==drag or (drag.UserInputType==Enum.UserInputType.MouseButton1 and e.UserInputType==Enum.UserInputType.MouseButton1)) then drag=nil end
                    end))
                    note.Text="Drag an avatar to rotate | Zoom affects both | Apply After keeps the target"
                else
                    local top=create("Frame",{Size=UDim2.new(1,0,0,30),BackgroundTransparency=1,ZIndex=24},content)
                    if selectedTab=="Transfer" then
                        action(top,"Select all",0,0,.5,28,function()
                            for _,c in ipairs(choices) do if not c.incompatible then selected[c.key]=true end end
                            draw()
                        end)
                        action(top,"Clear selection",.5,0,.5,28,function() table.clear(selected) draw() end)
                        note.Text="Choose changes, then Apply selected. Before remains the base."
                    else
                        action(top,changesOnly and "Differences only: ON" or "Differences only: OFF",0,0,1,28,function()
                            changesOnly=not changesOnly draw()
                        end,changesOnly)
                    end
                    local sc=scroll(content,UDim2.fromOffset(0,34),UDim2.new(1,0,1,-34))
                    sc.ZIndex=24
                    local count=0
                    local function comparisonRow(text,color,callback,entry)
                        count=count+1
                        local r=create("TextButton",{Size=UDim2.new(1,-6,0,42),BackgroundColor3=palette().panel,
                            Text=text,TextColor3=color or palette().text,TextSize=12,TextWrapped=true,
                            Font=Enum.Font.Gotham,LayoutOrder=count,ZIndex=25,BorderSizePixel=0},sc)
                        corner(r)
                        if callback then r.Activated:Connect(callback) else r.AutoButtonColor=false end
                        if entry then
                            create("ImageLabel",{Position=UDim2.fromOffset(4,4),Size=UDim2.fromOffset(34,34),
                                BackgroundTransparency=1,Image="rbxthumb://type=Asset&id="..entry.id.."&w=150&h=150",ZIndex=26},r)
                        end
                        return r
                    end
                    if selectedTab=="Assets" then
                        for _,group in ipairs(compareCategories) do
                            comparisonRow(group,palette().accent)
                            for _,data in ipairs(rows) do
                                if data.e.group==group and (not changesOnly or data.status~="Common") then
                                    local e=data.e
                                    local color=data.status=="After only" and Color3.fromRGB(83,190,144)
                                        or data.status=="Before only" and Color3.fromRGB(239,139,145) or palette().muted
                                    local b=comparisonRow("        "..data.status.." | "..e.kind.." | "..(metadata[e.id] or tostring(e.id)),
                                        color,function() clipText("Asset ID",tostring(e.id)) end,e)
                                    task.spawn(function()
                                        local name=assetName(e.id)
                                        if epoch==extraEpoch and b.Parent then b.Text="        "..data.status.." | "..e.kind.." | "..name.." ("..e.id..")" end
                                    end)
                                end
                            end
                        end
                    elseif selectedTab=="Transfer" then
                        local picked=0
                        for _,c in ipairs(choices) do if selected[c.key] and not c.incompatible then picked=picked+1 end end
                        comparisonRow(picked.." selected | Transfer from After to Before",palette().accent)
                        for _,group in ipairs({"Accessories","Clothing","Body parts","Animations","Proportions"}) do
                            comparisonRow(group,palette().accent)
                            for _,c in ipairs(choices) do
                                if c.group==group then
                                    local textValue=c.label
                                    local b
                                    local function refresh()
                                        b.Text=(c.incompatible and "[Incompatible] " or selected[c.key] and "[X] " or "[ ] ")..textValue
                                        b.TextColor3=c.incompatible and palette().muted or selected[c.key] and palette().accent or palette().text
                                    end
                                    b=comparisonRow("",palette().text,function()
                                        if c.incompatible then return end
                                        selected[c.key]=not selected[c.key] or nil
                                        refresh()
                                        local n=0 for _,v in pairs(selected) do if v then n=n+1 end end
                                        note.Text=n.." selected | Apply selected keeps Before as base"
                                    end,c.accessory)
                                    refresh()
                                    if c.accessory then
                                        task.spawn(function()
                                            local name=assetName(c.accessory.id)
                                            if epoch==extraEpoch and b.Parent then textValue=c.label.." | "..name refresh() end
                                        end)
                                    end
                                end
                            end
                        end
                    else
                        comparisonRow("Animation: catalog item / playable clip",palette().muted)
                        for _,m in ipairs(comparisonModes) do
                            local x,y=animationRecord(before,m),animationRecord(after,m)
                            local changed=not sameAnimation(x,y)
                            if not changesOnly or changed then
                                comparisonRow(m.."\nBefore "..animationLine(x).."\nAfter "..animationLine(y),changed and palette().accent or palette().muted,
                                    function() clipText(m.." comparison",animationLine(x).." -> "..animationLine(y)) end).Size=UDim2.new(1,-6,0,66)
                            end
                        end
                        comparisonRow("Body proportions",palette().muted)
                        for _,k in ipairs(scaleKeys) do
                            local x,y=rounded(before.Properties[k]),rounded(after.Properties[k])
                            if not changesOnly or x~=y then
                                comparisonRow(k.." | "..scaleText(x).." > "..scaleText(y),x~=y and palette().accent or palette().muted)
                            end
                        end
                    end
                    if count==0 then comparisonRow("No differences",palette().muted) end
                end
                recolor()
            end
            draw()
            log("INFO","COMPARE","Opened @"..before.Username.." vs @"..after.Username)
        end
        local function animationPreview()
            if settings.safeMode then setStatus("Disable Safe Mode to preview animations.",true) return end
            openModal("Preview animations",false)
            local snap=draft()
            for _,mode in ipairs({"idle","walk","run","jump","fall","climb","swim","swimidle","sit"}) do
                if defaults[snap.RigType][mode] or (animationProperties[mode] and snap.Properties[animationProperties[mode]] and snap.Properties[animationProperties[mode]]>0) then
                    rowButton(mode,guard(function() previewModal("Animation preview | "..mode,copySnapshot(snap),nil,mode) end))
                end
            end
        end
        function state.showPerformance()
            openModal("Performance monitor",false) list.Visible=false
            extraFrame=create("TextLabel",{Position=UDim2.fromOffset(12,48),Size=UDim2.new(1,-24,1,-58),
                BackgroundTransparency=1,Text="Measuring...",TextColor3=palette().text,TextSize=16,TextWrapped=true,ZIndex=24},modal)
            local count,elapsed=0,0
            extraConnection=RunService.PreRender:Connect(function(dt)
                count=count+1 elapsed=elapsed+dt
                if elapsed>=1 then
                    local mem="Unavailable"
                    local ok,value=pcall(function() return stats:GetTotalMemoryUsageMb() end)
                    if ok then mem=string.format("%.1f MB (client)",value) end
                    local tracks=0 for _ in pairs(state.tracks) do tracks=tracks+1 end
                    extraFrame.Text=string.format("FPS: %.1f\nMemory: %s\nLuau heap: %.1f MB\nTracked connections: %d\nAnimation tracks: %d\nLog entries: %d",
                        count/elapsed,mem,(gcinfo and gcinfo() or 0)/1024,#state.connections+#state.avatarConnections+(previewConnection and 1 or 0)+(state.unbindVisualRender and 1 or 0)+1,tracks,#logBuffer)
                    count,elapsed=0,0
                end
            end)
        end
        function state.renderEditor()
            clearRows(editor)
            local ok,snap=pcall(draft)
            row(editor,ok and ("Draft | @"..snap.Username.." | "..snap.RigType) or "No avatar loaded",function() end)
            row(editor,"Edit original avatar",guard(function() setDraft(original(),true) state.renderEditor() end))
            row(editor,"Edit searched avatar",guard(function() local a=inspectedSnapshot() assert(a,"Search an avatar first") setDraft(a,true) state.renderEditor() end))
            row(editor,"Preview draft",guard(function() setDraft(draft(),false) previewDraft() end))
            row(editor,"Apply draft locally",guard(function() local a=draft() setDraft(a,false) task.spawn(loadAvatar,copySnapshot(a)) end))
            row(editor,"Clothing editor",guard(function() propertiesEditor(false) end))
            row(editor,"Add accessory",addAccessory)
            row(editor,"Manage / remove assets",guard(function() setDraft(draft(),false) state.showAssets() end))
            row(editor,"Body proportions (R15)",guard(function() propertiesEditor(true) end))
            row(editor,"Undo ("..#undo..")",guard(function()
                if #undo==0 then return end push(redo,draft()) setDraft(table.remove(undo),false) state.renderEditor()
            end))
            row(editor,"Redo ("..#redo..")",guard(function()
                if #redo==0 then return end push(undo,draft()) setDraft(table.remove(redo),false) state.renderEditor()
            end))
            row(editor,"Outfit presets",presetsUI)
            row(editor,"Import JSON",importJSON)
            row(editor,"Export JSON",guard(function() clipText("Outfit JSON",HttpService:JSONEncode(draft())) end))
            row(editor,"Animation preview",animationPreview)
            row(editor,"Side by side comparison",guard(function() previewModal("Avatar comparison",original(),draft()) end))
            row(editor,"Compare asset lists",guard(function() assetDiff(original(),draft()) end))
            row(editor,"Performance monitor",state.showPerformance)
            recolor()
        end
    end
    initEditor()

    state.switchTab=function(name)
        active=name
        for k,v in pairs(page) do v.Visible=k==name paint(tabButton[k],k==name and "accent" or "control") end
        if name=="Editor" and state.renderEditor then state.renderEditor()
        elseif name=="Library" then renderLibrary()
        elseif name=="Settings" then renderSettings()
        elseif name=="Logs" then renderLogs() end
        recolor()
    end
    for name,b in pairs(tabButton) do connect(b.Activated,function() state.switchTab(name) end) end
    state.localize=function()
        tabButton.Avatar.Text="Avatar"
        tabButton.Editor.Text=tr("Editor","Editeur")
        tabButton.Library.Text=tr("Library","Biblio")
        tabButton.Settings.Text=tr("Settings","Reglages")
        tabButton.Logs.Text=tr("Logs","Console")
        input.PlaceholderText=tr("Roblox username / UserId","Pseudo Roblox / ID")
        search.Text=tr("Search","Chercher")
        applyButton.Text=tr("Apply avatar","Appliquer")
        restoreButton.Text=tr("Restore","Restaurer")
        saveButton.Text=tr("Save Lua","Sauver Lua")
        copyButton.Text=tr("Copy Lua","Copier Lua")
        idsButton.Text=tr("Asset IDs","IDs objets")
        assets.Text=tr("Assets","Objets")
        animationButton.Text=state.animationMode=="auto" and "Animations" or "Anim: "..state.animationMode
        compare.Text=state.compareOriginal and tr("After","Apres") or tr("Before","Avant")
        fav.Text=tr("Favorites","Favoris")
        hist.Text=tr("History","Historique")
        filter.PlaceholderText=tr("Search avatars...","Chercher...")
        copyLog.Text=tr("Copy","Copier")
        saveLog.Text=tr("Save TXT","Sauver TXT")
        clearLog.Text=tr("Clear","Effacer")
    end
    -- Keep embedded preview independent from the modal used by lists.
    state.localize()
    autoRotate=settings.rotate
    recolor()
    state.switchTab("Avatar")
    if not INITIAL_SNAPSHOT and input.Text=="" then
        state.compareOriginal=true
        compare.Text=tr("After","Apres")
        hint.Text=tr("Your original avatar","Ton avatar original")
        setStatus(tr("Original avatar: Assets available without search.","Avatar original : objets disponibles sans recherche."))
        local initialEpoch=previewEpoch
        task.defer(function()
            local character=player.Character or player.CharacterAdded:Wait()
            local humanoid=character:WaitForChild("Humanoid",15)
            if humanoid and not state.stopped and previewEpoch==initialEpoch
                and input.Text=="" and state.compareOriginal then
                requestPreview()
            end
        end)
    end
    log("INFO","STUDIO","Tabs, embedded preview, settings and log console ready")
end
initStudio()

connect(applyButton.Activated, function()
    local snapshot=inspectedSnapshot()
    task.spawn(loadAvatar,snapshot and copySnapshot(snapshot) or input.Text)
end)
connect(input.FocusLost, function(enterPressed)
    if enterPressed then
        if state.searchAvatar then state.searchAvatar()
        else state.draftSnapshot=nil state.compareOriginal=false requestPreview(true) end
    end
end)
connect(restoreButton.Activated, function()
    state.version = state.version + 1
    state.selectedSnapshot = nil
    state:ClearAvatar()
    updateFavoriteButton()
    if state.onRestored then state.onRestored() end
    setStatus("Original appearance and animations restored.")
end)
connect(close.Activated, function() state:Stop() end)
connect(idsButton.Activated, function()
    local snapshot, err, original = visibleAssetSnapshot()
    if not snapshot then setStatus(err or "Avatar unavailable.", true) return end
    showText("Avatar IDs | " .. (original and "Before" or "After") .. " @" .. snapshot.Username, idReport(snapshot))
end)
connect(copyButton.Activated, function()
    local scriptText = exportScript()
    if not scriptText then return end
    local clipboard = setclipboard or toclipboard
    if type(clipboard) == "function" then
        local ok = pcall(clipboard, scriptText)
        if ok then setStatus("Complete saved-avatar script copied.") return end
    end
    showText("Select and copy this script", scriptText)
    setStatus("Clipboard unavailable. Copy from the export window.")
end)
connect(saveButton.Activated, function()
    local scriptText = exportScript()
    if not scriptText then return end
    if type(writefile) ~= "function" then
        showText("Copy and save as .lua", scriptText)
        setStatus("File saving unavailable. Export opened for copying.")
        return
    end
    state.exportCount = state.exportCount + 1
    local s = inspectedSnapshot()
    if not s then return end
    local name = "Avatar_" .. s.Username:gsub("[^%w_]", "_") .. "_" .. tostring(s.UserId)
        .. "_" .. tostring(os.time()) .. "_" .. tostring(state.exportCount) .. ".lua"
    local path = name
    if type(makefolder) == "function" then
        local exists = type(isfolder) == "function" and isfolder("avatar_exports")
        if exists or pcall(makefolder, "avatar_exports") then path = "avatar_exports/" .. name end
    end
    local ok, err = pcall(writefile, path, scriptText)
    if not ok and path ~= name then path = name ok, err = pcall(writefile, path, scriptText) end
    if ok then setStatus("Saved: " .. path)
    else showText("Copy and save as .lua", scriptText) setStatus("Save failed. Export opened for copying.", true) warn(tostring(err)) end
end)
connect(player.CharacterAdded, function(character)
    log("INFO", "RESPAWN", objectName(character))
    local snapshot = state.selectedSnapshot
    state.version = state.version + 1
    local version = state.version
    state:ClearAvatar()
    if snapshot and (not state.settings or state.settings.respawn) then
        task.spawn(function()
            local humanoid = character:WaitForChild("Humanoid", 15)
            local root = character:WaitForChild("HumanoidRootPart", 15)
            if humanoid and root and not state.stopped and state.version == version
                and player.Character == character then loadAvatar(snapshot) end
        end)
    end
end)
log("INFO", "READY", "UI loaded; F9 console diagnostics enabled")
if INITIAL_SNAPSHOT then
    task.spawn(function()
        local character = player.Character or player.CharacterAdded:Wait()
        local humanoid = character:WaitForChild("Humanoid", 15)
        local root = character:WaitForChild("HumanoidRootPart", 15)
        if humanoid and root and not state.stopped and state.version == 0 then loadAvatar(INITIAL_SNAPSHOT) end
    end)
end
end
]=]
local compile = assert(loadstring, "This script requires loadstring.")
local run = assert(compile(SOURCE))()
run(nil, SOURCE)
