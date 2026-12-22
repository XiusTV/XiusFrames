--[[
    Xius Frames — Secure Party/Raid/Tank/Pet Headers, Unit Bar Visuals, and Test Mode.
    Zero BackdropTemplate usage; all secure mutations are strictly deferred out of combat.
]]

local _, ns = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local pcall = pcall
local floor = math.floor
local min = math.min
local max = math.max
local format = string.format
local sub = string.sub
local CreateFrame = CreateFrame
local UnitExists = UnitExists
local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax
local UnitPower = UnitPower
local UnitPowerMax = UnitPowerMax
local UnitPowerType = UnitPowerType
local UnitName = UnitName
local UnitClass = UnitClass
local UnitIsDead = UnitIsDead
local UnitIsGhost = UnitIsGhost
local UnitIsConnected = UnitIsConnected
local UnitInRange = UnitInRange
local UnitThreatSituation = UnitThreatSituation
local UnitGetIncomingHeals = UnitGetIncomingHeals
local UnitGetTotalAbsorbs = UnitGetTotalAbsorbs
local UnitGroupRolesAssigned = UnitGroupRolesAssigned
local GetRaidTargetIndex = GetRaidTargetIndex
local GetReadyCheckStatus = GetReadyCheckStatus
local UnitHasIncomingResurrection = UnitHasIncomingResurrection
local SetRaidTargetIconTexture = SetRaidTargetIconTexture
local RegisterStateDriver = RegisterStateDriver

local Const = ns.Const
local State = ns.State
local Fn = ns.Fn
local CC = ns.ClickCast
local Auras = ns.Auras
local Frames = ns.Frames

local BAR_TEXTURES = {
    bantobar = "Interface\\AddOns\\XiusFrames\\Media\\BantoBar",
    blizzard = "Interface\\TargetingFrame\\UI-StatusBar",
}
local ROLE_TEX = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"

local function GetBarTexture()
    local key = Fn.DB().barTexture or "bantobar"
    return BAR_TEXTURES[key] or BAR_TEXTURES.bantobar
end

local ROLE_COORDS = {
    TANK    = { 0, 19/64, 22/64, 41/64 },
    HEALER  = { 20/64, 39/64, 1/64, 20/64 },
    DAMAGER = { 20/64, 39/64, 22/64, 41/64 },
}

