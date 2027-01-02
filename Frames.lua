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

-- Module-level reusable calculator for secret-safe incoming heals & absorb shields (Forever 1.60.1)
local healCalc = nil
local healCalcFailed = false

local function EnsureHealPredictionCalculator()
    if healCalc or healCalcFailed then
        return healCalc
    end
    local createFn = _G.CreateUnitHealPredictionCalculator
    if type(createFn) ~= "function" then
        healCalcFailed = true
        return nil
    end
    local ok, calc = pcall(createFn)
    if not ok or not calc or type(calc) == "string" then
        healCalcFailed = true
        return nil
    end
    local E = _G.Enum
    if type(E) == "table" then
        if E.UnitDamageAbsorbClampMode and calc.SetDamageAbsorbClampMode then
            pcall(calc.SetDamageAbsorbClampMode, calc, E.UnitDamageAbsorbClampMode.MaximumHealth)
        end
        if E.UnitHealAbsorbClampMode and calc.SetHealAbsorbClampMode then
            pcall(calc.SetHealAbsorbClampMode, calc, E.UnitHealAbsorbClampMode.CurrentHealth)
        end
        if E.UnitIncomingHealClampMode and calc.SetIncomingHealClampMode then
            pcall(calc.SetIncomingHealClampMode, calc, E.UnitIncomingHealClampMode.MissingHealth)
        end
        if E.UnitHealAbsorbMode and calc.SetHealAbsorbMode then
            pcall(calc.SetHealAbsorbMode, calc, E.UnitHealAbsorbMode.Total)
        end
    end
    if calc.SetIncomingHealOverflowPercent then
        pcall(calc.SetIncomingHealOverflowPercent, calc, 1.0)
    end
    healCalc = calc
    return healCalc
end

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

local function ResolveButtonUnit(btn)
    if not btn then
        return nil
    end
    local unit = (type(_G.SecureButton_GetUnit) == "function" and _G.SecureButton_GetUnit(btn))
        or (btn.GetAttribute and btn:GetAttribute("unit"))
    unit = Fn.SafeString(unit)
    if unit and unit ~= "" then
        return unit
    end
    return nil
end

local function IsPlayerUnit(unit)
    if not unit then
        return false
    end
    if unit == "player" then
        return true
    end
    if _G.UnitIsUnit then
        local okSelf, same = pcall(_G.UnitIsUnit, unit, "player")
        if okSelf and Fn.SafeBool(same, false) then
            return true
        end
    end
    return false
end

local function UnitIsDeadOrGhostSafe(unit)
    if type(_G.UnitIsDeadOrGhost) == "function" then
        local ok, dead = pcall(_G.UnitIsDeadOrGhost, unit)
        if ok then
            local b = Fn.SafeBool(dead, nil)
            if b ~= nil then
                return b
            end
        end
    end
    local okDead, dead = pcall(UnitIsDead, unit)
    local okGhost, ghost = pcall(UnitIsGhost, unit)
    return (okDead and Fn.SafeBool(dead, false)) or (okGhost and Fn.SafeBool(ghost, false)) or false
end

