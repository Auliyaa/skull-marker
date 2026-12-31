--[[
  Skull Marker
  ------------
  Three floating buttons can be shown at once, one per marker:
    skull (no modifier), diamond (Alt), circle (Ctrl). See MARKERS below.

  Minimap button (hold Alt or Ctrl for the other markers):
    Left-click   : take your current target's name and create the floating button
    Right-click  : clear the floating button
    Drag         : move the minimap button around the minimap

  Floating buttons:
    Left-click   : target the nearest unit with that exact name and put the marker on it
                   (click again to cycle to the next one with the same name)
                   Out of combat, mobs that aren't fighting yet are preferred.
    Right-drag   : move the button anywhere on screen
    Red X        : clear the button

  Slash commands: /skm  (or /skullmarker)
    /skm                  set the skull button from current target
    /skm diamond          same for another marker (skull, diamond, circle)
    /skm clear            clear the skull button
    /skm clear diamond    clear another one, or "all"
    /skm reset            reset button positions
    /skm minimap          show / hide the minimap button
    /skm options          open the options panel
]]

local ADDON_NAME = ...

-- One floating button each. To use other markers, change the "mark" numbers:
-- 8 = skull, 7 = cross, 6 = square, 5 = moon, 4 = triangle, 3 = diamond, 2 = circle, 1 = star
-- modifier: key to hold when clicking the minimap button
-- nameKey, pointKey: where the mob name and { point, relativePoint, x, y } are saved
-- y: default height above the center of the screen
local MARKERS = {
    { mark = 8, frame = "SkullMarkerButton", nameKey = "name", pointKey = "point", y = 150 },
    { mark = 3, frame = "SkullMarkerButtonAlt", modifier = "Alt",
      nameKey = "altName", pointKey = "altPoint", y = 220 },
    { mark = 2, frame = "SkullMarkerButtonCtrl", modifier = "Ctrl",
      nameKey = "ctrlName", pointKey = "ctrlPoint", y = 290 },
}

local MARK_NAMES = { "star", "circle", "diamond", "triangle", "moon", "square", "cross", "skull" }

local function MarkTexture(mark)
    return "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. mark
end

local DEFAULTS = {
    minimapAngle  = 220,
    minimapHidden = false,
    pingTarget    = false, -- also ping the target when in a group
}

local db
local minimapButton
local markButtons = {} -- same order as MARKERS

local function Print(msg)
    print("|cffff5555Skull Marker:|r " .. msg)
end

-- Midnight-era clients can hand addons "secret" values in some restricted contexts.
local function IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value)
end

local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

---------------------------------------------------------------------------
-- Floating "target + marker" buttons
---------------------------------------------------------------------------

local function RestoreMarkButtonPosition(b)
    b:ClearAllPoints()
    local p = db[b.info.pointKey]
    if p then
        b:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        b:SetPoint("CENTER", UIParent, "CENTER", 0, b.info.y)
    end
end

-- freshUnit: optional nameplate unit to target instead of the nearest mob. The
-- /targetexact line stays first, as a fallback if that nameplate is gone.
-- "!" stops /tm from removing the marker when the mob already has it. The macro has to
-- do all the marking: SetRaidTarget is protected, so addon code can't call it.
local function BuildMacro(b, freshUnit)
    local macro = "/targetexact " .. b.mobName .. "\n"
    if freshUnit then
        macro = macro .. "/target [@" .. freshUnit .. ",exists,nodead]\n"
    end
    macro = macro .. "/tm [exists,nodead] !" .. b.info.mark
    if db.pingTarget then
        -- The macro checks for a group itself, so joining or leaving one in combat works.
        -- Some localized clients have their own word for /ping.
        macro = macro .. "\n" .. (SLASH_PING1 or "/ping") .. " [@target,group,exists,nodead]"
    end
    return macro
end

-- The game always hides other units' health from addons (UnitHealth returns a secret
-- value), so "not in combat" stands in for "at full life".
-- Returns a nameplate unit only if some mobs with that name are fighting and others
-- aren't. Otherwise /targetexact alone is better: it picks the nearest one.
local MAX_NAMEPLATES = 40

local function FindFreshUnit(name)
    local first, afterTarget, targetSeen, anyFighting
    for i = 1, MAX_NAMEPLATES do
        local unit = "nameplate" .. i
        if UnitExists(unit) and not UnitIsDead(unit) then
            local unitName = UnitName(unit)
            if not IsSecret(unitName) and unitName == name then
                local fighting = UnitAffectingCombat(unit)
                local isTarget = UnitIsUnit(unit, "target")
                if IsSecret(fighting) or IsSecret(isTarget) then return nil end
                if fighting then
                    anyFighting = true
                else
                    first = first or unit
                    if targetSeen then afterTarget = afterTarget or unit end
                end
                -- Clicking again moves on to the next one
                if isTarget then targetSeen = true end
            end
        end
    end
    return anyFighting and (afterTarget or first) or nil
end

