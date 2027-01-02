--[[
    Xius Frames — Better Ready Check panel.
    Lists each member's answer, missing food / flask / elixir / raid buffs,
    and posts a summary only when the player clicks Report.
]]

local _, ns = ...

local pairs = pairs
local type = type
local pcall = pcall
local floor = math.floor
local min = math.min
local max = math.max
local lower = string.lower
local concat = table.concat
local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitName = UnitName
local UnitClass = UnitClass
local UnitExists = UnitExists
local UnitIsVisible = UnitIsVisible
local UnitIsConnected = UnitIsConnected
local GetReadyCheckStatus = GetReadyCheckStatus
local IsInRaid = IsInRaid
local IsInGroup = IsInGroup
local GetNumGroupMembers = GetNumGroupMembers
local InCombatLockdown = InCombatLockdown

local Fn = ns.Fn

ns.ReadyCheck = ns.ReadyCheck or {}
local RC = ns.ReadyCheck

local ROW_H = 16
local MAX_ROWS = 40
local PANEL_W = 420

local CHECKS = {
    { key = "readyFood", label = "Food", names = { "Well Fed" } },
    { key = "readyFlask", label = "Flask", names = {
        "Flask of the Titans", "Flask of Distilled Wisdom", "Flask of Supreme Power",
        "Flask of Chromatic Resistance", "Flask of Fortification", "Flask of Relentless Assault",
        "Flask of Pure Death", "Flask of Blinding Light", "Flask of Mighty Restoration",
        "Flask of Natural Accuracy", "Flask of Natural Aggression", "Flask of Natural Precision",
        "Flask of Natural Swiftness",
    } },
    { key = "readyElixir", label = "Elixir", elixir = true },
    { key = "readyFort", label = "Fortitude", provider = "PRIEST", names = {
        "Power Word: Fortitude", "Prayer of Fortitude",
    } },
    { key = "readyMotw", label = "Mark of the Wild", provider = "DRUID", names = {
        "Mark of the Wild", "Gift of the Wild",
    } },
    { key = "readyIntellect", label = "Arcane Intellect", provider = "MAGE", mana = true, names = {
        "Arcane Intellect", "Arcane Brilliance",
    } },
    { key = "readyKings", label = "Kings", provider = "PALADIN", names = {
        "Blessing of Kings", "Greater Blessing of Kings",
    } },
    { key = "readyMight", label = "Might", provider = "PALADIN", names = {
        "Blessing of Might", "Greater Blessing of Might",
    } },
    { key = "readyWisdom", label = "Wisdom", provider = "PALADIN", mana = true, names = {
        "Blessing of Wisdom", "Greater Blessing of Wisdom",
    } },
    { key = "readyShadow", label = "Shadow Protection", provider = "PRIEST", names = {
        "Shadow Protection", "Prayer of Shadow Protection",
    } },
    { key = "readySpirit", label = "Divine Spirit", provider = "PRIEST", mana = true, names = {
        "Divine Spirit", "Prayer of Spirit",
    } },
}

local ELIXIR_HINTS = {
    "elixir", "mongoose", "firewater", "juju", "zanza", "mageblood",
    "draenic", "adept's elixir", "healing power",
}

local MANA_CLASS = {
    PRIEST = true, MAGE = true, WARLOCK = true, DRUID = true,
    PALADIN = true, SHAMAN = true, HUNTER = true,
}

local STATUS_TEXT = {
    ready = "Ready",
    notready = "Not Ready",
    waiting = "Pending",
}

local panel
local eventFrame
local auxOn = false
local checking = false
local dragging = false
local hideAt = 0
local rows = {}
local members, memberPool = {}, {}
local trinkets, inspected = {}, {}
RC.FLAGGED_TRINKETS = {
    [12846] = "Argent Dawn Commission",
    [13209] = "Seal of the Dawn",
    [19812] = "Rune of the Dawn",
    [11122] = "Carrot on a Stick",
}

