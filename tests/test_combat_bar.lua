--------------------------------------------------------------------------------
-- CombatBar - the row under the player bar shown while in combat.
--
-- Checks that combat start shows it and combat end hides it, from either the
-- combat-lockdown events or the player's combat flag (UNIT_FLAGS), that a
-- secret flag falls back to InCombatLockdown, that a /reload mid-fight picks
-- the fight up, that it never runs an OnUpdate, and that turning it off or
-- disabling the player bar takes it down.
--------------------------------------------------------------------------------

local h = dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\][^/\\]+$") or ".")
	.. "/harness.lua")

local SECRET = setmetatable({}, { __eq = function() error("compared a secret") end })

-- What the client would answer. The combat flag can also be SECRET, which is not a boolean.
---@type any
local affecting = false -- UnitAffectingCombat("player")
local lockdown = false  -- InCombatLockdown()

local function load()
	_G.UIParent = h.widget()
	_G.CreateFrame = function() return h.widget() end
	_G.GetTime = function() return h.now end
	_G.UnitAffectingCombat = function() return affecting end
	_G.InCombatLockdown = function() return lockdown end
	---@diagnostic disable-next-line: missing-fields
	_G.PeaversCommons = {
		Utils = {
			GetDefaultFont = function() return "Fonts\\FRIZQT__.TTF" end,
			SafeSetFont = function() end,
		},
	}

	local PCB = { Secret = { IsSecret = function(v) return rawequal(v, SECRET) end } }
	for _, file in ipairs({ "/src/UI/DockBar.lua", "/src/Core/CombatBar.lua" }) do
		local path = h.root() .. file
		assert(loadfile(path), "cannot load " .. path)("PeaversCastBar", PCB)
	end
	return PCB.CombatBar
end

local APPEARANCE = { showCombatBar = true, showCombatBarText = true, fontSize = 11 }
local PLAYER = { enabled = true }

local function playerBar() return { frame = h.widget() } end

local function reset() affecting, lockdown = false, false end

h.equal("offered on every client", load().supported, true)

--------------------------------------------------------------------------------
-- The combat-lockdown events
--------------------------------------------------------------------------------

do
	reset()
	local bar = load()
	bar:Apply(APPEARANCE, playerBar(), PLAYER, false)
	h.equal("out of combat: hidden", bar.frame:IsShown(), false)
	h.equal("labelled", bar.text:GetText(), "In combat")
	h.equal("never an OnUpdate", bar.frame:GetScript("OnUpdate"), nil)

	-- The flag can still read false inside the start handler; the event wins.
	bar:OnCombatEvent("PLAYER_REGEN_DISABLED")
	h.equal("combat starts: shown", bar.frame:IsShown(), true)
	h.equal("full strip", bar.strip:GetValue(), 1)
	h.equal("still no OnUpdate", bar.frame:GetScript("OnUpdate"), nil)

	affecting = false
	bar:OnCombatEvent("PLAYER_REGEN_ENABLED")
	h.equal("combat ends: hidden", bar.frame:IsShown(), false)
end

--------------------------------------------------------------------------------
-- The combat flag alone, for when the lockdown pair never arrives
--------------------------------------------------------------------------------

do
	reset()
	local bar = load()
	bar:Apply(APPEARANCE, playerBar(), PLAYER, false)

	affecting = true
	bar:OnCombatEvent("UNIT_FLAGS")
	h.equal("flag on: shown", bar.frame:IsShown(), true)

	bar:OnCombatEvent("UNIT_FLAGS")
	h.equal("an unrelated flag change keeps it", bar.frame:IsShown(), true)

	affecting = false
	bar:OnCombatEvent("UNIT_FLAGS")
	h.equal("flag off: hidden", bar.frame:IsShown(), false)

	-- Secret flag: InCombatLockdown answers instead.
	affecting, lockdown = SECRET, true
	local ok = pcall(bar.OnCombatEvent, bar, "UNIT_FLAGS")
	h.equal("a secret flag does not error", ok, true)
	h.equal("secret flag, locked down: shown", bar.frame:IsShown(), true)
	lockdown = false
	bar:OnCombatEvent("UNIT_FLAGS")
	h.equal("secret flag, lockdown over: hidden", bar.frame:IsShown(), false)

	-- Combat end with the flag still secret: the event is trusted.
	bar:OnCombatEvent("PLAYER_REGEN_DISABLED")
	bar:OnCombatEvent("PLAYER_REGEN_ENABLED")
	h.equal("end event with a secret flag: hidden", bar.frame:IsShown(), false)
end

--------------------------------------------------------------------------------
-- Reload mid-fight, turning it off
--------------------------------------------------------------------------------

do
	reset()
	affecting = true
	local bar = load()
	local frame = playerBar()
	bar:Apply(APPEARANCE, frame, PLAYER, false)
	h.equal("applied mid-fight: shown", bar.frame:IsShown(), true)

	h.equal("switched off takes no row", bar:Apply({ showCombatBar = false }, frame, PLAYER, false, 0), 0)
	h.equal("switched off: hidden", bar.frame:IsShown(), false)
	bar:OnCombatEvent("PLAYER_REGEN_DISABLED")
	h.equal("switched off: combat shows nothing", bar.frame:IsShown(), false)

	bar:Apply(APPEARANCE, frame, { enabled = false }, false)
	bar:OnCombatEvent("PLAYER_REGEN_DISABLED")
	h.equal("player bar disabled: combat shows nothing", bar.frame:IsShown(), false)

	h.equal("back on: a row (gap + 3px fill + border)", bar:Apply(APPEARANCE, frame, PLAYER, false, 0), 7)
	h.equal("back on, still fighting: shown", bar.frame:IsShown(), true)
end

--------------------------------------------------------------------------------
-- Unlocked for positioning
--------------------------------------------------------------------------------

do
	reset()
	local bar = load()
	local frame = playerBar()
	bar:Apply(APPEARANCE, frame, PLAYER, true)
	h.equal("unlocked: shown out of combat", bar.frame:IsShown(), true)
	bar:OnCombatEvent("PLAYER_REGEN_DISABLED")
	bar:OnCombatEvent("PLAYER_REGEN_ENABLED")
	h.equal("unlocked: stays through a fight", bar.frame:IsShown(), true)

	bar:Apply(APPEARANCE, frame, PLAYER, false)
	h.equal("locked again: hidden", bar.frame:IsShown(), false)
end

os.exit(h.report("combat bar"))