local function CreateEdgeBorder(parent, thickness, layer, subLevel)
    local edges = {}
    local t = thickness or 1
    for i = 1, 4 do
        edges[i] = parent:CreateTexture(nil, layer or "OVERLAY", nil, subLevel or 1)
    end
    edges[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    edges[1]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    edges[1]:SetHeight(t)
    edges[2]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    edges[2]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    edges[2]:SetHeight(t)
    edges[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    edges[3]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    edges[3]:SetWidth(t)
    edges[4]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    edges[4]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    edges[4]:SetWidth(t)
    return edges
end

local function SetEdgesColor(edges, r, g, b, a, shown)
    for i = 1, #edges do
        edges[i]:SetColorTexture(r, g, b, a)
        if shown then
            edges[i]:Show()
        else
            edges[i]:Hide()
        end
    end
end

local function ClassColor(classFile)
    local colors = _G.CUSTOM_CLASS_COLORS or _G.RAID_CLASS_COLORS
    local c = classFile and colors and colors[classFile]
    if c then
        return c.r, c.g, c.b
    end
    return 0.45, 0.72, 0.45
end

local function HealthGradient(pct)
    if pct >= 0.5 then
        local t = (1 - pct) * 2
        return 0.15 + 0.85 * t, 0.82, 0.18
    else
        local t = pct * 2
        return 0.92, 0.15 + 0.67 * t, 0.14
    end
end

local function ShortNumber(n)
    if n >= 1000000 then
        return format("%.1fm", n / 1000000)
    elseif n >= 1000 then
        return format("%.1fk", n / 1000)
    end
    return tostring(floor(n + 0.5))
end

local function FormatHealth(hp, maxHp, mode)
    if mode == "none" or maxHp <= 0 then
        return ""
    elseif mode == "percent" then
        return format("%d%%", floor((hp / maxHp) * 100 + 0.5))
    elseif mode == "deficit" then
        local diff = maxHp - hp
        if diff <= 0 then
            return ""
        end
        return "-" .. ShortNumber(diff)
    elseif mode == "current" then
        return ShortNumber(hp)
    end
    return ""
end

local function FormatUnitName(name, limit, nameMode)
    if not name or name == "" then
        return ""
    end
    name = name:match("^([^%-]+)") or name
    if nameMode ~= "full" then
        local first = name:match("^(%S+)")
        if first and first ~= "" then
            name = first
        end
    end
    limit = limit or 16
    if #name <= limit then
        return name
    end
    return sub(name, 1, max(1, limit)) .. "..."
end

---------------------------------------------------------------------------
-- Unit Button Visual Builder
---------------------------------------------------------------------------

function Frames.SetupUnitButton(btn, isMock)
    if btn._xiusBuilt then
        return
    end
    btn._xiusBuilt = true
    local db = Fn.DB()

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(btn)
    bg:SetColorTexture(0.06, 0.065, 0.08, 0.94)
    btn.bg = bg

    local barTex = GetBarTexture()
    local health = CreateFrame("StatusBar", nil, btn)
    health:SetStatusBarTexture(barTex)
    health:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    health:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, db.showPowerBar and (db.powerHeight + 2) or 1)
    health:SetMinMaxValues(0, 1)
    health:SetValue(1)
    btn.health = health

    local healPred = health:CreateTexture(nil, "ARTWORK", nil, 1)
    healPred:SetTexture(barTex)
    healPred:SetVertexColor(0.25, 0.92, 0.45, 0.48)
    healPred:Hide()
    btn.healPred = healPred

    local absorb = health:CreateTexture(nil, "ARTWORK", nil, 2)
    absorb:SetTexture(barTex)
    absorb:SetVertexColor(0.45, 0.85, 1.00, 0.55)
    absorb:Hide()
    btn.absorb = absorb

    local power = CreateFrame("StatusBar", nil, btn)
    power:SetStatusBarTexture(barTex)
    power:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 1, 1)
    power:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    power:SetHeight(db.powerHeight or 5)
    power:SetMinMaxValues(0, 1)
    power:SetValue(1)
    btn.power = power

    local altPower = CreateFrame("StatusBar", nil, btn)
    altPower:SetStatusBarTexture(barTex)
    altPower:SetPoint("BOTTOMLEFT", power, "TOPLEFT", 0, 1)
    altPower:SetPoint("BOTTOMRIGHT", power, "TOPRIGHT", 0, 1)
    altPower:SetHeight(max(3, floor((db.powerHeight or 5) * 0.8)))
    altPower:SetMinMaxValues(0, 1)
    altPower:SetValue(1)
    altPower:SetStatusBarColor(0.15, 0.45, 0.95, 1)
    altPower:Hide()
    btn.altPower = altPower

    local overlay = CreateFrame("Frame", nil, btn)
    overlay:SetAllPoints(btn)
    overlay:SetFrameLevel((btn:GetFrameLevel() or 1) + 4)
    btn.overlay = overlay

    local nameText = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameText:SetPoint("LEFT", health, "LEFT", 2, 0)
    nameText:SetPoint("RIGHT", health, "RIGHT", -2, 0)
    nameText:SetJustifyH("CENTER")
    if nameText.SetWordWrap then
        nameText:SetWordWrap(false)
    end
    if nameText.SetMaxLines then
        nameText:SetMaxLines(1)
    end
    nameText:SetShadowOffset(1, -1)
    nameText:SetShadowColor(0, 0, 0, 1)
    btn.nameText = nameText

    local hpText = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hpText:SetPoint("BOTTOMLEFT", health, "BOTTOMLEFT", 2, 1)
    hpText:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", -2, 1)
    hpText:SetJustifyH("CENTER")
    if hpText.SetWordWrap then
        hpText:SetWordWrap(false)
    end
    hpText:SetShadowOffset(1, -1)
    hpText:SetShadowColor(0, 0, 0, 1)
    btn.hpText = hpText

    local roleIcon = overlay:CreateTexture(nil, "OVERLAY", nil, 5)
    roleIcon:SetSize(13, 13)
    roleIcon:SetPoint("CENTER", overlay, "TOPLEFT", 2, -2)
    roleIcon:SetTexture(ROLE_TEX)
    roleIcon:Hide()
    btn.roleIcon = roleIcon

    local raidIcon = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
    raidIcon:SetSize(14, 14)
    raidIcon:SetPoint("TOP", overlay, "TOP", 0, 4)
    raidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    raidIcon:Hide()
    btn.raidIcon = raidIcon

    local readyIcon = overlay:CreateTexture(nil, "OVERLAY", nil, 4)
    readyIcon:SetSize(18, 18)
    readyIcon:SetPoint("CENTER", overlay, "CENTER", 0, 0)
    readyIcon:Hide()
    btn.readyIcon = readyIcon

    local rezIcon = overlay:CreateTexture(nil, "OVERLAY", nil, 4)
    rezIcon:SetSize(16, 16)
    rezIcon:SetPoint("CENTER", overlay, "CENTER", 0, 0)
    rezIcon:SetTexture("Interface\\RaidFrame\\Raid-Icon-Rez")
    rezIcon:Hide()
    btn.rezIcon = rezIcon

    btn.baseEdges = CreateEdgeBorder(overlay, 1, "BORDER", 0)
    SetEdgesColor(btn.baseEdges, 0.14, 0.14, 0.16, 0.95, true)

    btn.aggroEdges = CreateEdgeBorder(overlay, 2, "OVERLAY", 2)
    SetEdgesColor(btn.aggroEdges, 1, 0.18, 0.12, 0.95, false)

    btn.dispelEdges = CreateEdgeBorder(overlay, 2, "OVERLAY", 3)
    SetEdgesColor(btn.dispelEdges, 0.2, 0.6, 1, 0.95, false)

    local hl = overlay:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(overlay)
    hl:SetColorTexture(1, 1, 1, 0.12)

    Auras.InitButton(btn)

    if not isMock then
        btn:EnableMouse(true)
        btn:SetScript("OnEnter", function(self)
            local cfg = Fn.DB()
            if not cfg.combatTooltip and Fn.IsCombatLocked() then
                return
            end
            local unit = (type(_G.SecureButton_GetUnit) == "function" and _G.SecureButton_GetUnit(self))
                or self:GetAttribute("unit") or self.unit
            if not (unit and UnitExists and UnitExists(unit)) then
                return
            end
            self.unit = unit
            if type(_G.UnitFrame_OnEnter) == "function" then
                pcall(_G.UnitFrame_OnEnter, self)
            elseif _G.GameTooltip then
                if _G.GameTooltip_SetDefaultAnchor then
                    _G.GameTooltip_SetDefaultAnchor(_G.GameTooltip, self)
                else
                    _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                end
                pcall(_G.GameTooltip.SetUnit, _G.GameTooltip, unit)
                _G.GameTooltip:Show()
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if type(_G.UnitFrame_OnLeave) == "function" then
                pcall(_G.UnitFrame_OnLeave, self)
            elseif _G.GameTooltip then
                _G.GameTooltip:Hide()
            end
        end)
        btn:HookScript("OnAttributeChanged", function(self, name)
            if name == "unit" then
                Frames.UpdateUnit(self)
            end
        end)
        State.unitButtons[btn] = true
        CC.ApplyToButton(btn)
    else
        btn:EnableMouse(true)
        btn:SetScript("OnEnter", function(self)
            local m = self._mockData
            if not (m and _G.GameTooltip) then
                return
            end
            if _G.GameTooltip_SetDefaultAnchor then
                _G.GameTooltip_SetDefaultAnchor(_G.GameTooltip, self)
            else
                _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            end
            local cr, cg, cb = ClassColor(m.class)
            _G.GameTooltip:SetText(m.name or "Unit", cr, cg, cb)
            _G.GameTooltip:AddLine(format("Level 60 %s (%s)", m.class or "", m.role or ""), 0.85, 0.85, 0.85)
            _G.GameTooltip:AddLine(m.dead and "Status: Dead" or format("Health: %d%%", floor((m.hp or 1) * 100 + 0.5)), 0.7, 0.9, 0.7)
            _G.GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function()
            if _G.GameTooltip then
                _G.GameTooltip:Hide()
            end
        end)
    end
end