local function AddButtonToUnitMap(map, unit, btn)
    local bucket = map[unit]
    if not bucket then
        map[unit] = { btn }
        return
    end
    for i = 1, #bucket do
        if bucket[i] == btn then
            return
        end
    end
    bucket[#bucket + 1] = btn
end

function Frames.RebuildUnitMap()
    local map = State.unitMap
    if not map then
        map = {}
        State.unitMap = map
    else
        Fn.Wipe(map)
    end
    for btn in pairs(State.unitButtons) do
        local unit = ResolveButtonUnit(btn)
        if unit and btn:IsShown() then
            btn.unit = unit
            AddButtonToUnitMap(map, unit, btn)
            if unit ~= "player" and IsPlayerUnit(unit) then
                AddButtonToUnitMap(map, "player", btn)
            end
        else
            btn.unit = unit
        end
    end
    return map
end

function Frames.DispatchUnitAura(unit)
    if not unit then
        return
    end
    local buttons = State.unitMap and State.unitMap[unit]
    if not buttons then
        return
    end
    for i = 1, #buttons do
        local btn = buttons[i]
        if btn and btn:IsShown() then
            local liveUnit = ResolveButtonUnit(btn)
            if liveUnit and (liveUnit == unit or (unit == "player" and IsPlayerUnit(liveUnit))) then
                Auras.UpdateUnit(btn, liveUnit)
            end
        end
    end
end

local function CreateVisualRoot(btn, isMock)
    if isMock then
        return btn
    end
    local header = btn.GetParent and btn:GetParent()
    local holder = (header and header.GetParent and header:GetParent()) or _G.UIParent
    local visual = CreateFrame("Frame", nil, holder)
    visual:EnableMouse(false)
    visual:SetAllPoints(btn)
    local strata = btn.GetFrameStrata and btn:GetFrameStrata()
    if strata then
        visual:SetFrameStrata(strata)
    end
    visual:SetFrameLevel((btn:GetFrameLevel() or 1) + 5)
    if header and header.GetScale then
        visual:SetScale(header:GetScale() or 1)
    end
    btn.visual = visual
    visual:SetShown(btn:IsShown())
    if btn.HookScript then
        btn:HookScript("OnShow", function(self)
            if self.visual then
                self.visual:Show()
            end
            self._auraSig = nil
            Frames.RebuildUnitMap()
            if self._xiusBuilt and self.health then
                Frames.UpdateUnit(self)
            end
        end)
        btn:HookScript("OnHide", function(self)
            if self.visual then
                self.visual:Hide()
            end
            self._auraSig = nil
            self.unit = nil
            Frames.RebuildUnitMap()
        end)
    end
    return visual
end

local function SyncUnitVisual(btn)
    if not btn or not btn.visual or btn.visual == btn then
        return
    end
    -- SetScale / ClearAllPoints / SetAllPoints are protected. Re-anchor only
    -- out of combat; in combat the visual already follows the secure button.
    if not Fn.IsCombatLocked() then
        local header = btn.GetParent and btn:GetParent()
        btn.visual:ClearAllPoints()
        btn.visual:SetAllPoints(btn)
        if header and header.GetScale then
            local scale = Fn.SafeNumber(header:GetScale(), nil)
            if scale then
                btn.visual:SetScale(scale)
            end
        end
    end
    btn.visual:SetShown(btn:IsShown())
end

function Frames.SetupUnitButton(btn, isMock)
    if btn._xiusBuilt then
        return
    end
    if not isMock and Fn.IsCombatLocked() then
        Fn.RunOutOfCombat("unitSetup", function()
            if ns.Frames and ns.Frames.ScanAllHeaders then
                ns.Frames.ScanAllHeaders()
            end
        end)
        return
    end
    btn._xiusBuilt = true
    local db = Fn.DB()
    local root = CreateVisualRoot(btn, isMock)

    local bg = root:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(root)
    bg:SetColorTexture(0.06, 0.065, 0.08, 0.94)
    btn.bg = bg

    local barTex = GetBarTexture()
    local health = CreateFrame("StatusBar", nil, root)
    health:SetStatusBarTexture(barTex)
    health:SetPoint("TOPLEFT", root, "TOPLEFT", 1, -1)
    health:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -1, db.showPowerBar and (db.powerHeight + 2) or 1)
    health:SetMinMaxValues(0, 1)
    health:SetValue(1)
    if health.SetClipsChildren then
        health:SetClipsChildren(true)
    end
    btn.health = health

    local healPred = CreateFrame("StatusBar", nil, health)
    healPred:SetStatusBarTexture(barTex)
    healPred:SetStatusBarColor(0.25, 0.92, 0.45, 0.48)
    healPred:SetFrameLevel((health:GetFrameLevel() or 1) + 1)
    healPred:SetMinMaxValues(0, 1)
    healPred:SetValue(0)
    healPred:Hide()
    btn.healPred = healPred

    local absorb = CreateFrame("StatusBar", nil, health)
    absorb:SetStatusBarTexture(barTex)
    absorb:SetStatusBarColor(0.45, 0.85, 1.00, 0.55)
    absorb:SetFrameLevel((health:GetFrameLevel() or 1) + 2)
    absorb:SetAllPoints(health)
    if absorb.SetReverseFill then
        absorb:SetReverseFill(true)
    end
    absorb:SetMinMaxValues(0, 1)
    absorb:SetValue(0)
    absorb:Hide()
    btn.absorb = absorb

    local power = CreateFrame("StatusBar", nil, root)
    power:SetStatusBarTexture(barTex)
    power:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 1, 1)
    power:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -1, 1)
    power:SetHeight(db.powerHeight or 5)
    power:SetMinMaxValues(0, 1)
    power:SetValue(1)
    btn.power = power

    local altPower = CreateFrame("StatusBar", nil, root)
    altPower:SetStatusBarTexture(barTex)
    altPower:SetPoint("BOTTOMLEFT", power, "TOPLEFT", 0, 1)
    altPower:SetPoint("BOTTOMRIGHT", power, "TOPRIGHT", 0, 1)
    altPower:SetHeight(max(3, floor((db.powerHeight or 5) * 0.8)))
    altPower:SetMinMaxValues(0, 1)
    altPower:SetValue(1)
    altPower:SetStatusBarColor(0.15, 0.45, 0.95, 1)
    altPower:Hide()
    btn.altPower = altPower

    local altPowerText = altPower:CreateFontString(nil, "OVERLAY")
    altPowerText:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 7, "OUTLINE")
    altPowerText:SetPoint("CENTER", altPower, "CENTER", 0, 0)
    altPowerText:SetTextColor(1, 0.95, 0.65, 0.95)
    altPowerText:SetText("")
    altPowerText:Hide()
    btn.altPowerText = altPowerText

    local overlay = CreateFrame("Frame", nil, root)
    overlay:SetAllPoints(root)
    overlay:SetFrameLevel((root:GetFrameLevel() or 1) + 4)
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
        if not Fn.IsCombatLocked() then
            btn:EnableMouse(true)
        end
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
            if name == "unit" or name == "unitsuffix" then
                self._auraSig = nil
                self.unit = ResolveButtonUnit(self)
                Frames.RebuildUnitMap()
                if self:IsShown() then
                    Frames.UpdateUnit(self)
                end
            end
        end)
        State.unitButtons[btn] = true
        CC.ApplyToButton(btn)
        Frames.RebuildUnitMap()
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
        btn.healPred:SetStatusBarTexture(barTex)
        btn.absorb:SetStatusBarTexture(barTex)
    end
    local root = btn.visual or btn
    btn.health:ClearAllPoints()
    btn.health:SetPoint("TOPLEFT", root, "TOPLEFT", 1, -1)
    btn.health:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -1, totalPowerH > 0 and (totalPowerH + 2) or 1)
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
    local unit = ResolveButtonUnit(btn)
    if not unit or not (UnitExists and UnitExists(unit)) then
        btn.unit = unit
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
    local isDeadOrGhost = UnitIsDeadOrGhostSafe(unit)
    local ghost = false
    local dead = false
    if isDeadOrGhost then
        local okGhost, g = pcall(UnitIsGhost, unit)
        ghost = okGhost and Fn.SafeBool(g, false) or false
        dead = not ghost
    end

    if isDeadOrGhost then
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

    if not connected or isDeadOrGhost then
        btn.health:SetStatusBarColor(0.28, 0.28, 0.30, 1)
    elseif db.colorMode == "dark" then
        btn.health:SetStatusBarColor(0.18, 0.20, 0.24, 1)
    elseif db.colorMode == "gradient" then
        local gr, gg, gb = HealthGradient(pct)
        btn.health:SetStatusBarColor(gr, gg, gb, 1)
    else
        btn.health:SetStatusBarColor(cr, cg, cb, 1)
    end

    -- Incoming Heals & Absorbs (secret-safe via CreateUnitHealPredictionCalculator + StatusBar)
    local barW = Fn.SafeNumber(btn.health:GetWidth(), nil) or (db.width - 2)
    local healthTex = btn.health:GetStatusBarTexture()
    local wantHeals = db.showIncomingHeals and connected and not isDeadOrGhost
    local wantAbsorbs = db.showAbsorbs and connected and not isDeadOrGhost
    local maxForPred = hasPlainHp and maxHp or (okM and rawMaxHp or nil)

    if (wantHeals or wantAbsorbs) and maxForPred ~= nil then
        local calc = EnsureHealPredictionCalculator()
        local detailFn = _G.UnitGetDetailedHealPrediction
        if calc and type(detailFn) == "function" then
            if calc.ResetPredictedValues then
                pcall(calc.ResetPredictedValues, calc)
            end
            local okDet = pcall(detailFn, unit, "player", calc)
            if okDet then
                if wantHeals and calc.GetIncomingHeals and healthTex then
                    local okInc, incTotal = pcall(calc.GetIncomingHeals, calc)
                    if okInc and incTotal ~= nil then
                        btn.healPred:ClearAllPoints()
                        btn.healPred:SetPoint("TOPLEFT", healthTex, "TOPRIGHT", 0, 0)
                        btn.healPred:SetPoint("BOTTOMLEFT", healthTex, "BOTTOMRIGHT", 0, 0)
                        btn.healPred:SetWidth(barW)
                        pcall(btn.healPred.SetMinMaxValues, btn.healPred, 0, maxForPred)
                        pcall(btn.healPred.SetValue, btn.healPred, incTotal)
                        btn.healPred:Show()
                    else
                        btn.healPred:Hide()
                    end
                else
                    btn.healPred:Hide()
                end

                if wantAbsorbs and calc.GetDamageAbsorbs then
                    local okAbs, absTotal = pcall(calc.GetDamageAbsorbs, calc)
                    if okAbs and absTotal ~= nil then
                        pcall(btn.absorb.SetMinMaxValues, btn.absorb, 0, maxForPred)
                        pcall(btn.absorb.SetValue, btn.absorb, absTotal)
                        btn.absorb:Show()
                    else
                        btn.absorb:Hide()
                    end
                else
                    btn.absorb:Hide()
                end
            else
                btn.healPred:Hide()
                btn.absorb:Hide()
            end
        elseif hasPlainHp then
            if wantHeals and type(UnitGetIncomingHeals) == "function" and healthTex then
                local okI, inc = pcall(UnitGetIncomingHeals, unit)
                inc = (okI and Fn.SafeNumber(inc, 0)) or 0
                if inc > 0 then
                    btn.healPred:ClearAllPoints()
                    btn.healPred:SetPoint("TOPLEFT", healthTex, "TOPRIGHT", 0, 0)
                    btn.healPred:SetPoint("BOTTOMLEFT", healthTex, "BOTTOMRIGHT", 0, 0)
                    btn.healPred:SetWidth(barW)
                    btn.healPred:SetMinMaxValues(0, maxHp)
                    btn.healPred:SetValue(inc)
                    btn.healPred:Show()
                else
                    btn.healPred:Hide()
                end
            else
                btn.healPred:Hide()
            end

            if wantAbsorbs and type(UnitGetTotalAbsorbs) == "function" then
                local okA, absVal = pcall(UnitGetTotalAbsorbs, unit)
                absVal = (okA and Fn.SafeNumber(absVal, 0)) or 0
                if absVal > 0 then
                    btn.absorb:SetMinMaxValues(0, maxHp)
                    btn.absorb:SetValue(absVal)
                    btn.absorb:Show()
                else
                    btn.absorb:Hide()
                end
            else
                btn.absorb:Hide()
            end
        else
            btn.healPred:Hide()
            btn.absorb:Hide()
        end
    else
        btn.healPred:Hide()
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

        -- Secondary bar for Druids:
        -- 1. In Bear/Cat form: show Druid Mana bar (blue) if showDruidMana is enabled.
        -- 2. For player Druid outside Cat Form (caster/other): show Stored/Raw Energy bar
        --    according to db.druidEnergyMode ("stored" | "cat_only" | "raw").
        local isPlayerUnit = (unit == "player")
        if not isPlayerUnit and _G.UnitIsUnit then
            local okSelf, same = pcall(_G.UnitIsUnit, unit, "player")
            if okSelf and Fn.SafeBool(same, false) then
                isPlayerUnit = true
            end
        end
        if db.showDruidMana ~= false and classFile == "DRUID" and pTypeNum and pTypeNum ~= 0 and btn.altPower then
            btn.altPower:SetStatusBarColor(0.15, 0.45, 0.95, 1)
            if btn.altPowerText then
                btn.altPowerText:Hide()
            end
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
        elseif isPlayerUnit and classFile == "DRUID" and pTypeNum == 0 and btn.altPower then
            local eMode = db.druidEnergyMode or "stored"
            if eMode == "stored" and Frames.GetPlayerStoredEnergy then
                local pred, eMax = Frames.GetPlayerStoredEnergy()
                if pred ~= nil and eMax and eMax > 0 then
                    btn.altPower:SetMinMaxValues(0, eMax)
                    btn.altPower:SetValue(pred)
                    -- Muted gold-yellow distinguishes stored/predicted Energy from live Cat Energy.
                    btn.altPower:SetStatusBarColor(0.76, 0.66, 0.16, 0.92)
                    if btn.altPowerText then
                        btn.altPowerText:SetText("Stored " .. tostring(floor(pred + 0.5)))
                        btn.altPowerText:SetShown((db.powerHeight or 5) >= 6)
                    end
                    showAltMana = true
                end
            elseif eMode == "raw" then
                btn.altPower:SetStatusBarColor(1.00, 0.92, 0.20, 1)
                if btn.altPowerText then
                    btn.altPowerText:Hide()
                end
                local okE, rawE = pcall(UnitPower, "player", 3)
                local okEM, rawEM = pcall(UnitPowerMax, "player", 3)
                local eVal = okE and Fn.SafeNumber(rawE, nil) or nil
                local eMax = okEM and Fn.SafeNumber(rawEM, nil) or nil
                if eVal ~= nil and eMax ~= nil and eMax > 0 then
                    btn.altPower:SetMinMaxValues(0, eMax)
                    btn.altPower:SetValue(eVal)
                    showAltMana = true
                elseif okE and okEM and rawE ~= nil and rawEM ~= nil then
                    pcall(btn.altPower.SetMinMaxValues, btn.altPower, 0, rawEM)
                    pcall(btn.altPower.SetValue, btn.altPower, rawE)
                    showAltMana = true
                end
            elseif btn.altPowerText then
                btn.altPowerText:Hide()
            end
        elseif btn.altPowerText then
            btn.altPowerText:Hide()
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
    if db.showRezIcon and isDeadOrGhost and type(UnitHasIncomingResurrection) == "function" then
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

