-- Run from the repository root: lua5.1 tests/run.lua
-- Loads the real addon files into a small fake of the game, which refuses changes
-- to the secure button in combat and toggles raid markers like /tm does.

local failures, checks = 0, 0
local function check(condition, message)
	checks = checks + 1
	if not condition then
		failures = failures + 1
		io.write("FAIL  ", message, "\n")
	end
end

-- Fake game -------------------------------------------------------------------

local game

local function newFrame(secure)
	local frame = { scripts = {}, events = {}, attributes = {}, shown = true, moving = false }
	local methods = {}
	local function guard()
		assert(not (secure and game.combat), "a secure button can't be changed in combat")
	end
	function methods:SetScript(name, fn) self.scripts[name] = fn end
	function methods:RegisterEvent(name) self.events[name] = true end
	function methods:UnregisterEvent(name) self.events[name] = nil end
	function methods:SetAttribute(name, value) guard() self.attributes[name] = value end
	function methods:SetShown(shown) guard() self.shown = shown and true or false end
	function methods:Show() guard() self.shown = true end
	function methods:Hide() guard() self.shown = false end
	function methods:ClearAllPoints() guard() self.point = nil end
	function methods:SetPoint(...) guard() self.point = { ... } end
	function methods:GetPoint() return unpack(self.point) end
	function methods:StartMoving() guard() self.moving = true end
	function methods:StopMovingOrSizing() guard() self.moving = false end
	function methods:SetText(text) self.text = text end
	function methods:GetWidth() return 140 end
	function methods:GetCenter() return 0, 0 end
	function methods:GetEffectiveScale() return 1 end
	function methods:GetFrameLevel() return 1 end
	function methods:CreateTexture() return newFrame() end
	function methods:CreateFontString() return newFrame() end
	return setmetatable(frame, { __index = function(_, key)
		return methods[key] or function() end
	end })
end

