local SOURCE = [[
return function(INITIAL_SNAPSHOT, ENGINE_SOURCE)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
local env = getgenv and getgenv() or _G
local key = "LocalAvatarDisguise"
local VERSION = "0.0.0.0.2"
local LOG_PREFIX = "[SSCR " .. VERSION .. "]"
local startedAt = os.clock()
local function log(level, category, ...)
    local fields = {string.format("%s [%s] [%s] [+%.2fs]", LOG_PREFIX, level, category, os.clock() - startedAt)}
    for i = 1, select("#", ...) do
        table.insert(fields, tostring(select(i, ...)))
    end
    local message = table.concat(fields, " ")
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
        local pivotOffset = visualRoot.CFrame:ToObjectSpace(model:GetPivot())
        local function desiredRootFrame()
            local look = root.CFrame.LookVector
            local direction = Vector3.new(look.X, 0, look.Z)
            if direction.Magnitude < 0.001 then direction = Vector3.new(0, 0, -1) end
            local position = root.Position + Vector3.new(0, humanoid.Sit and 0 or baseOffset, 0)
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
        log("INFO", "SYNC", "Full-rig pivot; PostSimulation + post-camera render")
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
        connect(RunService.PostSimulation, followCharacter, true)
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
            if now - lastDiagnostic >= interval or ((unusual or subject ~= lastSubject) and now - lastDiagnostic >= 0.25) then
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

local function exportScript()
    local snapshot = state.selectedSnapshot
    if not snapshot then setStatus("Apply an avatar before exporting.", true) return end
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
    local snapshot = state.selectedSnapshot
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
    local snapshot = state.selectedSnapshot
    if not snapshot then setStatus("Apply an avatar first.", true) return end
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
local function clearPreview()
    previewEpoch = previewEpoch + 1
    if previewConnection then previewConnection:Disconnect() previewConnection = nil end
    world:ClearAllChildren()
    focus, distance, previewDrag = nil, nil, nil
end
state.clearPreview = clearPreview
local function updateCamera()
    if not focus then return end
    camera.CFrame = CFrame.lookAt(focus + Vector3.new(math.sin(yaw) * distance, distance * 0.12,
        math.cos(yaw) * distance), focus)
end
local function closeModal()
    clearPreview()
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
    clearPreview()
    for _, child in ipairs(list:GetChildren()) do
        if child:IsA("GuiObject") then child:Destroy() end
    end
    modalTitle.Text = titleText
    list.CanvasPosition = Vector2.zero
    list.Visible = not is3D
    viewport.Visible, rotateButton.Visible, hint.Visible = is3D, is3D, is3D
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
connect(historyButton.Activated, function() showLibrary(false) end)
connect(favoritesButton.Activated, function() showLibrary(true) end)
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
connect(previewButton.Activated, function()
    local query = input.Text:match("^%s*(.-)%s*$"):gsub("^@", "")
    if query == "" then setStatus("Enter a username or UserId.", true) return end
    openModal("3D preview - loading...", true)
    hint.Text = "Loading avatar..."
    local epoch = previewEpoch
    task.spawn(function()
        local desc, model
        local ok, err = pcall(function()
            local snapshot = state.selectedSnapshot
            local rig
            local name
            if snapshot and (query:lower() == snapshot.Username:lower() or query == tostring(snapshot.UserId)) then
                desc, rig, name = restoreDescription(snapshot), Enum.HumanoidRigType[snapshot.RigType], snapshot.Username
            else
                local userId = query:match("^%d+$") and tonumber(query) or Players:GetUserIdFromNameAsync(query)
                assert(userId and userId > 0, "Invalid UserId")
                name = Players:GetNameFromUserIdAsync(userId)
                desc = Players:GetHumanoidDescriptionFromUserIdAsync(userId)
                rig = Enum.HumanoidRigType.R15
                local infoOk, info = pcall(function() return Players:GetCharacterAppearanceInfoAsync(userId) end)
                if infoOk and info.playerAvatarType == "R6" then rig = Enum.HumanoidRigType.R6 end
            end
            if state.stopped or epoch ~= previewEpoch then return end
            model = Players:CreateHumanoidModelFromDescriptionAsync(desc, rig)
            if state.stopped or epoch ~= previewEpoch then return end
            for _, item in ipairs(model:GetDescendants()) do
                if item:IsA("BaseScript") then item:Destroy()
                elseif item:IsA("BasePart") then
                    item.CanCollide, item.CanTouch, item.CanQuery = false, false, false
                    item.Anchored = true
                end
            end
            model:PivotTo(CFrame.new())
            model.Parent = world
            local cf, size = model:GetBoundingBox()
            focus = cf.Position
            local vp = viewport.AbsoluteSize
            local aspect = math.max(0.4, vp.X / math.max(1, vp.Y))
            local half = math.rad(camera.FieldOfView / 2)
            distance = math.max(size.Y / 2 / math.tan(half), size.X / 2 / (math.tan(half) * aspect), size.Z / 2) * 1.35 + size.Z / 2
            distance = math.max(3, distance)
            yaw = math.pi
            updateCamera()
            modalTitle.Text = "3D preview @" .. name
            hint.Text = "Drag to rotate"
            previewConnection = RunService.PreRender:Connect(function(dt)
                if autoRotate and not previewDrag then yaw = (yaw + dt * 0.55) % (math.pi * 2) updateCamera() end
            end)
        end)
        if desc then desc:Destroy() end
        if model and (not ok or state.stopped or epoch ~= previewEpoch) then model:Destroy() end
        if not ok and not state.stopped and epoch == previewEpoch then
            modalTitle.Text = "Preview failed"
            hint.Text = tostring(err):match("[^\n]+$") or "Unable to load avatar"
            warn("[Avatar Changer] Preview: " .. tostring(err))
        end
    end)
end)
connect(gui.Destroying, function()
    if not state.stopped then
        state.gui = nil
        state:Stop()
    end
end)

connect(applyButton.Activated, function() task.spawn(loadAvatar, input.Text) end)
connect(input.FocusLost, function(enterPressed) if enterPressed then task.spawn(loadAvatar, input.Text) end end)
connect(restoreButton.Activated, function()
    state.version = state.version + 1
    state.selectedSnapshot = nil
    state:ClearAvatar()
    updateFavoriteButton()
    setStatus("Original appearance and animations restored.")
end)
connect(close.Activated, function() state:Stop() end)
connect(idsButton.Activated, function()
    if not state.selectedSnapshot then setStatus("Apply an avatar first.", true) return end
    showText("Avatar IDs", idReport(state.selectedSnapshot))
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
    local s = state.selectedSnapshot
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
    if snapshot then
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
]]
local compile = assert(loadstring, "This script requires loadstring.")
local run = assert(compile(SOURCE))()
run(nil, SOURCE)