local function ApplyButtonBarLayout(btn, showAltPower)
    local db = Fn.DB()
    local w = db.width or 96
    local h = db.height or 44
    local ph = db.showPowerBar and (db.powerHeight or 5) or 0
    local ah = (ph > 0 and showAltPower) and max(3, floor(ph * 0.8)) or 0
    local totalPowerH = ph + (ah > 0 and (ah + 1) or 0)
    local barTex = GetBarTexture()
    if btn._appliedBarTex ~= barTex then
        btn._appliedBarTex = barTex
        btn.health:SetStatusBarTexture(barTex)
        btn.power:SetStatusBarTexture(barTex)
        if btn.altPower then
            btn.altPower:SetStatusBarTexture(barTex)
        end
        btn.healPred:SetTexture(barTex)
        btn.absorb:SetTexture(barTex)
    end
    btn.health:ClearAllPoints()
    btn.health:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    btn.health:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, totalPowerH > 0 and (totalPowerH + 2) or 1)
    if ph > 0 then
        btn.power:SetHeight(ph)
        btn.power:Show()
    else
        btn.power:Hide()
    end
    if btn.altPower then
        if ah > 0 then
            btn.altPower:SetHeight(ah)
            btn.altPower:Show()
        else
            btn.altPower:Hide()
        end
    end
    -- Apply user-configured Name and Health font sizes.
    local nameSize = max(7, min(18, floor((db.nameFontSize or 10) + 0.5)))
    local hpSize = max(7, min(16, floor((db.hpFontSize or 9) + 0.5)))
    local fontPath = (btn.nameText and btn.nameText.GetFont and btn.nameText:GetFont()) or "Fonts\\FRIZQT__.TTF"
    if btn.nameText and btn.nameText.SetFont then
        pcall(btn.nameText.SetFont, btn.nameText, fontPath, nameSize, "")
    end
    if btn.hpText and btn.hpText.SetFont then
        pcall(btn.hpText.SetFont, btn.hpText, fontPath, hpSize, "")
    end
    local roleSize = (w < 68 or h < 28) and 11 or 13
    if btn.roleIcon then
        btn.roleIcon:SetSize(roleSize, roleSize)
        btn.roleIcon:ClearAllPoints()
        btn.roleIcon:SetPoint("CENTER", btn.overlay, "TOPLEFT", 2, -2)
    end
    local hasHpLine = (db.healthText ~= "none")
    local nameY = hasHpLine and 4 or 0
    btn.nameText:ClearAllPoints()
    btn.nameText:SetPoint("LEFT", btn.health, "LEFT", 2, nameY)
    btn.nameText:SetPoint("RIGHT", btn.health, "RIGHT", -2, nameY)
    btn.hpText:ClearAllPoints()
    btn.hpText:SetPoint("BOTTOMLEFT", btn.health, "BOTTOMLEFT", 2, 1)
    btn.hpText:SetPoint("BOTTOMRIGHT", btn.health, "BOTTOMRIGHT", -2, 1)
end

---------------------------------------------------------------------------
-- Live Unit Update
---------------------------------------------------------------------------