local function SpellRangeResult(spell, unit)
    if not spell or spell == "" then
        return nil
    end
    if _G.C_Spell and _G.C_Spell.IsSpellInRange then
        local okS, res = pcall(_G.C_Spell.IsSpellInRange, spell, unit)
        if okS then
            local b = Fn.SafeBool(res, nil)
            if b ~= nil then
                return b
            end
        end
    end
    if _G.IsSpellInRange then
        local okS, res = pcall(_G.IsSpellInRange, spell, unit)
        if okS then
            local n = Fn.SafeNumber(res, nil)
            if n == 1 then
                return true
            elseif n == 0 then
                return false
            end
        end
    end
    return nil
end

local function GroupRangeResult(unit)
    if type(UnitInRange) ~= "function" then
        return nil
    end
    local ok, inRange, checked = pcall(UnitInRange, unit)
    if not ok then
        return nil
    end
    local c = Fn.SafeBool(checked, nil)
    local r = Fn.SafeBool(inRange, nil)
    if c == true and r ~= nil then
        return r
    end
    return nil
end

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

    -- Dead and ghost units cannot be checked with heal spells. Use the
    -- resurrection spell first so out-of-range corpses fade like Blizzard frames.
    if UnitIsDeadOrGhostSafe(unit) then
        local rez = Const.CLASS_REZ_SPELLS[Fn.PlayerClass()]
        local rezSpell = rez and rez.normal
        if rez and rez.combat and _G.UnitAffectingCombat then
            local okCombat, fighting = pcall(_G.UnitAffectingCombat, "player")
            if okCombat and Fn.SafeBool(fighting, false) then
                rezSpell = rez.combat
            end
        end
        local rezRange = SpellRangeResult(rezSpell, unit)
        if rezRange ~= nil then
            return rezRange
        end
        local groupRange = GroupRangeResult(unit)
        if groupRange ~= nil then
            return groupRange
        end
    else
        local groupRange = GroupRangeResult(unit)
        if groupRange ~= nil then
            return groupRange
        end
        local spells = FRIENDLY_RANGE_SPELLS[Fn.PlayerClass()]
        if spells then
            for i = 1, #spells do
                local spellRange = SpellRangeResult(spells[i], unit)
                if spellRange ~= nil then
                    return spellRange
                end
            end
        end
    end

    -- Forever blocks CheckInteractDistance in combat, and pcall does not
    -- stop the blocked-action popup. Keep the last safe fallback instead.
    if not Fn.IsCombatLocked() and _G.CheckInteractDistance then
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