-- The macro can't be changed in combat, so it is only pointed at a nameplate for the
-- duration of a click, and never left on one that could be stale by then.
local function PreferFreshUnit(self, button)
    if button ~= "LeftButton" or not self.mobName or InCombatLockdown() then return end
    local unit = FindFreshUnit(self.mobName)
    if unit then
        self:SetAttribute("macrotext", BuildMacro(self, unit))
    end
end

local function RestoreMacro(self)
    if self.mobName and not InCombatLockdown() then
        self:SetAttribute("macrotext", BuildMacro(self))
    end
end

local function CreateMarkButton(info)
    local markName = MARK_NAMES[info.mark]
    local b = CreateFrame("Button", info.frame, UIParent, "SecureActionButtonTemplate")
    b.info = info
    b:SetSize(40, 40)
    b:SetFrameStrata("MEDIUM")
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    b:RegisterForDrag("RightButton")
    b:SetAttribute("type", "macro")
    b:Hide()

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.6)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 4, -4)
    icon:SetPoint("BOTTOMRIGHT", -4, 4)
    icon:SetTexture(MarkTexture(info.mark))
    b.icon = icon

    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    local label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOP", b, "BOTTOM", 0, -2)
    label:SetWidth(160)
    label:SetWordWrap(false)
    label:SetTextColor(1, 1, 1)
    b.label = label

    -- Small red X to clear
    local close = CreateFrame("Button", nil, b)
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", b, "TOPRIGHT", 9, 9)
    close:SetFrameLevel(b:GetFrameLevel() + 2)
    close:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
    close:SetPushedTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
    close:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
    close:SetScript("OnClick", function() SkullMarker_Clear(b) end)
    close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Clear the " .. markName .. " button")
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", GameTooltip_Hide)

    b:SetScript("PreClick", PreferFreshUnit)
    b:SetScript("PostClick", RestoreMacro)

    b:SetScript("OnDragStart", function(self)
        if InCombatLockdown() then return end
        self:StartMoving()
    end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        db[info.pointKey] = { point, relPoint, x, y }
    end)

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Skull Marker")
        GameTooltip:AddLine(self.mobName or "?", 1, 1, 1)
        GameTooltip:AddLine("Left-click: target + " .. markName .. " (click again to cycle)", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-drag: move", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Red X: clear", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)

    RestoreMarkButtonPosition(b)
    return b
end

-- The button for the modifier key held right now
local function HeldButton()
    local modifier = IsAltKeyDown() and "Alt" or IsControlKeyDown() and "Ctrl" or nil
    for _, b in ipairs(markButtons) do
        if b.info.modifier == modifier then return b end
    end
end

-- The button for a marker name ("diamond"), or nil
local function ButtonForMarkName(name)
    for _, b in ipairs(markButtons) do
        if MARK_NAMES[b.info.mark] == name then return b end
    end
end

-- b.pending: what to do when combat ends. A name to apply, false to clear, nil for nothing.
local function ApplyName(b, name)
    if InCombatLockdown() then
        b.pending = name
        Print("In combat — the " .. MARK_NAMES[b.info.mark] .. " button will update when combat ends.")
        return
    end
    b.mobName = name
    b:SetAttribute("macrotext", BuildMacro(b))
    b.label:SetText(name)
    b:Show()
    db[b.info.nameKey] = name
end

function SkullMarker_Clear(b)
    if InCombatLockdown() then
        b.pending = false
        Print("In combat — the " .. MARK_NAMES[b.info.mark] .. " button will be cleared when combat ends.")
        return
    end
    b:Hide()
    b:SetAttribute("macrotext", nil)
    b.mobName = nil
    b.label:SetText("")
    db[b.info.nameKey] = nil
end

function SkullMarker_SetFromTarget(b)
    if not UnitExists("target") then
        Print("Target something first.")
        return
    end
    local name = UnitName("target")
    if not name or IsSecret(name) then
        Print("Can't read that target's name right now — try again out of combat.")
        return
    end
    ApplyName(b, name)
    if not InCombatLockdown() then
        local markName = MARK_NAMES[b.info.mark]
        Print("The " .. markName .. " button is set to |cffffffff" .. name
            .. "|r. Left-click it to target + " .. markName .. ".")
    end
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