function Frames.UpdateUnit(btn, skipAuras)
    if not btn or not btn._xiusBuilt then
        return
    end
    local unit = (type(_G.SecureButton_GetUnit) == "function" and _G.SecureButton_GetUnit(btn))
        or (btn.GetAttribute and btn:GetAttribute("unit"))
    if not unit or not (UnitExists and UnitExists(unit)) then
        return
    end
    btn.unit = unit
    local db = Fn.DB()
    ApplyButtonBarLayout(btn)

    local okH, rawHp = pcall(UnitHealth, unit)
    local okM, rawMaxHp = pcall(UnitHealthMax, unit)
    local hp = okH and Fn.SafeNumber(rawHp, nil) or nil
    local maxHp = okM and Fn.SafeNumber(rawMaxHp, nil) or nil
    local hasPlainHp = (hp ~= nil and maxHp ~= nil and maxHp > 0)
    local pct = hasPlainHp and max(0, min(1, hp / maxHp)) or 1

    local okC, _, classFile = pcall(UnitClass, unit)
    classFile = okC and Fn.SafeString(classFile) or nil
    local cr, cg, cb = ClassColor(classFile)

    local okConn, connected = pcall(UnitIsConnected, unit)
    connected = (not okConn) or Fn.SafeBool(connected, true)
    local okDead, dead = pcall(UnitIsDead, unit)
    dead = okDead and Fn.SafeBool(dead, false) or false
    local okGhost, ghost = pcall(UnitIsGhost, unit)
    ghost = okGhost and Fn.SafeBool(ghost, false) or false

    if dead then
        btn.health:SetMinMaxValues(0, 1)
        btn.health:SetValue(0)
    elseif hasPlainHp then
        btn.health:SetMinMaxValues(0, maxHp)
        btn.health:SetValue(hp)
    elseif okH and okM and rawHp ~= nil and rawMaxHp ~= nil then
        -- Pass secret health values straight to C++ StatusBar without Lua math.
        pcall(btn.health.SetMinMaxValues, btn.health, 0, rawMaxHp)
        pcall(btn.health.SetValue, btn.health, rawHp)
    else
        btn.health:SetMinMaxValues(0, 1)
        btn.health:SetValue(1)
    end

    if not connected or dead or ghost then
        btn.health:SetStatusBarColor(0.28, 0.28, 0.30, 1)
    elseif db.colorMode == "dark" then
        btn.health:SetStatusBarColor(0.18, 0.20, 0.24, 1)
    elseif db.colorMode == "gradient" then
        local gr, gg, gb = HealthGradient(pct)
        btn.health:SetStatusBarColor(gr, gg, gb, 1)
    else
        btn.health:SetStatusBarColor(cr, cg, cb, 1)
    end

    -- Incoming Heals & Absorbs
    local barW = btn.health:GetWidth() or (db.width - 2)
    local fillX = barW * pct
    if hasPlainHp and db.showIncomingHeals and not dead and not ghost and type(UnitGetIncomingHeals) == "function" then
        local okI, inc = pcall(UnitGetIncomingHeals, unit)
        inc = (okI and Fn.SafeNumber(inc, 0)) or 0
        if inc > 0 then
            local incW = min(barW - fillX, barW * (inc / maxHp))
            if incW > 1 then
                btn.healPred:ClearAllPoints()
                btn.healPred:SetPoint("TOPLEFT", btn.health, "TOPLEFT", fillX, 0)
                btn.healPred:SetPoint("BOTTOMLEFT", btn.health, "BOTTOMLEFT", fillX, 0)
                btn.healPred:SetWidth(incW)
                btn.healPred:Show()
            else
                btn.healPred:Hide()
            end
        else
            btn.healPred:Hide()
        end
    else
        btn.healPred:Hide()
    end

    if hasPlainHp and db.showAbsorbs and not dead and not ghost and type(UnitGetTotalAbsorbs) == "function" then
        local okA, absVal = pcall(UnitGetTotalAbsorbs, unit)
        absVal = (okA and Fn.SafeNumber(absVal, 0)) or 0
        if absVal > 0 then
            local absW = min(barW, max(2, barW * (absVal / maxHp)))
            btn.absorb:ClearAllPoints()
            btn.absorb:SetPoint("TOPRIGHT", btn.health, "TOPRIGHT", 0, 0)
            btn.absorb:SetPoint("BOTTOMRIGHT", btn.health, "BOTTOMRIGHT", 0, 0)
            btn.absorb:SetWidth(absW)
            btn.absorb:Show()
        else
            btn.absorb:Hide()
        end
    else
        btn.absorb:Hide()
    end

    -- Power Bar (plus secondary Mana bar for Druids in Bear/Cat form)
    local showAltMana = false
    if db.showPowerBar then
        local okP, rawP = pcall(UnitPower, unit)
        local okPM, rawPM = pcall(UnitPowerMax, unit)
        local okPT, pType, pToken = pcall(UnitPowerType, unit)
        local pVal = okP and Fn.SafeNumber(rawP, nil) or nil
        local pMax = okPM and Fn.SafeNumber(rawPM, nil) or nil
        if pVal ~= nil and pMax ~= nil then
            if pMax <= 0 then pMax = 1 end
            btn.power:SetMinMaxValues(0, pMax)
            btn.power:SetValue(pVal)
        elseif okP and okPM and rawP ~= nil and rawPM ~= nil then
            pcall(btn.power.SetMinMaxValues, btn.power, 0, rawPM)
            pcall(btn.power.SetValue, btn.power, rawP)
        end
        local pTypeNum = okPT and Fn.SafeNumber(pType, nil) or nil
        local pColor = _G.PowerBarColor and ((okPT and pToken and _G.PowerBarColor[pToken]) or (pTypeNum and _G.PowerBarColor[pTypeNum]))
        if pColor then
            btn.power:SetStatusBarColor(pColor.r, pColor.g, pColor.b, 1)
        else
            btn.power:SetStatusBarColor(0.20, 0.45, 0.90, 1)
        end

        if db.showDruidMana ~= false and classFile == "DRUID" and pTypeNum and pTypeNum ~= 0 and btn.altPower then
            local okM2, rawM = pcall(UnitPower, unit, 0)
            local okMM2, rawMM = pcall(UnitPowerMax, unit, 0)
            local mVal = okM2 and Fn.SafeNumber(rawM, nil) or nil
            local mMax = okMM2 and Fn.SafeNumber(rawMM, nil) or nil
            if mVal ~= nil and mMax ~= nil and mMax > 0 then
                btn.altPower:SetMinMaxValues(0, mMax)
                btn.altPower:SetValue(mVal)
                showAltMana = true
            elseif okM2 and okMM2 and rawM ~= nil and rawMM ~= nil then
                pcall(btn.altPower.SetMinMaxValues, btn.altPower, 0, rawMM)
                pcall(btn.altPower.SetValue, btn.altPower, rawM)
                showAltMana = true
            end
        end
    end
    ApplyButtonBarLayout(btn, showAltMana)

    -- Name & Role Icon
    local okN, rawName = pcall(UnitName, unit)
    local dispName = FormatUnitName(okN and Fn.SafeString(rawName, unit) or unit, db.nameLength, db.nameMode)
    btn.nameText:SetText(dispName)
    if db.colorMode == "dark" then
        btn.nameText:SetTextColor(cr, cg, cb, 1)
    else
        btn.nameText:SetTextColor(1, 1, 1, 1)
    end

    local roleShown = false
    if db.showRoleIcon and type(UnitGroupRolesAssigned) == "function" then
        local okR, role = pcall(UnitGroupRolesAssigned, unit)
        role = okR and Fn.SafeString(role) or nil
        local coords = role and ROLE_COORDS[role]
        if coords then
            btn.roleIcon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
            btn.roleIcon:Show()
            roleShown = true
        end
    end
    if not roleShown then
        btn.roleIcon:Hide()
    end

    -- Status / Health Text
    if not connected then
        btn.hpText:SetText("OFFLINE")
        btn.hpText:SetTextColor(0.65, 0.65, 0.68, 1)
    elseif ghost then
        btn.hpText:SetText("GHOST")
        btn.hpText:SetTextColor(0.75, 0.78, 0.85, 1)
    elseif dead then
        btn.hpText:SetText("DEAD")
        btn.hpText:SetTextColor(0.95, 0.30, 0.25, 1)
    elseif hasPlainHp then
        btn.hpText:SetText(FormatHealth(hp, maxHp, db.healthText))
        btn.hpText:SetTextColor(0.95, 0.95, 0.95, 0.92)
    else
        btn.hpText:SetText("")
    end

    -- Raid Mark
    if db.showRaidMark and type(GetRaidTargetIndex) == "function" then
        local okRT, mark = pcall(GetRaidTargetIndex, unit)
        mark = okRT and Fn.SafeNumber(mark) or nil
        if mark and mark >= 1 and mark <= 8 and SetRaidTargetIconTexture then
            pcall(SetRaidTargetIconTexture, btn.raidIcon, mark)
            btn.raidIcon:Show()
        else
            btn.raidIcon:Hide()
        end
    else
        btn.raidIcon:Hide()
    end

    -- Ready Check
    if db.showReadyCheck and type(GetReadyCheckStatus) == "function" then
        local okRC, rc = pcall(GetReadyCheckStatus, unit)
        rc = okRC and Fn.SafeString(rc) or nil
        if rc == "ready" then
            btn.readyIcon:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
            btn.readyIcon:Show()
        elseif rc == "notready" then
            btn.readyIcon:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
            btn.readyIcon:Show()
        elseif rc == "waiting" then
            btn.readyIcon:SetTexture("Interface\\RaidFrame\\ReadyCheck-Waiting")
            btn.readyIcon:Show()
        else
            btn.readyIcon:Hide()
        end
    else
        btn.readyIcon:Hide()
    end

    -- Incoming Rez
    if db.showRezIcon and type(UnitHasIncomingResurrection) == "function" then
        local okRZ, hasRez = pcall(UnitHasIncomingResurrection, unit)
        if okRZ and Fn.SafeBool(hasRez, false) then
            btn.rezIcon:Show()
        else
            btn.rezIcon:Hide()
        end
    else
        btn.rezIcon:Hide()
    end

    -- Aggro Glow
    Frames.UpdateThreat(btn, unit)

    -- Range Fade
    Frames.UpdateRange(btn, unit)

    -- Auras
    if not skipAuras then
        Auras.UpdateUnit(btn, unit)
    end
end

