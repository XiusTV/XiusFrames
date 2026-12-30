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
local members = {}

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
    local missing = {}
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

local function RefreshMembers()
    Fn.Wipe(members)
    local tokens = UnitTokenList()
    local hidden = AurasHidden()
    for i = 1, #tokens do
        local unit = tokens[i]
        if UnitExists and UnitExists(unit) then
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
            local auras = {}
            local unread = hidden or not connected or not visible
            if not unread then
                ScanAuras(unit, auras)
            end
            members[#members + 1] = {
                unit = unit,
                name = name or unit,
                class = classFile,
                status = status,
                hidden = hidden,
                unread = unread,
                auras = auras,
            }
        end
    end
    for i = 1, #members do
        members[i].missing = MissingFor(members[i])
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
    for i = 1, #members do
        local m = members[i]
        if m.status == "notready" then
            notReady[#notReady + 1] = m.name
        elseif m.status ~= "ready" then
            pending[#pending + 1] = m.name
        end
        local miss = m.missing or {}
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
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    if panel.SetUserPlaced then
        panel:SetUserPlaced(false)
    end
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", function(self)
        if not (InCombatLockdown and InCombatLockdown()) then
            dragging = true
            self:StartMoving()
        end
    end)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if self.SetUserPlaced then
            self:SetUserPlaced(false)
        end
        dragging = false
        SavePos()
    end)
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
    return panel
end

function RC.Refresh()
    if not Enabled() then
        RC.Hide()
        return
    end
    EnsurePanel()
    RefreshMembers()
    local shown = min(MAX_ROWS, #members)
    for i = 1, MAX_ROWS do
        local row = rows[i]
        local m = members[i]
        if m and i <= shown then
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
            if m.hidden then
                row.miss:SetText("Buffs hidden")
            elseif m.unread then
                row.miss:SetText("Can't read buffs")
            elseif m.missing and #m.missing > 0 then
                row.miss:SetText(concat(m.missing, ", "))
            else
                row.miss:SetText("")
            end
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

local function BindAux()
    if auxOn or not eventFrame then
        return
    end
    pcall(eventFrame.RegisterEvent, eventFrame, "UNIT_AURA")
    pcall(eventFrame.RegisterEvent, eventFrame, "GROUP_ROSTER_UPDATE")
    pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
    auxOn = true
end

local function UnbindAux()
    if not auxOn or not eventFrame then
        return
    end
    pcall(eventFrame.UnregisterEvent, eventFrame, "UNIT_AURA")
    pcall(eventFrame.UnregisterEvent, eventFrame, "GROUP_ROSTER_UPDATE")
    pcall(eventFrame.UnregisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
    auxOn = false
end

function RC.Hide()
    checking = false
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
    checking = true
    hideAt = 0
    BindAux()
    if eventFrame then
        eventFrame:SetScript("OnUpdate", nil)
    end
    RC.Refresh()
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
    pcall(eventFrame.RegisterEvent, eventFrame, "READY_CHECK")
    pcall(eventFrame.RegisterEvent, eventFrame, "READY_CHECK_CONFIRM")
    pcall(eventFrame.RegisterEvent, eventFrame, "READY_CHECK_FINISHED")
    eventFrame:SetScript("OnEvent", function(_, event, unit)
        if not Enabled() then
            return
        end
        if event == "READY_CHECK" then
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
                unit = Fn.SafeString(unit)
                if not unit or not (unit == "player" or unit:find("^party") or unit:find("^raid")) then
                    return
                end
            end
            RC.Refresh()
        end
    end)
end

RC.CHECKS = CHECKS
