--------------------------------------------------------------------------------
-- FiveSecondRule - the strip on the player bar after a spell that costs mana.
--
-- Checks which clients get it, that only a mana cost starts it (a secret spell
-- or cost never does, and never errors), that it runs exactly five seconds and
-- a second mana spell restarts it, that the OnUpdate is attached only while it
-- runs, and that turning it off or disabling the player bar takes it down.
--------------------------------------------------------------------------------

local h = dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\][^/\\]+$") or ".")
	.. "/harness.lua")

-- Spells by id: 1 costs mana, 2 costs rage, 3 is free, 4 has a secret cost.
local SECRET = setmetatable({}, { __eq = function() error("compared a secret") end })
local COSTS = {
	[1] = { { type = 0, cost = 50 } },
	[2] = { { type = 1, cost = 30 } },
	[3] = {},
	[4] = { { type = SECRET, cost = SECRET } },
}

-- The player's class, for the "no mana, no row" check.
local playerClass = "MAGE"

---Load FiveSecondRule.lua (and the DockBar it draws with) as a given client.
local function load(client)
	_G.UnitClass = function() return playerClass, playerClass end
	_G.UIParent = h.widget()
	_G.CreateFrame = function() return h.widget() end
	_G.GetTime = function() return h.now end
	_G.Enum = { PowerType = { Mana = 0 } }
	_G.C_Spell = { GetSpellPowerCost = function(id) return COSTS[id] end }
	---@diagnostic disable-next-line: missing-fields
	_G.PeaversCommons = {
		Client = client,
		Utils = {
			GetDefaultFont = function() return "Fonts\\FRIZQT__.TTF" end,
			SafeSetFont = function() end,
		},
	}

	local PCB = {
		Secret = {
			IsSecret = function(v) return v == nil and false or rawequal(v, SECRET) end,
		},
	}
	for _, file in ipairs({ "/src/UI/DockBar.lua", "/src/Core/FiveSecondRule.lua" }) do
		local path = h.root() .. file
		assert(loadfile(path), "cannot load " .. path)("PeaversCastBar", PCB)
	end
	return PCB.FiveSecondRule
end

local APPEARANCE = { showFiveSecondRule = true, showFiveSecondRuleTime = true, fontSize = 11 }
local PLAYER = { enabled = true }

local function playerBar() return { frame = h.widget() } end

--------------------------------------------------------------------------------
-- Which clients have the rule
--------------------------------------------------------------------------------

h.equal("Forever has the rule", load({ isForever = true }).supported, true)
h.equal("Classic Era has the rule", load({ isClassicEra = true }).supported, true)
h.equal("Anniversary has the rule", load({ isAnniversary = true }).supported, true)
h.equal("Mists has no rule", load({ isMists = true }).supported, false)
h.equal("retail has no rule", load({ isRetail = true }).supported, false)

do
	local rule = load({ isRetail = true })
	rule:Apply(APPEARANCE, playerBar(), PLAYER, false)
	h.equal("retail builds nothing", rule.frame, nil)
end

--------------------------------------------------------------------------------
-- What starts it
--------------------------------------------------------------------------------

do
	local rule = load({ isForever = true })
	h.equal("a mana cost counts", rule.CostsMana(1), true)
	h.equal("a rage cost does not", rule.CostsMana(2), false)
	h.equal("a free spell does not", rule.CostsMana(3), false)
	local ok, secretCost = pcall(rule.CostsMana, 4)
	h.equal("a secret cost does not error", ok, true)
	h.equal("a secret cost does not count", secretCost, false)
	h.equal("a secret spell id does not count", rule.CostsMana(SECRET), false)
	h.equal("an unknown spell does not count", rule.CostsMana(999), false)
	h.equal("no spell id does not count", rule.CostsMana(nil), false)
end

--------------------------------------------------------------------------------
-- Running it
--------------------------------------------------------------------------------