function Frames.UpdateThreat(btn, unit)
    local db = Fn.DB()
    unit = unit or (btn.GetAttribute and btn:GetAttribute("unit")) or btn.unit
    if db.showAggroGlow and unit and type(UnitThreatSituation) == "function" then
        local okT, threat = pcall(UnitThreatSituation, unit)
        threat = (okT and Fn.SafeNumber(threat, 0)) or 0
        if threat >= 3 then
            SetEdgesColor(btn.aggroEdges, 1.0, 0.15, 0.12, 0.95, true)
        elseif threat == 2 then
            SetEdgesColor(btn.aggroEdges, 1.0, 0.65, 0.10, 0.90, true)
        else
            SetEdgesColor(btn.aggroEdges, 1, 0.15, 0.12, 0, false)
        end
    else
        SetEdgesColor(btn.aggroEdges, 1, 0.15, 0.12, 0, false)
    end
end

local FRIENDLY_RANGE_SPELLS = {
    DRUID   = { "Healing Touch", "Rejuvenation", "Mark of the Wild" },
    PRIEST  = { "Flash Heal", "Lesser Heal", "Power Word: Fortitude" },
    PALADIN = { "Holy Light", "Flash of Light", "Blessing of Might" },
    SHAMAN  = { "Healing Wave", "Lesser Healing Wave", "Cure Poison" },
    MAGE    = { "Arcane Intellect", "Remove Lesser Curse" },
    WARLOCK = { "Unending Breath", "Detect Lesser Invisibility" },
}

local function IsUnitInFriendlyRange(unit)
    if _G.UnitIsUnit then
        local okSelf, isSelf = pcall(_G.UnitIsUnit, unit, "player")
        if okSelf and Fn.SafeBool(isSelf, false) then
            return true
        end
    end
    if UnitIsConnected then
        local okC, conn = pcall(UnitIsConnected, unit)
        if okC and Fn.SafeBool(conn, true) == false then
            return false
        end
    end
    if _G.UnitIsVisible then
        local okV, vis = pcall(_G.UnitIsVisible, unit)
        if okV and Fn.SafeBool(vis, true) == false then
            return false
        end
    end
    if type(UnitInRange) == "function" then
        local ok, inRange, checked = pcall(UnitInRange, unit)
        if ok then
            local c = Fn.SafeBool(checked, nil)
            local r = Fn.SafeBool(inRange, nil)
            if c == true and r ~= nil then
                return r
            end
        end
    end
    local spells = FRIENDLY_RANGE_SPELLS[Fn.PlayerClass()]
    if spells then
        for i = 1, #spells do
            local sp = spells[i]
            if _G.C_Spell and _G.C_Spell.IsSpellInRange then
                local okS, res = pcall(_G.C_Spell.IsSpellInRange, sp, unit)
                if okS then
                    local b = Fn.SafeBool(res, nil)
                    if b ~= nil then
                        return b
                    end
                end
            elseif _G.IsSpellInRange then
                local okS, res = pcall(_G.IsSpellInRange, sp, unit)
                if okS then
                    local n = Fn.SafeNumber(res, nil)
                    if n == 1 then
                        return true
                    elseif n == 0 then
                        return false
                    end
                end
            end
        end
    end
    if _G.CheckInteractDistance then
        local okD, near = pcall(_G.CheckInteractDistance, unit, 4)
        if okD then
            local b = Fn.SafeBool(near, nil)
            if b ~= nil then
                return b
            end
        end
    end
    return true
end

function Frames.UpdateRange(btn, unit)
    local db = Fn.DB()
    if not db.showRangeFade then
        btn:SetAlpha(1)
        return
    end
    unit = unit
        or (type(_G.SecureButton_GetUnit) == "function" and _G.SecureButton_GetUnit(btn))
        or (btn.GetAttribute and btn:GetAttribute("unit"))
        or btn.unit
    if not unit or unit == "player" then
        btn:SetAlpha(1)
        return
    end
    if IsUnitInFriendlyRange(unit) then
        btn:SetAlpha(1)
    else
        btn:SetAlpha(db.rangeAlpha or 0.40)
    end
end

function Frames.RefreshAllUnits()
    for btn in pairs(State.unitButtons) do
        if btn:IsShown() then
            Frames.UpdateUnit(btn)
        end
    end
end

---------------------------------------------------------------------------
-- Movers & Secure Group Headers
---------------------------------------------------------------------------

local function ApplyMoverPosition(mover)
    local db = Fn.DB()
    local pos = db[mover.anchorKey] or { point = "CENTER", x = 0, y = -160 }
    mover:ClearAllPoints()
    mover:SetPoint(pos.point or "CENTER", _G.UIParent, pos.point or "CENTER", pos.x or 0, pos.y or -160)
end

local function SaveMoverPos(mover, pt, x, y)
    if not (pt and x and y) then
        local p, _, _, px, py = mover:GetPoint(1)
        pt, x, y = p, px, py
    end
    if pt and type(x) == "number" and type(y) == "number" then
        Fn.DB()[mover.anchorKey] = { point = pt, x = floor(x + 0.5), y = floor(y + 0.5) }
    end
end

local function CreateMover(key, label, anchorKey)
    local mover = CreateFrame("Frame", "XiusFramesMover_" .. key, _G.UIParent)
    mover:SetSize(180, 22)
    mover:SetFrameStrata("MEDIUM")
    mover:SetClampedToScreen(true)
    mover:SetMovable(true)
    mover:EnableMouse(false)

    local handle = CreateFrame("Frame", nil, mover)
    handle:SetAllPoints(mover)
    handle:SetFrameStrata("DIALOG")
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    local bg = handle:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(handle)
    bg:SetColorTexture(0.10, 0.11, 0.14, 0.92)
    local edges = CreateEdgeBorder(handle, 1, "BORDER", 0)
    SetEdgesColor(edges, 0.95, 0.78, 0.28, 0.95, true)
    local text = handle:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("CENTER", handle, "CENTER", 0, 0)
    text:SetText(label .. " — Drag")
    text:SetTextColor(1, 0.84, 0.25, 1)

    handle:SetScript("OnDragStart", function()
        if not Fn.IsCombatLocked() then
            mover:StartMoving()
        end
    end)
    handle:SetScript("OnDragStop", function()
        mover:StopMovingOrSizing()
        SaveMoverPos(mover)
    end)

    handle:Hide()
    mover.handle = handle
    mover.anchorKey = anchorKey
    mover.defaultAnchor = Const.DEFAULTS[anchorKey] or { point = "CENTER", x = 0, y = -160 }
    State.movers[key] = mover

    -- Register with XiusCore's global Unlock / Grid / Arrow-Nudge mover system.
    local core = _G.XiusCore or _G.XiusUI
    if core and type(core.RegisterMover) == "function" then
        pcall(
            core.RegisterMover,
            core,
            "XiusFrames_" .. key,
            mover,
            label,
            function(unlocked)
                State.coreUnlocked = unlocked and true or false
                Frames.UpdateMovers()
            end,
            function()
                Fn.DB()[anchorKey] = Fn.DeepCopy(mover.defaultAnchor)
                ApplyMoverPosition(mover)
            end,
            function(_, pt, _, x, y)
                SaveMoverPos(mover, pt, x, y)
            end
        )
        if core.framesUnlocked then
            State.coreUnlocked = true
        end
    end
    return mover