local function SetUnitFrameAlpha(btn, alpha)
    -- Fade the insecure visual only. SetAlpha on the secure unit button is
    -- blocked as soon as the player enters combat.
    local visual = btn and btn.visual
    if visual and visual ~= btn and visual.SetAlpha then
        visual:SetAlpha(alpha)
    end
end

function Frames.UpdateRange(btn, unit)
    local db = Fn.DB()
    if not db.showRangeFade then
        SetUnitFrameAlpha(btn, 1)
        return
    end
    unit = unit or ResolveButtonUnit(btn)
    if not unit or IsPlayerUnit(unit) then
        SetUnitFrameAlpha(btn, 1)
        return
    end
    if IsUnitInFriendlyRange(unit) then
        SetUnitFrameAlpha(btn, 1)
    else
        SetUnitFrameAlpha(btn, db.rangeAlpha or 0.40)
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

local function NormalizeGrowth(growth)
    if growth == "UP_RIGHT" then
        return "DOWN_RIGHT"
    end
    if growth == "LEFT_DOWN" or growth == "DOWN_LEFT" or growth == "DOWN_RIGHT" or growth == "RIGHT_DOWN" then
        return growth
    end
    return "RIGHT_DOWN"
end

local function GrowthConfig(growth)
    growth = NormalizeGrowth(growth)
    if growth == "DOWN_RIGHT" or growth == "DOWN_LEFT" then
        return "TOP", 0, -1
    elseif growth == "LEFT_DOWN" then
        return "RIGHT", -1, 0
    end
    return "LEFT", 1, 0
end

local function GroupsAcross(db)
    return max(1, min(8, db.groupsPerRow or 5))
end

local function GrowthGoesLeft(growth)
    growth = NormalizeGrowth(growth)
    return growth == "LEFT_DOWN" or growth == "DOWN_LEFT"
end