do
	h.now = 1000
	local rule = load({ isForever = true })
	rule:Apply(APPEARANCE, playerBar(), PLAYER, false)
	h.equal("idle: strip hidden", rule.frame:IsShown(), false)
	h.equal("idle: no OnUpdate", rule.frame:GetScript("OnUpdate"), nil)

	h.equal("a free spell starts nothing", rule:OnSpellCast(3), false)
	h.equal("still idle", rule.frame:IsShown(), false)

	h.equal("a mana spell starts it", rule:OnSpellCast(1), true)
	h.equal("strip shown", rule.frame:IsShown(), true)
	h.check("OnUpdate attached", rule.frame:GetScript("OnUpdate") ~= nil)
	h.equal("starts full", rule.strip:GetValue(), 5)
	h.equal("shows 5", rule.text:GetText(), "5")

	h.now = 1002.3
	rule:Update(h.now)
	h.equal("drains", rule.strip:GetValue(), 1000 + 5 - 1002.3)
	h.equal("seconds count down, rounded up", rule.text:GetText(), "3")

	-- Another mana spell restarts the five seconds.
	rule:OnSpellCast(1)
	h.now = 1006
	h.equal("restarted rule still running at 1006", rule:Update(h.now), true)
	h.equal("restarted seconds", rule.text:GetText(), "2")

	h.now = 1007.31
	h.equal("over after five seconds", rule:Update(h.now), false)
	h.equal("strip hidden when over", rule.frame:IsShown(), false)
	h.equal("OnUpdate detached when over", rule.frame:GetScript("OnUpdate"), nil)
end

--------------------------------------------------------------------------------
-- Turning it off
--------------------------------------------------------------------------------

do
	h.now = 2000
	local rule = load({ isForever = true })
	local bar = playerBar()
	rule:Apply(APPEARANCE, bar, PLAYER, false)
	rule:OnSpellCast(1)

	rule:Apply({ showFiveSecondRule = false }, bar, PLAYER, false)
	h.equal("switched off: strip hidden", rule.frame:IsShown(), false)
	h.equal("switched off: no OnUpdate", rule.frame:GetScript("OnUpdate"), nil)
	h.equal("switched off: casts start nothing", rule:OnSpellCast(1), false)

	rule:Apply(APPEARANCE, bar, { enabled = false }, false)
	h.equal("player bar disabled: casts start nothing", rule:OnSpellCast(1), false)

	rule:Apply(APPEARANCE, bar, PLAYER, false)
	h.equal("back on: casts start it again", rule:OnSpellCast(1), true)
end

--------------------------------------------------------------------------------
-- Unlocked for positioning
--------------------------------------------------------------------------------

do
	h.now = 3000
	local rule = load({ isForever = true })
	local bar = playerBar()
	rule:Apply(APPEARANCE, bar, PLAYER, true)
	h.equal("unlocked: preview strip shown", rule.frame:IsShown(), true)
	h.equal("unlocked: preview is still", rule.frame:GetScript("OnUpdate"), nil)
	h.equal("unlocked: casts do not run it", rule:OnSpellCast(1), false)

	rule:Apply(APPEARANCE, bar, PLAYER, false)
	h.equal("locked again: preview gone", rule.frame:IsShown(), false)
	h.equal("locked again: casts run it", rule:OnSpellCast(1), true)
end

--------------------------------------------------------------------------------
-- The row it takes under the cast bar
--------------------------------------------------------------------------------

do
	local rule = load({ isForever = true })
	local bar = playerBar()
	h.equal("a mana class gets a row (gap + 3px fill + border)", rule:Apply(APPEARANCE, bar, PLAYER, false, 0), 7)
	h.equal("switched off takes no row", rule:Apply({ showFiveSecondRule = false }, bar, PLAYER, false, 0), 0)

	playerClass = "WARRIOR"
	rule = load({ isForever = true })
	h.equal("a warrior gets no row", rule:Apply(APPEARANCE, bar, PLAYER, false, 0), 0)
	h.equal("a warrior's casts start nothing", rule:OnSpellCast(1), false)
	playerClass = "MAGE"
end

os.exit(h.report("five second rule"))