end

function Frames.UpdateMovers()
    local db = Fn.DB()
    local core = _G.XiusCore or _G.XiusUI
    local coreUnlocked = State.coreUnlocked or (core and core.framesUnlocked == true)
    local unlocked = db.enabled ~= false and (db.locked == false or coreUnlocked)
    for key, mover in pairs(State.movers) do
        local showHandle = unlocked
        if key == "tanks" and not db.showTanks then showHandle = false end
        if key == "pets" and not db.showPets then showHandle = false end
        mover:EnableMouse(showHandle)
        mover.handle:SetShown(showHandle)
    end
end

local function GrowthConfig(growth)
    if growth == "DOWN_RIGHT" then
        return "TOP", "LEFT", 0, -1
    elseif growth == "LEFT_DOWN" then
        return "RIGHT", "TOP", -1, 0
    elseif growth == "UP_RIGHT" then
        return "BOTTOM", "LEFT", 0, 1
    end
    return "LEFT", "TOP", 1, 0
end

local function CreateSecureHeader(name, template, mover)
    local header = CreateFrame("Frame", name, mover, template)
    header:SetPoint("TOPLEFT", mover, "BOTTOMLEFT", 0, -2)
    header:SetAttribute("template", "SecureUnitButtonTemplate")
    local db = Fn.DB()
    local w = db.width or 96
    local h = db.height or 44
    header:SetAttribute("initialConfigFunction", format("self:SetWidth(%d); self:SetHeight(%d)", w, h))
    header:HookScript("OnEvent", function()
        Frames.ScanHeaderChildren(header)
    end)
    return header
end

function Frames.ScanHeaderChildren(header)
    if not header or not header.GetAttribute then
        return
    end
    local db = Fn.DB()
    local w = db.width or 96
    local h = db.height or 44
    local isPet = (header == State.headers.pets)
    local bh = isPet and max(24, floor(h * 0.72)) or h
    local i = 1
    while i <= 40 do
        local child = header:GetAttribute("child" .. i)
        if not child then
            break
        end
        if not child._xiusBuilt then
            if not Fn.IsCombatLocked() then
                child:SetSize(w, bh)
            end
            Frames.SetupUnitButton(child, false)
        end
        if child:IsShown() then
            Frames.UpdateUnit(child)
        end
        i = i + 1
    end
end

function Frames.ScanAllHeaders()
    for _, header in pairs(State.headers) do
        Frames.ScanHeaderChildren(header)
    end
end

local function ClearHeaderChildPoints(header)
    if not header or not header.GetAttribute then
        return
    end
    for i = 1, 40 do
        local child = header:GetAttribute("child" .. i)
        if not child then
            break
        end
        child:ClearAllPoints()
    end
end

function Frames.ApplyLayout()
    Frames.SyncUpdateTicker()
    Fn.RunOutOfCombat("layout", function()
        local db = Fn.DB()
        local enabled = db.enabled ~= false and not State.testMode
        local w = db.width or 96
        local h = db.height or 44
        local sp = db.spacing or 4
        local pt, colAnchor, xDir, yDir = GrowthConfig(db.growth)
        local scale = db.scale or 1.0

        for _, mover in pairs(State.movers) do
            ApplyMoverPosition(mover)
        end

        local main = State.headers.main
        if main then
            main:Hide()
            ClearHeaderChildPoints(main)
            main:SetScale(scale)
            main:SetAttribute("initialConfigFunction", format("self:SetWidth(%d); self:SetHeight(%d)", w, h))
            main:SetAttribute("showSolo", db.showSolo == true)
            main:SetAttribute("showParty", db.showParty == true)
            main:SetAttribute("showRaid", db.showRaid == true)
            main:SetAttribute("showPlayer", true)
            main:SetAttribute("point", pt)
            main:SetAttribute("xOffset", xDir * sp)
            main:SetAttribute("yOffset", yDir * sp)
            main:SetAttribute("groupBy", "GROUP")
            main:SetAttribute("groupingOrder", "1,2,3,4,5,6,7,8")
            main:SetAttribute("groupFilter", "1,2,3,4,5,6,7,8")
            main:SetAttribute("maxColumns", max(1, min(8, db.groupsPerRow or 5)))
            main:SetAttribute("unitsPerColumn", 5)
            main:SetAttribute("columnSpacing", sp)
            main:SetAttribute("columnAnchorPoint", colAnchor)
            main:SetAttribute("initial-width", w)
            main:SetAttribute("initial-height", h)
            if enabled then
                main:Show()
            end
        end

        local tanks = State.headers.tanks
        if tanks then
            tanks:Hide()
            ClearHeaderChildPoints(tanks)
            tanks:SetScale(scale)
            tanks:SetAttribute("initialConfigFunction", format("self:SetWidth(%d); self:SetHeight(%d)", w, h))
            tanks:SetAttribute("showSolo", false)
            tanks:SetAttribute("showParty", false)
            tanks:SetAttribute("showRaid", db.showTanks == true)
            tanks:SetAttribute("groupFilter", "MAINTANK")
            tanks:SetAttribute("point", "TOP")
            tanks:SetAttribute("yOffset", -sp)
            tanks:SetAttribute("initial-width", w)
            tanks:SetAttribute("initial-height", h)
            if enabled and db.showTanks == true then
                tanks:Show()
            end
        end

        local pets = State.headers.pets
        if pets then
            local petH = max(24, floor(h * 0.72))
            pets:Hide()
            ClearHeaderChildPoints(pets)
            pets:SetScale(scale)
            pets:SetAttribute("initialConfigFunction", format("self:SetWidth(%d); self:SetHeight(%d)", w, petH))
            pets:SetAttribute("showSolo", db.showPets == true and db.showSolo == true)
            pets:SetAttribute("showParty", db.showPets == true and db.showParty == true)
            pets:SetAttribute("showRaid", db.showPets == true and db.showRaid == true)
            pets:SetAttribute("point", "TOP")
            pets:SetAttribute("yOffset", -sp)
            pets:SetAttribute("initial-width", w)
            pets:SetAttribute("initial-height", petH)
            if enabled and db.showPets == true then
                pets:Show()
            end
        end

        Frames.ScanAllHeaders()
        for btn in pairs(State.unitButtons) do
            btn:SetSize(w, h)
            ApplyButtonBarLayout(btn)
        end
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0.1, Frames.ScanAllHeaders)
        end
    end)