-- The files the game would load, in order
local function addonFiles()
	local files = {}
	for line in io.lines("SkullMarker.toc") do
		line = line:gsub("\r$", "")
		if line ~= "" and line:sub(1, 1) ~= "#" then files[#files + 1] = (line:gsub("\\", "/")) end
	end
	return files
end

-- options.db: saved variables; options.units: { { name =, dead =, mark =, fighting = }, ... }
-- Units are listed nearest first; units[i] has the nameplate "nameplate<i>".
local function newGame(options)
	options = options or {}
	game = { settings = {}, frames = {}, printed = {}, units = options.units or {}, combat = false, cursor = { 0, 0 } }

	SkullMarkerDB = options.db
	UIParent, Minimap, GameTooltip = newFrame(), newFrame(), newFrame()
	GameTooltip_Hide = function() end
	SlashCmdList = {}
	strlower = string.lower
	strtrim = function(text) return text:match("^%s*(.-)%s*$") end
	print = function(text) game.printed[#game.printed + 1] = text end
	issecretvalue = function() return game.secret end
	InCombatLockdown = function() return game.combat end
	GetCursorPosition = function() return unpack(game.cursor) end
	local function find(token)
		if token == "target" then return game.target end
		return game.units[tonumber(token:match("^nameplate(%d+)$"))]
	end
	UnitExists = function(token) return find(token) ~= nil end
	UnitName = function(token) return find(token) and find(token).name end
	UnitIsDead = function(token) return find(token).dead or false end
	UnitAffectingCombat = function(token) return find(token).fighting or false end
	UnitIsUnit = function(a, b) return find(a) ~= nil and find(a) == find(b) end
	SetRaidTarget = function() error("SetRaidTarget is protected") end
	Settings = {
		RegisterVerticalLayoutCategory = function(name)
			return { name = name, GetID = function() return 1 end }
		end,
		RegisterAddOnSetting = function(_, _, key, db, kind, _, default)
			assert(type(default) == kind, "wrong setting type")
			if db[key] == nil then db[key] = default end
			local setting = {}
			function setting:SetValueChangedCallback(fn) self.changed = fn end
			function setting:SetValue(value) db[key] = value self.changed() end
			game.settings[key] = setting
			return setting
		end,
		CreateCheckbox = function() end,
		RegisterAddOnCategory = function(category) game.category = category end,
		OpenToCategory = function(id) game.opened = id end,
	}
	CreateFrame = function(_, name, _, template)
		local frame = newFrame(template == "SecureActionButtonTemplate")
		game.frames[#game.frames + 1] = frame
		if name then _G[name] = frame end
		return frame
	end

	function game.fire(event, ...)
		for _, frame in ipairs(game.frames) do
			if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
		end
	end
	function game.slash(text) SlashCmdList.SKULLMARKER(text) end
	function game.setCombat(combat)
		game.combat = combat
		if not combat then game.fire("PLAYER_REGEN_ENABLED") end
	end
	-- Left-click the floating button: PreClick, its macro, then PostClick
	function game.click()
		SkullMarkerButton.scripts.PreClick(SkullMarkerButton, "LeftButton")
		local name, rest = SkullMarkerButton.attributes.macrotext:match("^/targetexact ([^\n]+)\n(.+)$")
		assert(name, "unexpected macro")
		for _, unit in ipairs(game.units) do
			if unit.name == name then game.target = unit break end
		end
		local plate, afterPlate = rest:match("^/target %[@(nameplate%d+),exists,nodead%]\n(.+)$")
		if plate then
			rest = afterPlate
			local unit = find(plate)
			if unit and not unit.dead then game.target = unit end
		end
		local beforePing = rest:match("^(.+)\n/ping %[@target,group,exists,nodead%]$")
		if beforePing then
			rest = beforePing
			if game.group and game.target and not game.target.dead then game.pinged = game.target end
		end
		local mark = rest:match("^/tm %[exists,nodead%] (!?%d)$")
		assert(mark, "unexpected macro")
		if game.target and not game.target.dead then
			local keep, index = mark:match("^(!?)(%d)$")
			index = tonumber(index)
			game.target.mark = (keep == "!" or game.target.mark ~= index) and index or nil
		end
		SkullMarkerButton.scripts.PostClick(SkullMarkerButton, "LeftButton")
	end

	for _, file in ipairs(addonFiles()) do assert(loadfile(file))("SkullMarker", {}) end
	game.fire("ADDON_LOADED", "SomeOtherAddon")
	game.fire("ADDON_LOADED", "SkullMarker")
	game.fire("PLAYER_LOGIN")
end

local function lastMessage() return game.printed[#game.printed] or "" end

-- Tests -----------------------------------------------------------------------

-- First run
newGame()
check(not SkullMarkerButton.shown, "no floating button at first")
check(SkullMarkerMinimapButton.shown, "minimap button shown by default")
game.slash("")
check(not SkullMarkerButton.shown and lastMessage():find("Target something"), "a target is needed")

-- Create, use and clear the button
local wolf = { name = "Timber Wolf" }
newGame({ units = { wolf, { name = "Young Wolf" } } })
game.target = wolf
SkullMarkerMinimapButton.scripts.OnClick(SkullMarkerMinimapButton, "LeftButton")
check(SkullMarkerButton.shown and SkullMarkerButton.label.text == "Timber Wolf", "button made from the target")
check(SkullMarkerDB.name == "Timber Wolf", "name saved")
game.target = nil
game.click()
check(game.target == wolf and wolf.mark == 8, "click targets the mob and marks it")
game.click()
check(wolf.mark == 8, "a second click doesn't remove the skull")
SkullMarkerMinimapButton.scripts.OnClick(SkullMarkerMinimapButton, "RightButton")
check(not SkullMarkerButton.shown and SkullMarkerDB.name == nil, "right-click clears the button")
SkullMarker_OnAddonCompartmentClick(nil, "LeftButton")
check(SkullMarkerButton.shown, "addon compartment creates it too")
SkullMarker_OnAddonCompartmentClick(nil, "RightButton")
check(not SkullMarkerButton.shown, "and clears it")

-- Dead mobs
local dead = { name = "Timber Wolf", dead = true }
newGame({ units = { dead } })
game.target = dead
game.slash("set")
game.click()
check(dead.mark == nil, "a dead mob isn't marked")

-- Mobs that aren't fighting are preferred
local hurt = { name = "Timber Wolf", fighting = true }
local corpse = { name = "Timber Wolf", dead = true }
local other = { name = "Young Wolf" }
local fresh1, fresh2 = { name = "Timber Wolf" }, { name = "Timber Wolf" }
newGame({ db = { name = "Timber Wolf" }, units = { hurt, corpse, other, fresh1, fresh2 } })
local plain = SkullMarkerButton.attributes.macrotext
game.click()
check(game.target == fresh1 and fresh1.mark == 8, "a mob that isn't fighting is picked and marked")
check(hurt.mark == nil, "the one fighting isn't marked")
check(SkullMarkerButton.attributes.macrotext == plain, "the macro is put back after the click")
game.click()
check(game.target == fresh2, "clicking again moves to the next one")
game.click()
check(game.target == fresh1, "and wraps around")
game.setCombat(true)
check(pcall(game.click) and game.target == hurt, "in combat, the nearest one is targeted")
game.setCombat(false)
game.units = { hurt }
game.click()
check(game.target == hurt, "a fighting mob is still targeted if there is no other")
game.units, game.target = { fresh2, fresh1 }, nil
SkullMarkerButton.scripts.PreClick(SkullMarkerButton, "LeftButton")
check(SkullMarkerButton.attributes.macrotext == plain, "nobody fighting: the game picks the nearest")
game.units, game.secret = { hurt, fresh1 }, true
check(pcall(game.click) and game.target == hurt, "secret values: the nearest one is targeted")

-- Pinging the target for the group
newGame({ db = { name = "Timber Wolf" }, units = { hurt, fresh1 } })
check(game.category and SkullMarkerDB.pingTarget == false, "the option exists and is off by default")
game.group = true
game.click()
check(not game.pinged, "no ping when the option is off")
game.settings.pingTarget:SetValue(true)
game.click()
check(game.pinged == fresh1 and fresh1.mark == 8, "the mob is marked and pinged in a group")
game.pinged, game.group = nil, false
game.click()
check(not game.pinged, "no ping when alone")
game.group = true
game.setCombat(true)
game.click()
check(game.pinged == hurt, "pings in combat too")
check(pcall(game.settings.pingTarget.SetValue, game.settings.pingTarget, false), "the option can change in combat")
game.slash("options")
check(not game.opened and lastMessage():find("in combat"), "the options don't open in combat")
game.setCombat(false)
game.pinged = nil
game.click()
check(not game.pinged, "and the change applies after combat")
game.slash("options")
check(game.opened == 1, "the options open")
newGame({ db = { name = "Timber Wolf", pingTarget = true }, units = { fresh1 } })
game.group = true
game.click()
check(game.pinged == fresh1, "the option is kept for the next session")

-- Names the game keeps secret
newGame({ units = { wolf } })
game.target, game.secret = wolf, true
game.slash("")
check(not SkullMarkerButton.shown and lastMessage():find("Can't read"), "secret name refused")

-- Combat: changes wait until it ends, and the last one wins
newGame({ units = { wolf } })
game.target = wolf
game.setCombat(true)
game.slash("")
check(not SkullMarkerButton.shown, "nothing changes in combat")
game.setCombat(false)
check(SkullMarkerButton.shown, "the button appears after combat")
game.setCombat(true)
game.slash("")
game.slash("clear")
check(SkullMarkerButton.shown, "still there in combat")
game.setCombat(false)
check(not SkullMarkerButton.shown, "cleared after combat")
game.setCombat(true)
game.slash("clear")
game.slash("")
game.setCombat(false)
check(SkullMarkerButton.shown, "the last request wins")

-- Positions
game.setCombat(true)
SkullMarkerButton.scripts.OnDragStart(SkullMarkerButton)
check(not SkullMarkerButton.moving, "no dragging in combat")
game.slash("reset")
check(lastMessage():find("in combat"), "no reset in combat")
game.setCombat(false)
SkullMarkerButton.scripts.OnDragStart(SkullMarkerButton)
SkullMarkerButton.point = { "LEFT", UIParent, "LEFT", 30, 40 }
SkullMarkerButton.scripts.OnDragStop(SkullMarkerButton)
SkullMarkerMinimapButton.scripts.OnDragStart(SkullMarkerMinimapButton)
game.cursor = { 0, 50 }
SkullMarkerMinimapButton.scripts.OnUpdate()
SkullMarkerMinimapButton.scripts.OnDragStop(SkullMarkerMinimapButton)
check(math.abs(SkullMarkerDB.minimapAngle - 90) < 0.01, "minimap button follows the mouse")

-- Next session
game.slash("minimap")
check(not SkullMarkerMinimapButton.shown, "minimap button hidden")
newGame({ db = SkullMarkerDB })
check(SkullMarkerButton.shown and SkullMarkerButton.mobName == "Timber Wolf", "name restored")
check(SkullMarkerButton.point[1] == "LEFT" and SkullMarkerButton.point[4] == 30, "position restored")
check(not SkullMarkerMinimapButton.shown, "minimap button still hidden")
game.slash(" MINIMAP ")
check(SkullMarkerMinimapButton.shown, "and comes back")
game.slash("reset")
check(SkullMarkerButton.point[1] == "CENTER" and SkullMarkerDB.minimapAngle == 220, "positions reset")
check(pcall(game.slash, "nonsense"), "unknown command shows the help")

io.write(("%d checks, %d failures\n"):format(checks, failures))
if failures > 0 then error("tests failed", 0) end