local function GroupSlotSize(db)
    local w = db.width or 96
    local h = db.height or 44
    local sp = db.spacing or 4
    local growth = NormalizeGrowth(db.growth)
    if growth == "DOWN_RIGHT" or growth == "DOWN_LEFT" then
        return w, (5 * h) + (4 * sp)
    end
    return (5 * w) + (4 * sp), h
end

local function PlaceGroupHeader(header, groupIndex, db)
    local mover = State.movers.main
    if not (header and mover) then
        return
    end
    local across = GroupsAcross(db)
    local slotW, slotH = GroupSlotSize(db)
    local sp = db.spacing or 4
    local growth = NormalizeGrowth(db.growth)
    local slot = groupIndex - 1
    local col = slot % across
    local row = floor(slot / across)
    local x = col * (slotW + sp)
    if GrowthGoesLeft(growth) then
        x = -x
    end
    local y = row * (slotH + sp)
    if not header or not mover then
        return
    end
    header:ClearAllPoints()
    header:SetSize(slotW, slotH)
    if growth == "LEFT_DOWN" then
        header:SetPoint("TOPRIGHT", mover, "BOTTOMLEFT", x, -2 - y)
    else
        header:SetPoint("TOPLEFT", mover, "BOTTOMLEFT", x, -2 - y)
    end
end

local function HideRaidGroupHeaders()
    local groups = State.headers.groups
    if groups then
        for i = 1, 8 do
            if groups[i] then
                groups[i]:Hide()
            end
        end
    elseif State.headers.main then
        State.headers.main:Hide()
    end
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
        Frames.RebuildUnitMap()
        Frames.SyncUpdateTicker()
    end)
    return header
end

function Frames.ScanHeaderChildren(header, skipUpdate)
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
            if Fn.IsCombatLocked() then
                Fn.RunOutOfCombat("unitSetup", Frames.HandleRosterUpdate)
            else
                child:SetSize(w, bh)
                Frames.SetupUnitButton(child, false)
            end
        end
        if child._xiusBuilt then
            SyncUnitVisual(child)
            if not skipUpdate and child:IsShown() then
                Frames.UpdateUnit(child)
            end
        end
        i = i + 1
    end
end

function Frames.ScanAllHeaders(skipUpdate)
    local groups = State.headers.groups
    if groups then
        for i = 1, 8 do
            Frames.ScanHeaderChildren(groups[i], skipUpdate)
        end
    else
        Frames.ScanHeaderChildren(State.headers.main, skipUpdate)
    end
    Frames.ScanHeaderChildren(State.headers.tanks, skipUpdate)
    Frames.ScanHeaderChildren(State.headers.pets, skipUpdate)
    Frames.RebuildUnitMap()
end

function Frames.HandleRosterUpdate()
    if State.testMode or Fn.DB().enabled == false then
        return
    end
    Frames.ScanAllHeaders(true)
    Frames.RefreshAllUnits()
    Frames.SyncUpdateTicker()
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
        local pt, xDir, yDir = GrowthConfig(db.growth)
        local scale = db.scale or 1.0
        local showRaid = db.showRaid ~= false
        local showParty = db.showParty ~= false
        local showSolo = db.showSolo == true

        for _, mover in pairs(State.movers) do
            ApplyMoverPosition(mover)
        end

        local groups = State.headers.groups
        if groups then
            for i = 1, 8 do
                local header = groups[i]
                if header then
                    header:Hide()
                    ClearHeaderChildPoints(header)
                    PlaceGroupHeader(header, i, db)
                    header:SetScale(scale)
                    header:SetAttribute("initialConfigFunction", format("self:SetWidth(%d); self:SetHeight(%d)", w, h))
                    header:SetAttribute("showSolo", i == 1 and showSolo)
                    header:SetAttribute("showParty", i == 1 and showParty)
                    header:SetAttribute("showRaid", showRaid)
                    header:SetAttribute("showPlayer", true)
                    header:SetAttribute("point", pt)
                    header:SetAttribute("xOffset", xDir * sp)
                    header:SetAttribute("yOffset", yDir * sp)
                    header:SetAttribute("groupFilter", tostring(i))
                    header:SetAttribute("maxColumns", 1)
                    header:SetAttribute("unitsPerColumn", 5)
                    header:SetAttribute("initial-width", w)
                    header:SetAttribute("initial-height", h)
                    if enabled and (i == 1 or showRaid) then
                        header:Show()
                    end
                end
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
            if not Fn.IsCombatLocked() then
                btn:SetSize(w, h)
            end
            SyncUnitVisual(btn)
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
        HideRaidGroupHeaders()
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
            local healthTex = btn.health:GetStatusBarTexture()
            if db.showIncomingHeals and not m.dead and m.inc and m.inc > 0 and healthTex then
                btn.healPred:ClearAllPoints()
                btn.healPred:SetPoint("TOPLEFT", healthTex, "TOPRIGHT", 0, 0)
                btn.healPred:SetPoint("BOTTOMLEFT", healthTex, "BOTTOMRIGHT", 0, 0)
                btn.healPred:SetWidth(barW)
                btn.healPred:SetMinMaxValues(0, 1)
                btn.healPred:SetValue(m.inc)
                btn.healPred:Show()
            else
                btn.healPred:Hide()
            end
            if db.showAbsorbs and not m.dead and m.abs and m.abs > 0 then
                btn.absorb:SetMinMaxValues(0, 1)
                btn.absorb:SetValue(m.abs)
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
-- Druid Stored Energy & Furor Bank Tracker (Player Druid Only)
---------------------------------------------------------------------------

local FUROR_SPELL_IDS = { 17061, 17060, 17059, 17058, 17056 } -- Rank 5 -> Rank 1
local FUROR_SPELL_SET = { [17056] = true, [17058] = true, [17059] = true, [17060] = true, [17061] = true }