local function ReadTrinkets(unit, result)
    Fn.Wipe(result)
    if type(GetInventoryItemID) ~= "function" then return end
    for slot = 13, 14 do
        local ok, id = pcall(GetInventoryItemID, unit, slot)
        if ok and not Fn.IsSecret(id) and type(id) == "number" then
            local label = RC.FLAGGED_TRINKETS[id]
            if label and result[1] ~= label then result[#result + 1] = label end
        end
    end
end

local function InspectGUID(unit)
    if type(UnitGUID) ~= "function" then return end
    local ok, guid = pcall(UnitGUID, unit)
    if ok then return Fn.SafeString(guid) end
end

local function TrinketsFor(member)
    if Fn.DB().readyTrinkets == false then return end
    if member.unit == "player" then
        ReadTrinkets(member.unit, trinkets)
        return trinkets
    end
    if not member.connected then return end
    return inspected[InspectGUID(member.unit)]
end

local function DB()
    return Fn.DB()
end

local function Enabled()
    local db = DB()
    return db and db.enabled ~= false and db.readyPanel ~= false
end

local function AurasHidden()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        local ok, hidden = pcall(C_Secrets.ShouldAurasBeSecret)
        if not ok or Fn.IsSecret(hidden) then
            return true
        end
        return hidden and true or false
    end
    return false
end

local function ClassColor(classFile)
    local colors = _G.RAID_CLASS_COLORS
    local c = classFile and colors and colors[classFile]
    if c then
        return c.r or 1, c.g or 1, c.b or 1
    end
    return 1, 1, 1
end

local function UnitTokenList()
    local list = {}
    if IsInRaid and IsInRaid() then
        local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
        for i = 1, n do
            list[#list + 1] = "raid" .. i
        end
    elseif IsInGroup and IsInGroup() then
        list[1] = "player"
        for i = 1, 4 do
            list[#list + 1] = "party" .. i
        end
    else
        list[1] = "player"
    end
    return list
end

local function NameHas(name, needle)
    if type(name) ~= "string" or type(needle) ~= "string" then
        return false
    end
    return lower(name):find(lower(needle), 1, true) ~= nil
end

local function ScanAuras(unit, found)
    local snap = RC.auraCache and RC.auraCache:GetUnitSnapshot(unit)
    if snap and snap.byName then
        for name in pairs(snap.byName) do
            found[name], found[lower(name)] = true, true
        end
        return not snap.secret
    end
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then
        return false
    end
    for i = 1, 40 do
        local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        data = ok and Fn.SafeTable(data) or nil
        if not data then
            break
        end
        local name = Fn.SafeString(data.name)
        if name then
            found[name] = true
            found[lower(name)] = true
        end
    end
    return true
end

local function HasNamed(found, names)
    for i = 1, #names do
        local want = names[i]
        if found[want] or found[lower(want)] then
            return true
        end
    end
    return false
end

local function HasElixir(found)
    for name in pairs(found) do
        if type(name) == "string" and name == lower(name) then
            for i = 1, #ELIXIR_HINTS do
                if NameHas(name, ELIXIR_HINTS[i]) then
                    return true
                end
            end
        end
    end
    return false
end

local function ProviderPresent(classFile)
    if not classFile then
        return true
    end
    for i = 1, #members do
        if members[i].class == classFile then
            return true
        end
    end
    return false
end

local function MissingFor(member)
    local missing = member.missing or {}
    Fn.Wipe(missing)
    if member.hidden or member.unread then
        return missing
    end
    local db = DB()
    local found = member.auras
    local hasFlask = HasNamed(found, CHECKS[2].names)
    for i = 1, #CHECKS do
        local check = CHECKS[i]
        if db[check.key] ~= false then
            local skip = false
            if check.provider and not ProviderPresent(check.provider) then
                skip = true
            elseif check.mana and not MANA_CLASS[member.class] then
                skip = true
            elseif check.elixir and hasFlask then
                skip = true
            end
            if not skip then
                local ok
                if check.elixir then
                    ok = HasElixir(found)
                else
                    ok = HasNamed(found, check.names)
                end
                if not ok then
                    missing[#missing + 1] = check.label
                end
            end
        end
    end
    return missing
end

local function RefreshMembers(changed)
    if not changed then Fn.Wipe(members) end
    local tokens = not changed and UnitTokenList()
    local hidden = AurasHidden()
    for i = 1, (tokens and #tokens or #members) do
        local unit = tokens and tokens[i] or members[i].unit
        if (not changed or changed[unit]) and UnitExists and Fn.SafeBool(UnitExists(unit), false) then
            local name = Fn.SafeString(UnitName and UnitName(unit), unit)
            local _, classFile = UnitClass(unit)
            classFile = Fn.SafeString(classFile)
            local status = "waiting"
            if GetReadyCheckStatus then
                local ok, raw = pcall(GetReadyCheckStatus, unit)
                raw = ok and Fn.SafeString(raw) or nil
                if raw == "ready" or raw == "notready" or raw == "waiting" then
                    status = raw
                end
            end
            local connected = true
            if UnitIsConnected then
                local ok, value = pcall(UnitIsConnected, unit)
                if ok then
                    connected = Fn.SafeBool(value, true)
                end
            end
            local visible = true
            if UnitIsVisible then
                local ok, value = pcall(UnitIsVisible, unit)
                if ok then
                    visible = Fn.SafeBool(value, true)
                end
            end
            local index = changed and i or #members + 1
            local member = memberPool[index]
            if not member then
                member = { auras = {}, missing = {} }
                memberPool[index] = member
            end
            local auras = member.auras
            Fn.Wipe(auras)
            local unread = hidden or not connected or not visible
            if not unread then
                unread = not ScanAuras(unit, auras)
            end
            member.unit, member.name, member.class = unit, name or unit, classFile
            member.status, member.hidden, member.unread = status, hidden, unread
            member.connected = connected
            members[index] = member
        end
    end
    for i = 1, #members do
        if not changed or changed[members[i].unit] then members[i].missing = MissingFor(members[i]) end
    end
end

local function PaintBorder(frame)
    local function Edge()
        local tex = frame:CreateTexture(nil, "BORDER")
        tex:SetColorTexture(0.45, 0.36, 0.18, 0.95)
        return tex
    end
    local top, bottom, left, right = Edge(), Edge(), Edge(), Edge()
    top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    top:SetHeight(1)
    bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    bottom:SetHeight(1)
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    left:SetWidth(1)
    right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    right:SetWidth(1)
end

local function ApplyPosition()
    if not panel or dragging then
        return
    end
    if _G.XiusCore.Mover:Defer("ReadyCheckDock", ApplyPosition) then return end
    local db = DB()
    local pos = db and db.readyPos
    panel:ClearAllPoints()
    if type(pos) == "table" and type(pos.point) == "string" and type(pos.x) == "number" and type(pos.y) == "number" then
        local relPoint = type(pos.relPoint) == "string" and pos.relPoint or pos.point
        panel:SetPoint(pos.point, _G.UIParent, relPoint, pos.x, pos.y)
    else
        panel:SetPoint("TOPLEFT", _G.UIParent, "CENTER", 70, 190)
    end
end

local function SavePos()
    local db = DB()
    if not (db and panel) then
        return
    end
    -- Normalize to TOPLEFT relative to UIParent TOPLEFT so vertical resizing
    -- (5/10/20/40-man raids) keeps the top edge locked and grows downward.
    local left = panel.GetLeft and panel:GetLeft()
    local top = panel.GetTop and panel:GetTop()
    local uiTop = _G.UIParent and _G.UIParent.GetTop and _G.UIParent:GetTop()
    if type(left) == "number" and type(top) == "number" and type(uiTop) == "number"
        and not Fn.IsSecret(left) and not Fn.IsSecret(top) and not Fn.IsSecret(uiTop) then
        db.readyPos = {
            point = "TOPLEFT",
            relPoint = "TOPLEFT",
            x = floor(left + 0.5),
            y = floor((top - uiTop) + 0.5),
        }
        ApplyPosition()
        return
    end
    local point, _, relPoint, x, y = panel:GetPoint(1)
    if point and type(x) == "number" and type(y) == "number" then
        db.readyPos = {
            point = point,
            relPoint = relPoint or point,
            x = floor(x + 0.5),
            y = floor(y + 0.5),
        }
    end
end

local function ChatLocked()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if not ok or Fn.IsSecret(locked) or locked then
            return true
        end
    end
    return false
end

local function SendGroup(text)
    if type(text) ~= "string" or text == "" then
        return false
    end
    if ChatLocked() then
        Fn.Print("Chat is restricted right now. The ready-check report was not sent.")
        return false
    end
    local channel = "PARTY"
    if IsInRaid and IsInRaid() then
        channel = "RAID"
    elseif not (IsInGroup and IsInGroup()) then
        Fn.Print(text)
        return true
    end
    local core = _G.XiusCore or _G.XiusUI
    if core and type(core.SendChat) == "function" then
        return core:SendChat(text, channel)
    end
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        local ok = pcall(C_ChatInfo.SendChatMessage, text, channel)
        return ok and true or false
    end
    return false
end

local function PushChunk(chunks, line)
    if line == "" then
        return
    end
    local last = chunks[#chunks]
    if last and (#last + 2 + #line) <= 230 then
        chunks[#chunks] = last .. " | " .. line
    else
        chunks[#chunks + 1] = line
    end
end

function RC.Report()
    RefreshMembers()
    local notReady, pending = {}, {}
    local missingMap = {}
    local flagged = {}
    for i = 1, #members do
        local m = members[i]
        if m.status == "notready" then
            notReady[#notReady + 1] = m.name
        elseif m.status ~= "ready" then
            pending[#pending + 1] = m.name
        end
        local gear = TrinketsFor(m)
        if gear and #gear > 0 then
            flagged[#flagged + 1] = m.name .. " (" .. concat(gear, ", ") .. ")"
        end
        local miss = m.missing
        for j = 1, #miss do
            local label = miss[j]
            missingMap[label] = missingMap[label] or {}
            missingMap[label][#missingMap[label] + 1] = m.name
        end
    end
    local chunks = {}
    if #notReady > 0 then
        PushChunk(chunks, "Not ready: " .. concat(notReady, ", "))
    end
    if #pending > 0 then
        PushChunk(chunks, "Pending: " .. concat(pending, ", "))
    end
    for i = 1, #CHECKS do
        local label = CHECKS[i].label
        local names = missingMap[label]
        if names and #names > 0 then
            PushChunk(chunks, "Missing " .. label .. ": " .. concat(names, ", "))
        end
    end
    for i = 1, #flagged do PushChunk(chunks, "Trinket: " .. flagged[i]) end
    if #chunks == 0 then
        SendGroup("Ready check: everyone ready, no missing food, flask, or buffs.")
        return
    end
    for i = 1, #chunks do
        SendGroup("Ready check: " .. chunks[i])
    end
end

local function EnsurePanel()
    if panel then
        return panel
    end
    panel = CreateFrame("Frame", "XiusFramesReadyCheck", _G.UIParent)
    panel:SetSize(PANEL_W, 220)
    panel:SetFrameStrata("DIALOG")
    panel:HookScript("OnHide", function() if checking then RC.Hide() end end)
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    if panel.SetUserPlaced then
        panel:SetUserPlaced(false)
    end
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnShow", function()
        if not dragging then
            ApplyPosition()
        end
    end)

    local bg = panel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(panel)
    bg:SetColorTexture(0.06, 0.06, 0.08, 0.94)
    PaintBorder(panel)

    local accent = panel:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -1)
    accent:SetHeight(2)
    accent:SetColorTexture(0.45, 0.36, 0.18, 1)

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -10)
    title:SetText("Ready Check")
    title:SetTextColor(1, 0.82, 0, 1)

    local close = CreateFrame("Button", nil, panel)
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -8)
    local closeText = close:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    closeText:SetPoint("CENTER")
    closeText:SetText("x")
    close:SetScript("OnClick", function()
        RC.Hide()
    end)

    local report = CreateFrame("Button", nil, panel)
    report:SetSize(72, 20)
    report:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 8)
    local reportBg = report:CreateTexture(nil, "BACKGROUND")
    reportBg:SetAllPoints(report)
    reportBg:SetColorTexture(0.16, 0.13, 0.08, 0.95)
    local reportText = report:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    reportText:SetPoint("CENTER")
    reportText:SetText("Report")
    report:SetScript("OnClick", function()
        RC.Report()
    end)
    report:SetScript("OnEnter", function(self)
        if _G.GameTooltip then
            _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
            _G.GameTooltip:SetText("Report missing buffs", 1, 0.82, 0)
            _G.GameTooltip:AddLine("Posts who is not ready and who is missing food, flask, or raid buffs. Sends only when you click.", 0.85, 0.85, 0.85, true)
            _G.GameTooltip:Show()
        end
    end)
    report:SetScript("OnLeave", function()
        if _G.GameTooltip then
            _G.GameTooltip:Hide()
        end
    end)

    local note = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 12, 12)
    note:SetPoint("RIGHT", report, "LEFT", -8, 0)
    note:SetJustifyH("LEFT")
    panel.note = note

    for i = 1, MAX_ROWS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -32 - (i - 1) * ROW_H)
        row:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
        local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        name:SetPoint("LEFT", row, "LEFT", 0, 0)
        name:SetWidth(120)
        name:SetJustifyH("LEFT")
        row.name = name
        local status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        status:SetPoint("LEFT", name, "RIGHT", 4, 0)
        status:SetWidth(70)
        status:SetJustifyH("LEFT")
        row.status = status
        local miss = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        miss:SetPoint("LEFT", status, "RIGHT", 4, 0)
        miss:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        miss:SetJustifyH("LEFT")
        row.miss = miss
        row:Hide()
        rows[i] = row
    end
    panel:Hide()
    ApplyPosition()
    _G.XiusCore.Mover:BindHUD("ReadyCheck", panel, {
        label = "Ready Check", legacyPos = DB().readyPos,
        defaultPoint = "TOPLEFT", defaultRelativePoint = "CENTER", defaultX = 70, defaultY = 190,
        onStart = function() dragging = true end,
        onStop = function(f)
            if f.SetUserPlaced then f:SetUserPlaced(false) end
            dragging = false
        end,
        onSave = SavePos,
        onReset = function() DB().readyPos = nil end,
    })
    return panel
end

function RC.Refresh(changed)
    if changed ~= RC.dirtyUnits then changed = nil end
    if not Enabled() then
        RC.Hide()
        return
    end
    EnsurePanel()
    RefreshMembers(changed)
    local shown = min(MAX_ROWS, #members)
    for i = 1, MAX_ROWS do
        local row = rows[i]
        local m = members[i]
        if changed and (not m or not changed[m.unit]) then
            -- Unaffected rows keep their current text and visibility.
        elseif m and i <= shown then
            local r, g, b = ClassColor(m.class)
            row.name:SetText(m.name)
            row.name:SetTextColor(r, g, b, 1)
            row.status:SetText(STATUS_TEXT[m.status] or "Pending")
            if m.status == "ready" then
                row.status:SetTextColor(0.35, 0.85, 0.40, 1)
            elseif m.status == "notready" then
                row.status:SetTextColor(0.95, 0.30, 0.25, 1)
            else
                row.status:SetTextColor(0.85, 0.75, 0.35, 1)
            end
            local warning = m.hidden and "Buffs hidden" or m.unread and "Can't read buffs" or concat(m.missing, ", ")
            local gear = TrinketsFor(m)
            if gear and #gear > 0 then
                warning = (warning ~= "" and warning .. " | " or "") .. "Trinket: " .. concat(gear, ", ")
            end
            row.miss:SetText(warning)
            row:Show()
        else
            row:Hide()
        end
    end
    local note = "Click Report to post who is missing what."
    if AurasHidden() then
        note = "Buffs are hidden by the game right now."
    end
    panel.note:SetText(note)
    panel:SetHeight(max(120, 56 + shown * ROW_H + 28))
    panel:Show()
end

local dirtyUnits = {}
RC.dirtyUnits = dirtyUnits
local function FlushUnits()
    RC.pendingUnits = false
    if checking and next(dirtyUnits) then RC.Refresh(dirtyUnits) end
    Fn.Wipe(dirtyUnits)
end

local function UnitChanged(_, token)
    if not checking then return end
    local unit = Fn.SafeString(token)
    if not unit or not (unit == "player" or unit:find("^party") or unit:find("^raid")) then return end
    dirtyUnits[unit] = true
    if RC.pendingUnits then return end
    RC.pendingUnits = true
    if C_Timer and C_Timer.After then C_Timer.After(0.05, FlushUnits) else FlushUnits() end
end

local queue, requested = {}, {}
local active, sending, timeout
local function InspectBlocked()
    if InCombatLockdown and Fn.SafeBool(InCombatLockdown(), true) then return true end
    local frame = _G.InspectFrame
    return frame and frame.IsShown and Fn.SafeBool(frame:IsShown(), true)
end

local function ReleaseInspect()
    if timeout then
        timeout:Cancel()
        timeout = nil
    end
    local owns = active ~= nil
    active = nil
    if owns and not InspectBlocked() and ClearInspectPlayer then pcall(ClearInspectPlayer) end
end

local function CancelInspection()
    Fn.Wipe(queue)
    ReleaseInspect()
end

local function AdvanceInspection()
    if not checking or not Enabled() or DB().readyTrinkets == false or InspectBlocked() then
        CancelInspection()
        return
    end
    if active or not (NotifyInspect and CanInspect and C_Timer and C_Timer.NewTimer) then return end
    while #queue > 0 do
        local unit = table.remove(queue, 1)
        local guid = InspectGUID(unit)
        local ok, allowed = pcall(CanInspect, unit)
        if guid and not requested[guid] and ok and Fn.SafeBool(allowed, false) then
            requested[guid] = true
            local request = { unit = unit, guid = guid }
            active, sending = request, true
            local sent = pcall(NotifyInspect, unit)
            sending = false
            if sent and active == request then
                timeout = C_Timer.NewTimer(0.8, function()
                    if active ~= request then return end
                    ReleaseInspect()
                    AdvanceInspection()
                end)
                return
            end
            active = nil
        end
    end
end

local function QueueInspection()
    if DB().readyTrinkets == false or InspectBlocked() then return end
    Fn.Wipe(queue)
    local player = InspectGUID("player")
    for i = 1, #members do
        local unit = members[i].unit
        local guid = InspectGUID(unit)
        if members[i].connected and unit ~= "player" and guid and guid ~= player and not requested[guid] then
            queue[#queue + 1] = unit
        end
    end
    AdvanceInspection()
end

local function InspectReady(rawGUID)
    local request = active
    if not request or request.received or Fn.SafeString(rawGUID) ~= request.guid then return end
    request.received = true
    if InspectBlocked() then
        CancelInspection()
        return
    end
    if InspectGUID(request.unit) == request.guid then
        local result = {}
        ReadTrinkets(request.unit, result)
        inspected[request.guid] = result
        UnitChanged(nil, request.unit)
    end
    -- Keep the request's timer as the throttle between successful inspections too.
end

function RC.UpdateTrinketSetting()
    if not checking then return end
    if DB().readyTrinkets == false then CancelInspection() end
    RC.Refresh()
    if DB().readyTrinkets ~= false then QueueInspection() end
end

local function BindAux()
    if auxOn or not eventFrame then
        return
    end
    local core = _G.XiusCore
    local ac = core and core.UseService and core:UseService("AuraCache")
    if ac and ac.GetUnitSnapshot and core.RegisterCallback then
        RC.auraCache = ac
        ac:EnableGroupAuras(RC)
        core:RegisterCallback("XIUS_UNIT_AURA_UPDATED", RC, UnitChanged)
    else
        pcall(eventFrame.RegisterEvent, eventFrame, "UNIT_AURA")
    end
    pcall(eventFrame.RegisterEvent, eventFrame, "GROUP_ROSTER_UPDATE")
    pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
    eventFrame:RegisterEvent("INSPECT_READY")
    eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
    eventFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    auxOn = true
end

local function UnbindAux()
    if not auxOn or not eventFrame then
        return
    end
    Fn.Wipe(dirtyUnits)
    if RC.auraCache then
        _G.XiusCore:UnregisterCallback("XIUS_UNIT_AURA_UPDATED", RC)
        RC.auraCache:DisableGroupAuras(RC)
        RC.auraCache = nil
    end
    pcall(eventFrame.UnregisterEvent, eventFrame, "UNIT_AURA")
    pcall(eventFrame.UnregisterEvent, eventFrame, "GROUP_ROSTER_UPDATE")
    pcall(eventFrame.UnregisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
    eventFrame:UnregisterEvent("INSPECT_READY")
    eventFrame:UnregisterEvent("PLAYER_REGEN_DISABLED")
    eventFrame:UnregisterEvent("PLAYER_EQUIPMENT_CHANGED")
    auxOn = false
end

function RC.Hide()
    checking = false
    CancelInspection()
    Fn.Wipe(inspected)
    hideAt = 0
    UnbindAux()
    if panel then
        panel:Hide()
    end
    if eventFrame then
        eventFrame:SetScript("OnUpdate", nil)
    end
end

local function StartHideTimer()
    local keep = DB().readyKeep or 8
    hideAt = GetTime() + max(2, keep)
    if eventFrame then
        eventFrame:SetScript("OnUpdate", function()
            if hideAt > 0 and GetTime() >= hideAt then
                RC.Hide()
            end
        end)
    end
end

function RC.Start(preview)
    if not Enabled() then
        return
    end
    CancelInspection()
    Fn.Wipe(inspected)
    Fn.Wipe(requested)
    checking = true
    hideAt = 0
    BindAux()
    if eventFrame then
        eventFrame:SetScript("OnUpdate", nil)
    end
    RC.Refresh()
    QueueInspection()
    if preview then
        StartHideTimer()
    end
end

function RC.Init()
    if RC.ready then
        return
    end
    RC.ready = true
    eventFrame = CreateFrame("Frame")
    if NotifyInspect and hooksecurefunc then
        hooksecurefunc("NotifyInspect", function()
            if active and not sending then
                active = nil
                CancelInspection()
            end
        end)
    end
    pcall(eventFrame.RegisterEvent, eventFrame, "READY_CHECK")
    pcall(eventFrame.RegisterEvent, eventFrame, "READY_CHECK_CONFIRM")
    pcall(eventFrame.RegisterEvent, eventFrame, "READY_CHECK_FINISHED")
    eventFrame:SetScript("OnEvent", function(_, event, unit)
        if event == "PLAYER_REGEN_DISABLED" then
            CancelInspection()
            return
        end
        if not Enabled() then
            if checking then RC.Hide() end
            return
        end
        if event == "INSPECT_READY" then
            InspectReady(unit)
        elseif event == "PLAYER_EQUIPMENT_CHANGED" then
            UnitChanged(nil, "player")
        elseif event == "READY_CHECK" then
            RC.Start(false)
        elseif event == "READY_CHECK_CONFIRM" then
            if checking then
                RC.Refresh()
            end
        elseif event == "READY_CHECK_FINISHED" then
            if checking then
                RC.Refresh()
                StartHideTimer()
            end
        elseif checking and (event == "UNIT_AURA" or event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_REGEN_ENABLED") then
            if event == "UNIT_AURA" then
                return UnitChanged(nil, unit)
            end
            RC.Refresh()
            QueueInspection()
        end
    end)
end

RC.CHECKS = CHECKS
