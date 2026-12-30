--[[
    Xius Frames — HoT/Buff Tracking, Debuff Priority Icons, and Dispel-Type Border Highlighting.
    Guards every aura return against secret values.
]]

local _, ns = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local pcall = pcall
local lower = string.lower
local min = math.min
local max = math.max
local floor = math.floor
local CreateFrame = CreateFrame
local C_UnitAuras = C_UnitAuras
local C_Secrets = C_Secrets
local UnitAura = UnitAura

local Const = ns.Const
local Fn = ns.Fn
local Auras = ns.Auras

local trackedLookup = {}
local trackedDirty = true
local scratchHots = {}
local scratchDebuffs = {}
local scratchHotPool = {}
local scratchDebuffPool = {}
local scratchAuraRow = {}

function Auras.MarkDirty()
    trackedDirty = true
end

local function GetTrackedSet()
    if not trackedDirty then
        return trackedLookup
    end
    Fn.Wipe(trackedLookup)
    local db = Fn.DB()
    local list = db.trackedHots
    if type(list) == "table" then
        for i = 1, #list do
            local entry = list[i]
            if type(entry) == "string" and entry ~= "" then
                trackedLookup[lower(entry)] = i
            end
        end
    end
    trackedDirty = false
    return trackedLookup
end

local function AurasRestricted()
    local ac = Fn.Service("AuraCache")
    if ac and type(ac.AreAurasRestricted) == "function" then
        return ac:AreAurasRestricted()
    end
    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
        if ok and secret then
            return true
        end
    end
    return false
end

local function ReadAuraAtIndex(unit, index, filter)
    if C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
        local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, filter)
        data = ok and Fn.SafeTable(data) or nil
        if not data then
            return nil, false
        end
        scratchAuraRow.name = Fn.SafeString(data.name)
        scratchAuraRow.icon = Fn.SafeNumber(data.icon) or Fn.SafeString(data.icon)
        scratchAuraRow.count = Fn.SafeNumber(data.applications, 0) or 0
        scratchAuraRow.duration = Fn.SafeNumber(data.duration, 0) or 0
        scratchAuraRow.expires = Fn.SafeNumber(data.expirationTime, 0) or 0
        scratchAuraRow.dispel = Fn.SafeString(data.dispelName)
        scratchAuraRow.source = Fn.SafeString(data.sourceUnit)
        scratchAuraRow.spellID = Fn.SafeNumber(data.spellId)
        return scratchAuraRow, true
    end
    if type(UnitAura) == "function" then
        local ok, name, icon, count, dispel, duration, expires, source, _, _, spellID = pcall(UnitAura, unit, index, filter)
        if not ok or name == nil then
            return nil, false
        end
        name = Fn.SafeString(name)
        if not name then
            return nil, true
        end
        scratchAuraRow.name = name
        scratchAuraRow.icon = Fn.SafeNumber(icon) or Fn.SafeString(icon)
        scratchAuraRow.count = Fn.SafeNumber(count, 0) or 0
        scratchAuraRow.duration = Fn.SafeNumber(duration, 0) or 0
        scratchAuraRow.expires = Fn.SafeNumber(expires, 0) or 0
        scratchAuraRow.dispel = Fn.SafeString(dispel)
        scratchAuraRow.source = Fn.SafeString(source)
        scratchAuraRow.spellID = Fn.SafeNumber(spellID)
        return scratchAuraRow, true
    end
    return nil, false
end

local function AuraNumberSize()
    local size = Fn.DB().auraNumberSize or 8
    return max(6, min(14, floor(size + 0.5)))
end

local function StyleAuraNumber(fontString, size)
    if type(fontString) ~= "table" or type(fontString.SetFont) ~= "function" then
        return
    end
    pcall(fontString.SetFont, fontString, "Fonts\\FRIZQT__.TTF", size, "OUTLINE")
end

local function CanSetCooldown(cd)
    if not cd then
        return false
    end
    local restricted = _G.C_RestrictedActions
    if restricted and type(restricted.CheckAllowProtectedFunctions) == "function" then
        local ok, allowed = pcall(restricted.CheckAllowProtectedFunctions, cd, true)
        if ok and allowed == false then
            return false
        end
    end
    return true
end

local function StyleAuraIconNumbers(iconFrame)
    if not iconFrame then
        return
    end
    local size = AuraNumberSize()
    StyleAuraNumber(iconFrame.count, size)
    local cd = iconFrame.cd
    if cd and cd.GetCountdownFontString then
        local ok, countdown = pcall(cd.GetCountdownFontString, cd)
        if ok and type(countdown) == "table" then
            StyleAuraNumber(countdown, size)
        end
    end
end