local function DetectFurorRank()
    if Fn.PlayerClass() ~= "DRUID" then
        return 0
    end
    -- 1. WoW: Forever talent tree API (C_ClassTalents + C_Traits)
    if _G.C_ClassTalents and _G.C_ClassTalents.GetActiveConfigID
        and _G.C_Traits and _G.C_Traits.GetConfigInfo
        and _G.C_Traits.GetTreeNodes and _G.C_Traits.GetNodeInfo
        and _G.C_Traits.GetEntryInfo and _G.C_Traits.GetDefinitionInfo then
        local okCfg, configID = pcall(_G.C_ClassTalents.GetActiveConfigID)
        configID = okCfg and Fn.SafeNumber(configID) or nil
        if configID then
            local okInfo, cfgInfo = pcall(_G.C_Traits.GetConfigInfo, configID)
            local treeIDs = okInfo and type(cfgInfo) == "table" and cfgInfo.treeIDs
            if type(treeIDs) == "table" then
                for t = 1, #treeIDs do
                    local okNodes, nodeIDs = pcall(_G.C_Traits.GetTreeNodes, treeIDs[t])
                    if okNodes and type(nodeIDs) == "table" then
                        for n = 1, #nodeIDs do
                            local okNode, nodeInfo = pcall(_G.C_Traits.GetNodeInfo, configID, nodeIDs[n])
                            if okNode and type(nodeInfo) == "table" then
                                local rank = Fn.SafeNumber(nodeInfo.activeRank) or Fn.SafeNumber(nodeInfo.currentRank) or 0
                                if rank > 0 then
                                    local entryID = nodeInfo.activeEntry and nodeInfo.activeEntry.entryID
                                    if not entryID and type(nodeInfo.entryIDs) == "table" then
                                        entryID = nodeInfo.entryIDs[1]
                                    end
                                    if entryID then
                                        local okE, entryInfo = pcall(_G.C_Traits.GetEntryInfo, configID, entryID)
                                        local defID = okE and type(entryInfo) == "table" and entryInfo.definitionID
                                        if defID then
                                            local okD, defInfo = pcall(_G.C_Traits.GetDefinitionInfo, defID)
                                            local spID = okD and type(defInfo) == "table" and Fn.SafeNumber(defInfo.spellID)
                                            if spID then
                                                if FUROR_SPELL_SET[spID] then
                                                    return min(5, rank)
                                                end
                                                local spName
                                                if _G.C_Spell and _G.C_Spell.GetSpellName then
                                                    local okN, nm = pcall(_G.C_Spell.GetSpellName, spID)
                                                    spName = okN and Fn.SafeString(nm) or nil
                                                end
                                                if spName == "Furor" then
                                                    return min(5, rank)
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    -- 2. XiusCore SpellCache talent table fallback
    local sc = Fn.Service and Fn.Service("SpellCache")
    if sc and sc.Get then
        local okS, snap = pcall(sc.Get, sc)
        if okS and type(snap) == "table" and type(snap.talents) == "table" then
            local rk = Fn.SafeNumber(snap.talents["Furor"])
            if rk and rk > 0 then
                return min(5, rk)
            end
        end
    end
    -- 3. Known spell fallback (Rank 5 down to Rank 1)
    if _G.C_SpellBook and _G.C_SpellBook.IsSpellKnown then
        for i = 1, #FUROR_SPELL_IDS do
            local okK, known = pcall(_G.C_SpellBook.IsSpellKnown, FUROR_SPELL_IDS[i])
            if okK and Fn.SafeBool(known, false) then
                return 6 - i
            end
        end
    elseif _G.IsPlayerSpell then
        for i = 1, #FUROR_SPELL_IDS do
            local okK, known = pcall(_G.IsPlayerSpell, FUROR_SPELL_IDS[i])
            if okK and Fn.SafeBool(known, false) then
                return 6 - i
            end
        end
    end
    return 0
end

local function GetDruidFormKind()
    if type(_G.GetShapeshiftFormID) == "function" then
        local okF, formID = pcall(_G.GetShapeshiftFormID)
        formID = okF and Fn.SafeNumber(formID) or nil
        if formID == 1 then
            return "cat"
        elseif formID == 5 or formID == 8 then
            return "bear"
        elseif formID ~= nil then
            return "other"
        end
    end
    local okP, pType = pcall(UnitPowerType, "player")
    pType = okP and Fn.SafeNumber(pType) or 0
    if pType == 3 then
        return "cat"
    elseif pType == 1 then
        return "bear"
    end
    return "other"
end

local function EnsureDruidEnergyState()
    local de = State.druidEnergy
    if not de then
        de = {
            furorRank = nil,
            formKind = nil,
            lastCatEnergy = 0,
            savedEnergy = 0,
            maxEnergy = 100,
            bankStartAt = 0,
            isAccruing = false,
            ticker = nil,
            acc = 0,
        }
        State.druidEnergy = de
    end
    if de.furorRank == nil then
        de.furorRank = DetectFurorRank()
    end
    return de
end

local function HasVisiblePlayerButton()
    for btn in pairs(State.unitButtons) do
        if btn:IsShown() then
            local u = ResolveButtonUnit(btn)
            if IsPlayerUnit(u) then
                return true
            end
        end
    end
    return false
end

local function StopDruidEnergyTicker()
    local de = State.druidEnergy
    if de then
        de.isAccruing = false
        if de.ticker then
            de.ticker:SetScript("OnUpdate", nil)
            de.ticker:Hide()
        end
    end
end