local function UpdateMinimapButtonPosition()
    local angle = math.rad(db.minimapAngle or DEFAULTS.minimapAngle)
    local radius = (Minimap:GetWidth() / 2) + 10
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function CreateMinimapButton()
    local b = CreateFrame("Button", "SkullMarkerMinimapButton", Minimap)
    b:SetSize(32, 32)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER")

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MarkTexture(MARKERS[1].mark))
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER")

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            SkullMarker_Clear(HeldButton())
        else
            SkullMarker_SetFromTarget(HeldButton())
        end
    end)

    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            px, py = px / scale, py / scale
            db.minimapAngle = math.deg(atan2(py - my, px - mx))
            UpdateMinimapButtonPosition()
        end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Skull Marker")
        for _, info in ipairs(MARKERS) do
            local name = db[info.nameKey]
            if name then
                GameTooltip:AddLine("Current " .. MARK_NAMES[info.mark] .. ": " .. name, 1, 1, 1)
            end
        end
        GameTooltip:AddLine("Left-click: create button from target", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click: clear button", 0.8, 0.8, 0.8)
        for _, info in ipairs(MARKERS) do
            if info.modifier then
                GameTooltip:AddLine("Hold " .. info.modifier .. ": same for the "
                    .. MARK_NAMES[info.mark] .. " button", 0.8, 0.8, 0.8)
            end
        end
        GameTooltip:AddLine("Drag: move this icon", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)

    minimapButton = b
    UpdateMinimapButtonPosition()
    if db.minimapHidden then b:Hide() end
end

-- Addon compartment (the addon list button next to the minimap)
function SkullMarker_OnAddonCompartmentClick(_, mouseButton)
    if mouseButton == "RightButton" then
        SkullMarker_Clear(HeldButton())
    else
        SkullMarker_SetFromTarget(HeldButton())
    end
end

---------------------------------------------------------------------------
-- Options panel: Game Menu > Options > AddOns > Skull Marker
---------------------------------------------------------------------------

local optionsCategory

local function CreateOptions()
    optionsCategory = Settings.RegisterVerticalLayoutCategory("Skull Marker")

    local ping = Settings.RegisterAddOnSetting(optionsCategory, ADDON_NAME .. "_pingTarget", "pingTarget",
        db, type(DEFAULTS.pingTarget), "Ping the target when in a group", DEFAULTS.pingTarget)
    -- In combat, the macro is updated by PLAYER_REGEN_ENABLED instead
    ping:SetValueChangedCallback(function()
        for _, b in ipairs(markButtons) do RestoreMacro(b) end
    end)
    Settings.CreateCheckbox(optionsCategory, ping,
        "The floating buttons also ping the mob for your party or raid. Changes made in combat apply when it ends.")

    Settings.RegisterAddOnCategory(optionsCategory)
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

SLASH_SKULLMARKER1 = "/skm"
SLASH_SKULLMARKER2 = "/skullmarker"
SlashCmdList["SKULLMARKER"] = function(msg)
    msg = strlower(strtrim(msg or ""))
    if msg == "" or msg == "set" then
        SkullMarker_SetFromTarget(markButtons[1])
    elseif ButtonForMarkName(msg) then
        SkullMarker_SetFromTarget(ButtonForMarkName(msg))
    elseif msg == "clear" then
        SkullMarker_Clear(markButtons[1])
    elseif msg == "clear all" then
        for _, b in ipairs(markButtons) do SkullMarker_Clear(b) end
    elseif ButtonForMarkName(msg:match("^clear%s+(%a+)$")) then
        SkullMarker_Clear(ButtonForMarkName(msg:match("^clear%s+(%a+)$")))
    elseif msg == "reset" then
        if InCombatLockdown() then
            Print("Can't move buttons in combat.")
            return
        end
        for _, b in ipairs(markButtons) do
            db[b.info.pointKey] = nil
            RestoreMarkButtonPosition(b)
        end
        db.minimapAngle = DEFAULTS.minimapAngle
        UpdateMinimapButtonPosition()
        Print("Positions reset.")
    elseif msg == "minimap" then
        db.minimapHidden = not db.minimapHidden
        minimapButton:SetShown(not db.minimapHidden)
        Print("Minimap button " .. (db.minimapHidden and "hidden" or "shown") .. ".")
    elseif msg == "options" then
        if InCombatLockdown() then
            Print("Can't open the options in combat.")
            return
        end
        Settings.OpenToCategory(optionsCategory:GetID())
    else
        local names = {}
        for i, info in ipairs(MARKERS) do names[i] = MARK_NAMES[info.mark] end
        names = table.concat(names, ", ")
        Print("/skm (set from target), /skm clear, /skm reset, /skm minimap, /skm options")
        Print("For one marker: /skm <marker>, /skm clear <marker>, with " .. names .. ". Also /skm clear all.")
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        SkullMarkerDB = SkullMarkerDB or {}
        db = SkullMarkerDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = v end
        end
        self:UnregisterEvent("ADDON_LOADED")

    elseif event == "PLAYER_LOGIN" then
        for i, info in ipairs(MARKERS) do markButtons[i] = CreateMarkButton(info) end
        CreateMinimapButton()
        CreateOptions()
        for _, b in ipairs(markButtons) do
            local name = db[b.info.nameKey]
            if name then ApplyName(b, name) end
        end

    elseif event == "PLAYER_REGEN_ENABLED" then
        for _, b in ipairs(markButtons) do
            local pending = b.pending
            b.pending = nil
            if pending then
                ApplyName(b, pending)
            elseif pending == false then
                SkullMarker_Clear(b)
            else
                RestoreMacro(b) -- an option may have changed in combat
            end
        end
    end
end)