local function CreateAuraIcon(parent, size)
    local iconFrame = CreateFrame("Frame", nil, parent)
    iconFrame:SetSize(size, size)

    local bg = iconFrame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(iconFrame)
    bg:SetColorTexture(0, 0, 0, 0.9)

    local tex = iconFrame:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", 1, -1)
    tex:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -1, 1)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    iconFrame.tex = tex

    local cd
    local ok = pcall(function()
        cd = CreateFrame("Cooldown", nil, iconFrame, "CooldownFrameTemplate")
    end)
    if ok and cd then
        cd:SetAllPoints(tex)
        cd:SetReverse(true)
        cd:SetDrawEdge(false)
        cd:SetHideCountdownNumbers(false)
        iconFrame.cd = cd
    end

    local count = iconFrame:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    count:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", 0, 0)
    count:SetJustifyH("RIGHT")
    iconFrame.count = count

    iconFrame.bg = bg
    StyleAuraIconNumbers(iconFrame)
    iconFrame:Hide()
    return iconFrame
end

function Auras.InitButton(btn)
    btn.hotIcons = {}
    btn.debuffIcons = {}
    for i = 1, 6 do
        local f = CreateAuraIcon(btn.overlay, 14)
        f:SetPoint("BOTTOMRIGHT", btn.overlay, "BOTTOMRIGHT", -2 - (i - 1) * 15, 2)
        btn.hotIcons[i] = f
    end
    for i = 1, 3 do
        local f = CreateAuraIcon(btn.overlay, 16)
        f:SetPoint("TOPRIGHT", btn.overlay, "TOPRIGHT", -2 - (i - 1) * 17, -2)
        btn.debuffIcons[i] = f
    end
end