function Frames.GetPlayerStoredEnergy()
    if Fn.PlayerClass() ~= "DRUID" then
        return nil, 100
    end
    local de = EnsureDruidEnergyState()
    local okEM, rawEM = pcall(UnitPowerMax, "player", 3)
    local eMax = (okEM and Fn.SafeNumber(rawEM)) or de.maxEnergy or 100
    if eMax <= 0 then
        eMax = 100
    end
    de.maxEnergy = eMax
    if de.formKind == "cat" then
        local okE, rawE = pcall(UnitPower, "player", 3)
        local cur = (okE and Fn.SafeNumber(rawE)) or de.lastCatEnergy or 0
        de.lastCatEnergy = cur
        return cur, eMax
    end
    local rank = de.furorRank or 0
    if rank <= 0 then
        return 0, eMax
    end
    local retention = min(1, rank * 0.20)
    local baseBank = (de.savedEnergy or 0) * retention
    local accrued = 0
    if de.formKind ~= "bear" and de.bankStartAt and de.bankStartAt > 0 and _G.GetTime then
        local elapsed = max(0, _G.GetTime() - de.bankStartAt)
        accrued = elapsed * 10
    end
    return min(eMax, baseBank + accrued), eMax
end

local function RefreshPlayerUnitButtons()
    for btn in pairs(State.unitButtons) do
        if btn:IsShown() then
            local u = ResolveButtonUnit(btn)
            if IsPlayerUnit(u) then
                Frames.UpdateUnit(btn, true)
            end
        end
    end
end

local function OnDruidEnergyTick(self, elapsed)
    local de = State.druidEnergy
    if not de then
        self:SetScript("OnUpdate", nil)
        self:Hide()
        return
    end
    de.acc = (de.acc or 0) + (elapsed or 0)
    if de.acc < 0.10 then
        return
    end
    de.acc = 0
    local db = Fn.DB()
    if State.testMode or db.enabled == false or db.showPowerBar == false
        or (db.druidEnergyMode or "stored") ~= "stored"
        or de.formKind ~= "other" or (de.furorRank or 0) <= 0
        or not HasVisiblePlayerButton() then
        StopDruidEnergyTicker()
        return
    end
    local pred, eMax = Frames.GetPlayerStoredEnergy()
    RefreshPlayerUnitButtons()
    if not pred or pred >= eMax then
        StopDruidEnergyTicker()
    end
end

function Frames.SyncDruidEnergyTicker()
    if Fn.PlayerClass() ~= "DRUID" then
        return
    end
    local db = Fn.DB()
    local de = EnsureDruidEnergyState()
    if State.testMode or db.enabled == false or db.showPowerBar == false
        or (db.druidEnergyMode or "stored") ~= "stored"
        or de.formKind ~= "other" or (de.furorRank or 0) <= 0
        or not HasVisiblePlayerButton() then
        StopDruidEnergyTicker()
        return
    end
    local pred, eMax = Frames.GetPlayerStoredEnergy()
    if not pred or pred >= eMax then
        StopDruidEnergyTicker()
        return
    end
    if not de.ticker then
        de.ticker = CreateFrame("Frame")
        de.ticker:Hide()
    end
    de.isAccruing = true
    de.acc = 0
    de.ticker:SetScript("OnUpdate", OnDruidEnergyTick)
    de.ticker:Show()
end