end

---------------------------------------------------------------------------
-- Test Mode (Mock 5 / 25 / 40 Raid Preview)
---------------------------------------------------------------------------

local MOCK_ROSTER = {
    { name = "Aegis",    class = "WARRIOR", role = "TANK",    hp = 0.88, inc = 0.08, abs = 0.14, aggro = 3, mark = 8, rc = "ready",
      hots = { { icon = "Interface\\Icons\\Spell_Holy_Renew", rem = 9 }, { icon = "Interface\\Icons\\Spell_Nature_Rejuvenation", rem = 6 } } },
    { name = "Seraphina",class = "PRIEST",  role = "HEALER",  hp = 0.96, inc = 0.0,  abs = 0.0,  aggro = 0, mark = 0, rc = "ready",
      hots = { { icon = "Interface\\Icons\\Spell_Holy_PowerWordShield", rem = 12 } } },
    { name = "Thornwild",class = "DRUID",   role = "DAMAGER", hp = 0.62, inc = 0.18, abs = 0.0,  aggro = 0, mark = 0, rc = "ready",
      debuff = { icon = "Interface\\Icons\\Spell_Nature_NullifyPoison", dispel = "Poison", count = 2 } },
    { name = "Frostbite",class = "MAGE",    role = "DAMAGER", hp = 0.44, inc = 0.0,  abs = 0.18, aggro = 2, mark = 1, rc = "waiting",
      debuff = { icon = "Interface\\Icons\\Spell_Shadow_CurseOfSargeras", dispel = "Curse", count = 1 } },
    { name = "Vexx",     class = "ROGUE",   role = "DAMAGER", hp = 0.78, inc = 0.0,  abs = 0.0,  aggro = 0, mark = 0, rc = "ready",
      debuff = { icon = "Interface\\Icons\\Spell_Shadow_PlagueCloud", dispel = "Disease", count = 1 } },
    { name = "Sunblade", class = "PALADIN", role = "TANK",    hp = 0.92, inc = 0.0,  abs = 0.10, aggro = 0, mark = 4, rc = "ready",
      debuff = { icon = "Interface\\Icons\\Spell_Arcane_Blink", dispel = "Magic", count = 1 } },
    { name = "Stormcall",class = "SHAMAN",  role = "HEALER",  hp = 1.00, inc = 0.0,  abs = 0.0,  aggro = 0, mark = 0, rc = "ready" },
    { name = "Dreadlock",class = "WARLOCK", role = "DAMAGER", hp = 0.35, inc = 0.25, abs = 0.0,  aggro = 0, mark = 0, rc = "notready" },
    { name = "Swiftbow", class = "HUNTER",  role = "DAMAGER", hp = 0.00, inc = 0.0,  abs = 0.0,  aggro = 0, mark = 0, dead = true },
    { name = "Ironhide", class = "WARRIOR", role = "DAMAGER", hp = 0.81, inc = 0.0,  abs = 0.0,  aggro = 0, mark = 0, oor = true },
}

local testContainer
local testPool = {}