local function ApplyIconVisual(slot, info, showTimer, borderColor)
    if not slot or not info then
        return
    end
    slot.tex:SetTexture(info.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    if borderColor then
        slot.bg:SetColorTexture(borderColor[1], borderColor[2], borderColor[3], 1)
    else
        slot.bg:SetColorTexture(0, 0, 0, 0.9)
    end
    if slot.cd then
        local duration = info.duration
        local expires = info.expires
        local canTime = showTimer and not Fn.IsSecret(duration) and not Fn.IsSecret(expires)
            and type(duration) == "number" and type(expires) == "number"
            and duration > 0 and expires > 0
        if canTime then
            if CanSetCooldown(slot.cd) then
                pcall(slot.cd.SetCooldown, slot.cd, expires - duration, duration)
                StyleAuraIconNumbers(slot)
            end
            slot.cd:Show()
        else
            slot.cd:Hide()
        end
    end
    StyleAuraIconNumbers(slot)
    if info.count and info.count > 1 then
        slot.count:SetText(tostring(info.count))
        slot.count:Show()
    else
        slot.count:Hide()
    end
    slot:Show()
end

local function SetDispelBorder(btn, dispelType)
    if not btn.dispelEdges then
        return
    end
    local db = Fn.DB()
    local color = dispelType and db.dispelGlow and db.dispelGlow[dispelType] and Const.DISPEL_COLORS[dispelType]
    for i = 1, #btn.dispelEdges do
        local edge = btn.dispelEdges[i]
        if color then
            edge:SetColorTexture(color[1], color[2], color[3], 0.95)
            edge:Show()
        else
            edge:Hide()
        end
    end
end

function Auras.ClearButton(btn)
    if btn.hotIcons then
        for i = 1, #btn.hotIcons do
            btn.hotIcons[i]:Hide()
        end
    end
    if btn.debuffIcons then
        for i = 1, #btn.debuffIcons do
            btn.debuffIcons[i]:Hide()
        end
    end
    SetDispelBorder(btn, nil)
end

function Auras.ApplyMock(btn, mockHots, mockDebuff)
    Auras.ClearButton(btn)
    local db = Fn.DB()
    local maxHots = min(6, max(0, db.maxHots or 4))
    if mockHots and btn.hotIcons then
        local now = _G.GetTime and _G.GetTime() or 0
        for i = 1, min(#mockHots, maxHots) do
            local m = mockHots[i]
            ApplyIconVisual(btn.hotIcons[i], {
                icon = m.icon,
                count = m.count or 0,
                duration = m.duration or 15,
                expires = now + (m.rem or 10),
            }, db.showHotTimers ~= false, nil)
        end
    end
    if mockDebuff and db.debuffMode ~= "none" and btn.debuffIcons then
        local col = Const.DISPEL_COLORS[mockDebuff.dispel]
        ApplyIconVisual(btn.debuffIcons[1], {
            icon = mockDebuff.icon,
            count = mockDebuff.count or 1,
            duration = 20,
            expires = (_G.GetTime and _G.GetTime() or 0) + 14,
        }, true, col)
        SetDispelBorder(btn, mockDebuff.dispel)
    end
end

local DISPEL_PRIORITY = { Magic = 4, Curse = 3, Disease = 2, Poison = 1 }

function Auras.UpdateUnit(btn, unit)
    if not btn or not unit then
        return
    end
    if AurasRestricted() then
        return
    end
    local db = Fn.DB()
    local tracked = GetTrackedSet()
    local maxHots = min(6, max(0, db.maxHots or 4))
    local maxDebuffs = min(3, max(0, db.maxDebuffs or 2))
    local showTimers = db.showHotTimers ~= false

    -- 1. Helpful HoTs / Buffs (pre-allocated scratch tables, zero per-event garbage)
    Fn.Wipe(scratchHots)
    local hotCount = 0
    if maxHots > 0 then
        for i = 1, 40 do
            local info, exists = ReadAuraAtIndex(unit, i, "HELPFUL")
            if not exists then
                break
            end
            if info and info.name then
                local rank = tracked[lower(info.name)]
                if rank then
                    hotCount = hotCount + 1
                    local row = scratchHotPool[hotCount]
                    if not row then
                        row = {}
                        scratchHotPool[hotCount] = row
                    end
                    row.icon = info.icon
                    row.count = info.count
                    row.duration = info.duration
                    row.expires = info.expires
                    row.rank = rank
                    row.mine = (info.source == "player")
                    scratchHots[hotCount] = row
                end
            end
        end
        if hotCount > 1 then
            table.sort(scratchHots, function(a, b)
                if a.mine ~= b.mine then
                    return a.mine
                end
                return a.rank < b.rank
            end)
        end
    end
    -- 2. Harmful Debuffs & Dispel Border (pre-allocated scratch tables)
    local mode = db.debuffMode or "dispellable"
    local canDispel = Const.CLASS_DISPEL_TYPES[Fn.PlayerClass()]
    Fn.Wipe(scratchDebuffs)
    local debuffCount = 0
    local bestDispelType = nil
    local bestDispelPri = 0

    if mode ~= "none" then
        for i = 1, 40 do
            local info, exists = ReadAuraAtIndex(unit, i, "HARMFUL")
            if not exists then
                break
            end
            if info and info.name then
                local dt = info.dispel
                local isKnownDispel = dt and Const.DISPEL_COLORS[dt] ~= nil
                local matchesClass = isKnownDispel and (not canDispel or canDispel[dt])
                if isKnownDispel and (mode == "all" or matchesClass) then
                    local pri = DISPEL_PRIORITY[dt] or 0
                    if pri > bestDispelPri and db.dispelGlow and db.dispelGlow[dt] then
                        bestDispelPri = pri
                        bestDispelType = dt
                    end
                end
                if mode == "all" or matchesClass then
                    debuffCount = debuffCount + 1
                    local row = scratchDebuffPool[debuffCount]
                    if not row then
                        row = {}
                        scratchDebuffPool[debuffCount] = row
                    end
                    row.icon = info.icon
                    row.count = info.count
                    row.duration = info.duration
                    row.expires = info.expires
                    row.dispel = dt
                    row.pri = isKnownDispel and (DISPEL_PRIORITY[dt] or 0) or -1
                    scratchDebuffs[debuffCount] = row
                end
            end
        end
        if debuffCount > 1 then
            table.sort(scratchDebuffs, function(a, b)
                return a.pri > b.pri
            end)
        end
    end

    local sig = tostring(hotCount) .. ":" .. tostring(debuffCount) .. ":" .. tostring(bestDispelType or "")
    for i = 1, hotCount do
        local row = scratchHots[i]
        sig = sig .. "|" .. tostring(row and row.icon or "") .. ":" .. tostring(row and row.count or "") .. ":" .. tostring(row and row.expires or "")
    end
    for i = 1, debuffCount do
        local row = scratchDebuffs[i]
        sig = sig .. "|" .. tostring(row and row.icon or "") .. ":" .. tostring(row and row.count or "") .. ":" .. tostring(row and row.expires or "")
    end
    if btn._auraSig == sig then
        return
    end
    btn._auraSig = sig

    for i = 1, #btn.hotIcons do
        local entry = i <= maxHots and scratchHots[i] or nil
        if entry then
            ApplyIconVisual(btn.hotIcons[i], entry, showTimers, nil)
        else
            btn.hotIcons[i]:Hide()
        end
    end
    for i = 1, #btn.debuffIcons do
        local entry = i <= maxDebuffs and scratchDebuffs[i] or nil
        if entry then
            local col = entry.dispel and Const.DISPEL_COLORS[entry.dispel]
            ApplyIconVisual(btn.debuffIcons[i], entry, true, col)
        else
            btn.debuffIcons[i]:Hide()
        end
    end
    SetDispelBorder(btn, bestDispelType)
end