local function UpdateDruidEnergyOnEvent(event, powerToken)
    if Fn.PlayerClass() ~= "DRUID" then
        return
    end
    local de = EnsureDruidEnergyState()
    if event == "PLAYER_ENTERING_WORLD" or event == "TRAIT_CONFIG_UPDATED" or event == "SPELLS_CHANGED" then
        de.furorRank = DetectFurorRank()
    end
    local prevForm = de.formKind
    local curForm = GetDruidFormKind()
    de.formKind = curForm
    local now = (_G.GetTime and _G.GetTime()) or 0

    if curForm == "cat" then
        if event == "UNIT_POWER_UPDATE" and powerToken and powerToken ~= "ENERGY" then
            return
        end
        local okE, rawE = pcall(UnitPower, "player", 3)
        local okEM, rawEM = pcall(UnitPowerMax, "player", 3)
        if okE and Fn.SafeNumber(rawE) then
            de.lastCatEnergy = Fn.SafeNumber(rawE)
        end
        if okEM and Fn.SafeNumber(rawEM) and Fn.SafeNumber(rawEM) > 0 then
            de.maxEnergy = Fn.SafeNumber(rawEM)
        end
        de.savedEnergy = de.lastCatEnergy
        de.bankStartAt = 0
        StopDruidEnergyTicker()
    elseif prevForm == "cat" and curForm ~= "cat" then
        de.savedEnergy = de.lastCatEnergy or 0
        de.bankStartAt = (curForm == "other") and now or 0
        Frames.SyncDruidEnergyTicker()
    elseif prevForm == "bear" and curForm == "other" then
        de.bankStartAt = now
        Frames.SyncDruidEnergyTicker()
    elseif curForm == "bear" then
        de.bankStartAt = 0
        StopDruidEnergyTicker()
    elseif prevForm == nil then
        de.bankStartAt = (curForm == "other" and (de.furorRank or 0) > 0) and now or 0
        Frames.SyncDruidEnergyTicker()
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

    State.headers.groups = {}
    for i = 1, 8 do
        local name = (i == 1) and "XiusFramesRaidHeader" or ("XiusFramesRaidHeader" .. i)
        State.headers.groups[i] = CreateSecureHeader(name, "SecureGroupHeaderTemplate", mainMover)
    end
    State.headers.main  = State.headers.groups[1]
    State.headers.tanks = CreateSecureHeader("XiusFramesTankHeader", "SecureGroupHeaderTemplate", tankMover)
    State.headers.pets  = CreateSecureHeader("XiusFramesPetHeader", "SecureGroupPetHeaderTemplate", petMover)

    -- Frame-specific unit/aura/threat/ready-check events only; roster & combat
    -- events are subscribed via XiusCore's RosterBus and CombatGate.
    -- UNIT_* events are filtered to active group/player tokens so nameplate
    -- and world-unit aura storms never enter this addon.
    updateFrame = CreateFrame("Frame")
    Frames.BindRuntimeEvents()

    updateFrame:SetScript("OnEvent", function(_, event, unit, arg2)
        if Fn.PlayerClass() == "DRUID" then
            if event == "UPDATE_SHAPESHIFT_FORM" or event == "TRAIT_CONFIG_UPDATED"
                or event == "SPELLS_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
                UpdateDruidEnergyOnEvent(event)
            elseif (event == "UNIT_DISPLAYPOWER" or event == "UNIT_POWER_UPDATE")
                and Fn.SafeString(unit) == "player" then
                UpdateDruidEnergyOnEvent(event, Fn.SafeString(arg2))
            end
        end
        if State.testMode or Fn.DB().enabled == false then
            return
        end
        if event == "GROUP_ROSTER_UPDATE" or event == "RAID_ROSTER_UPDATE"
            or event == "GROUP_JOINED" or event == "GROUP_LEFT"
            or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_REGEN_ENABLED" then
            Frames.HandleRosterUpdate()
            return
        end
        if event == "UPDATE_SHAPESHIFT_FORM" or event == "TRAIT_CONFIG_UPDATED" or event == "SPELLS_CHANGED" then
            RefreshPlayerUnitButtons()
            return
        end
        if unit then
            unit = Fn.SafeString(unit)
            if not unit then
                return
            end
            local buttons = State.unitMap and State.unitMap[unit]
            if not buttons then
                return
            end
            for i = 1, #buttons do
                local btn = buttons[i]
                if btn and btn:IsShown() then
                    local liveUnit = ResolveButtonUnit(btn)
                    if liveUnit and (liveUnit == unit or (unit == "player" and IsPlayerUnit(liveUnit))) then
                        if event == "UNIT_AURA" then
                            Auras.UpdateUnit(btn, liveUnit)
                        elseif event == "UNIT_THREAT_SITUATION_UPDATE" then
                            Frames.UpdateThreat(btn, liveUnit)
                        else
                            Frames.UpdateUnit(btn, true)
                        end
                    end
                end
            end
        else
            Frames.RefreshAllUnits()
        end
    end)

    local acc = 0
    updateFrame:SetScript("OnUpdate", function(self, elapsed)
        if State.testMode or Fn.DB().enabled == false or Fn.DB().showRangeFade == false or not IsInGroup() then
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
    Frames.SyncRuntimeEvents()
end

function Frames.BindRuntimeEvents()
    if not updateFrame then
        return
    end
    local events = {
        "PLAYER_ENTERING_WORLD",
        "ZONE_CHANGED_NEW_AREA",
        "GROUP_ROSTER_UPDATE",
        "RAID_ROSTER_UPDATE",
        "GROUP_JOINED",
        "GROUP_LEFT",
        "PLAYER_REGEN_ENABLED",
        "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED",
        "RAID_TARGET_UPDATE", "INCOMING_RESURRECT_CHANGED",
    }
    if Fn.PlayerClass() == "DRUID" then
        events[#events + 1] = "UPDATE_SHAPESHIFT_FORM"
        events[#events + 1] = "TRAIT_CONFIG_UPDATED"
        events[#events + 1] = "SPELLS_CHANGED"
    end
    for i = 1, #events do
        pcall(updateFrame.RegisterEvent, updateFrame, events[i])
    end
    -- RegisterUnitEvent only accepts up to 2 unit tokens per frame in WoW,
    -- which previously dropped all party1..4 and raid1..40 events. Register
    -- directly and filter in O(1) via State.unitMap[unit].
    local unitEvents = {
        "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_FLAGS", "UNIT_CONNECTION", "UNIT_PHASE",
        "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
        "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED",
        "UNIT_THREAT_SITUATION_UPDATE", "UNIT_NAME_UPDATE",
    }
    for i = 1, #unitEvents do
        pcall(updateFrame.RegisterEvent, updateFrame, unitEvents[i])
    end
    local ac = Fn.Service and Fn.Service("AuraCache")
    if ac and ac.EnableGroupAuras then
        ac:EnableGroupAuras(Frames)
    else
        pcall(updateFrame.RegisterEvent, updateFrame, "UNIT_AURA")
    end
    Frames._runtimeOn = true
end

function Frames.UnbindRuntimeEvents()
    if not updateFrame then
        return
    end
    if updateFrame.UnregisterAllEvents then
        updateFrame:UnregisterAllEvents()
    end
    updateFrame:Hide()
    local ac = Fn.Service and Fn.Service("AuraCache")
    if ac and ac.DisableGroupAuras then
        ac:DisableGroupAuras(Frames)
    end
    Frames._runtimeOn = false
end

function Frames.SyncRuntimeEvents()
    local on = State.testMode or Fn.DB().enabled ~= false
    if on then
        if not Frames._runtimeOn then
            Frames.BindRuntimeEvents()
        end
    elseif Frames._runtimeOn ~= false then
        Frames.UnbindRuntimeEvents()
    end
    Frames.SyncUpdateTicker()
end

function Frames.SyncUpdateTicker()
    if updateFrame then
        updateFrame:SetShown(not State.testMode and Fn.DB().enabled ~= false and Fn.DB().showRangeFade ~= false and IsInGroup())
    end
    if Frames.SyncDruidEnergyTicker then
        Frames.SyncDruidEnergyTicker()
    end
end

if _G.XiusCore and type(_G.XiusCore.RegisterThemeCallback) == "function" then
    _G.XiusCore:RegisterThemeCallback("XiusFrames_Theme", function()
        if _G.InCombatLockdown and _G.InCombatLockdown() then
            return
        end
        if type(Frames.ApplyLayout) == "function" then
            pcall(Frames.ApplyLayout)
        end
        if type(Frames.UpdateAllUnits) == "function" then
            pcall(Frames.UpdateAllUnits)
        end
    end)
end