function Frames.RefreshTestMode()
    local db = Fn.DB()
    local mover = State.movers.main
    if not mover then
        return
    end
    if not State.testMode or db.enabled == false then
        if testContainer then
            testContainer:Hide()
        end
        Frames.ApplyLayout()
        return
    end
    if not Fn.IsCombatLocked() then
        if State.headers.main then State.headers.main:Hide() end
        if State.headers.tanks then State.headers.tanks:Hide() end
        if State.headers.pets then State.headers.pets:Hide() end
    end
    if not testContainer then
        testContainer = CreateFrame("Frame", "XiusFramesTestContainer", mover)
        testContainer:SetPoint("TOPLEFT", mover, "BOTTOMLEFT", 0, -2)
        testContainer:SetSize(1, 1)
    end
    local count = State.testSize or db.testSize or 5
    local cols = max(1, min(8, db.groupsPerRow or 5))
    local w = db.width or 96
    local h = db.height or 44
    local sp = db.spacing or 4
    testContainer:SetScale(db.scale or 1.0)
    testContainer:Show()

    for i = 1, max(count, #testPool) do
        local btn = testPool[i]
        if i <= count then
            if not btn then
                btn = CreateFrame("Button", nil, testContainer)
                Frames.SetupUnitButton(btn, true)
                testPool[i] = btn
            end
            local col = (i - 1) % cols
            local row = floor((i - 1) / cols)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", testContainer, "TOPLEFT", col * (w + sp), -row * (h + sp))
            btn:SetSize(w, h)
            ApplyButtonBarLayout(btn)

            local m = MOCK_ROSTER[((i - 1) % #MOCK_ROSTER) + 1]
            btn._mockData = m
            local mockAltMana = (db.showPowerBar ~= false and db.showDruidMana ~= false and m.class == "DRUID")
            ApplyButtonBarLayout(btn, mockAltMana)
            local cr, cg, cb = ClassColor(m.class)
            btn.health:SetMinMaxValues(0, 10000)
            btn.health:SetValue(m.dead and 0 or floor(m.hp * 10000))
            if m.dead then
                btn.health:SetStatusBarColor(0.28, 0.28, 0.30, 1)
            elseif db.colorMode == "dark" then
                btn.health:SetStatusBarColor(0.18, 0.20, 0.24, 1)
            elseif db.colorMode == "gradient" then
                local gr, gg, gb = HealthGradient(m.hp)
                btn.health:SetStatusBarColor(gr, gg, gb, 1)
            else
                btn.health:SetStatusBarColor(cr, cg, cb, 1)
            end

            local barW = w - 2
            if db.showIncomingHeals and not m.dead and m.inc and m.inc > 0 then
                local fx = barW * m.hp
                btn.healPred:ClearAllPoints()
                btn.healPred:SetPoint("TOPLEFT", btn.health, "TOPLEFT", fx, 0)
                btn.healPred:SetPoint("BOTTOMLEFT", btn.health, "BOTTOMLEFT", fx, 0)
                btn.healPred:SetWidth(min(barW - fx, barW * m.inc))
                btn.healPred:Show()
            else
                btn.healPred:Hide()
            end
            if db.showAbsorbs and not m.dead and m.abs and m.abs > 0 then
                btn.absorb:ClearAllPoints()
                btn.absorb:SetPoint("TOPRIGHT", btn.health, "TOPRIGHT", 0, 0)
                btn.absorb:SetPoint("BOTTOMRIGHT", btn.health, "BOTTOMRIGHT", 0, 0)
                btn.absorb:SetWidth(barW * m.abs)
                btn.absorb:Show()
            else
                btn.absorb:Hide()
            end

            btn.power:SetMinMaxValues(0, 100)
            if m.class == "WARRIOR" or m.class == "DRUID" then
                btn.power:SetValue(64)
                btn.power:SetStatusBarColor(0.95, 0.15, 0.15, 1)
            elseif m.class == "ROGUE" then
                btn.power:SetValue(80)
                btn.power:SetStatusBarColor(1.00, 0.92, 0.20, 1)
            else
                btn.power:SetValue(72)
                btn.power:SetStatusBarColor(0.20, 0.45, 0.90, 1)
            end
            if btn.altPower and mockAltMana then
                btn.altPower:SetMinMaxValues(0, 100)
                btn.altPower:SetValue(78)
            end

            local nameStr = count > 10 and (m.name .. i) or m.name
            btn.nameText:SetText(FormatUnitName(nameStr, db.nameLength, db.nameMode))
            if db.colorMode == "dark" then
                btn.nameText:SetTextColor(cr, cg, cb, 1)
            else
                btn.nameText:SetTextColor(1, 1, 1, 1)
            end

            local coords = db.showRoleIcon and ROLE_COORDS[m.role] or nil
            if coords then
                btn.roleIcon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
                btn.roleIcon:Show()
            else
                btn.roleIcon:Hide()
            end

            if m.dead then
                btn.hpText:SetText("DEAD")
                btn.hpText:SetTextColor(0.95, 0.30, 0.25, 1)
            else
                btn.hpText:SetText(FormatHealth(floor(m.hp * 10000), 10000, db.healthText))
                btn.hpText:SetTextColor(0.95, 0.95, 0.95, 0.92)
            end

            if db.showRaidMark and m.mark and m.mark > 0 and SetRaidTargetIconTexture then
                pcall(SetRaidTargetIconTexture, btn.raidIcon, m.mark)
                btn.raidIcon:Show()
            else
                btn.raidIcon:Hide()
            end

            if db.showReadyCheck and m.rc then
                local tex = m.rc == "ready" and "Interface\\RaidFrame\\ReadyCheck-Ready"
                    or (m.rc == "notready" and "Interface\\RaidFrame\\ReadyCheck-NotReady" or "Interface\\RaidFrame\\ReadyCheck-Waiting")
                btn.readyIcon:SetTexture(tex)
                btn.readyIcon:Show()
            else
                btn.readyIcon:Hide()
            end
            btn.rezIcon:Hide()

            if db.showAggroGlow and m.aggro and m.aggro >= 2 then
                if m.aggro >= 3 then
                    SetEdgesColor(btn.aggroEdges, 1, 0.15, 0.12, 0.95, true)
                else
                    SetEdgesColor(btn.aggroEdges, 1, 0.65, 0.10, 0.90, true)
                end
            else
                SetEdgesColor(btn.aggroEdges, 1, 0.15, 0.12, 0, false)
            end

            btn:SetAlpha((db.showRangeFade and m.oor) and (db.rangeAlpha or 0.40) or 1)
            Auras.ApplyMock(btn, m.hots, m.debuff)
            btn:Show()
        elseif btn then
            btn:Hide()
        end
    end
end

---------------------------------------------------------------------------
-- Init & Event Driver
---------------------------------------------------------------------------

local updateFrame

function Frames.Init()
    if State.headers.main then
        return
    end
    local mainMover = CreateMover("main", "Xius Frames - Party / Raid", "anchor")
    local tankMover = CreateMover("tanks", "Xius Frames - Main Tanks", "tankAnchor")
    local petMover  = CreateMover("pets", "Xius Frames - Pets", "petAnchor")

    State.headers.main  = CreateSecureHeader("XiusFramesRaidHeader", "SecureGroupHeaderTemplate", mainMover)
    State.headers.tanks = CreateSecureHeader("XiusFramesTankHeader", "SecureGroupHeaderTemplate", tankMover)
    State.headers.pets  = CreateSecureHeader("XiusFramesPetHeader", "SecureGroupPetHeaderTemplate", petMover)

    -- Frame-specific unit/aura/threat/ready-check events only; roster & combat
    -- events are subscribed via XiusCore's RosterBus and CombatGate.
    updateFrame = CreateFrame("Frame")
    local events = {
        "PLAYER_ENTERING_WORLD",
        "UNIT_HEALTH", "UNIT_HEALTH_FREQUENT", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER",
        "UNIT_DISPLAYPOWER", "UNIT_AURA", "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED",
        "UNIT_THREAT_SITUATION_UPDATE", "UNIT_NAME_UPDATE", "UNIT_CONNECTION",
        "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED",
        "RAID_TARGET_UPDATE", "INCOMING_RESURRECT_CHANGED",
    }
    for i = 1, #events do
        pcall(updateFrame.RegisterEvent, updateFrame, events[i])
    end

    updateFrame:SetScript("OnEvent", function(_, event, unit)
        if State.testMode or Fn.DB().enabled == false then
            return
        end
        if unit then
            unit = Fn.SafeString(unit)
            if not unit then
                return
            end
            for btn in pairs(State.unitButtons) do
                if btn:IsShown() and btn:GetAttribute("unit") == unit then
                    if event == "UNIT_AURA" then
                        Auras.UpdateUnit(btn, unit)
                    elseif event == "UNIT_THREAT_SITUATION_UPDATE" then
                        Frames.UpdateThreat(btn, unit)
                    else
                        Frames.UpdateUnit(btn, true)
                    end
                end
            end
        else
            Frames.RefreshAllUnits()
        end
    end)

    local acc = 0
    updateFrame:SetScript("OnUpdate", function(self, elapsed)
        if State.testMode or Fn.DB().enabled == false then
            self:Hide()
            return
        end
        acc = acc + (elapsed or 0)
        if acc < 0.25 then
            return
        end
        acc = 0
        for btn in pairs(State.unitButtons) do
            if btn:IsShown() then
                Frames.UpdateRange(btn)
            end
        end
    end)
    updateFrame:SetShown(not State.testMode and Fn.DB().enabled ~= false)
end

function Frames.SyncUpdateTicker()
    if updateFrame then
        updateFrame:SetShown(not State.testMode and Fn.DB().enabled ~= false)
    end
end
