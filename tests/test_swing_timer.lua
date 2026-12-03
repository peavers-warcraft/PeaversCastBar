--------------------------------------------------------------------------------
-- SwingTimer - the auto-attack rows under the player bar on WoW Forever.
--
-- Checks that only a client with C_SwingTimer gets it, that rows go to the
-- weapons the player has (and stay put while speeds are secret in combat),
-- that PLAYER_SWING runs the right row for exactly its duration, that a secret
-- duration falls back to the weapon's last readable speed, and that nothing
-- stays attached between swings.
--------------------------------------------------------------------------------

local h = dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\][^/\\]+$") or ".")
	.. "/harness.lua")

local SECRET = setmetatable({}, {
	__eq = function() error("compared a secret") end,
	__lt = function() error("compared a secret") end,
	__le = function() error("compared a secret") end,
})
local function isSecret(v) return rawequal(v, SECRET) end

-- UnitAttackSpeed's three returns: main hand, off hand, ranged.
local speeds

local function load(withSwingAPI)
	speeds = { 2.6, nil, 3.0 }
	_G.UIParent = h.widget()
	_G.CreateFrame = function() return h.widget() end
	_G.GetTime = function() return h.now end
	_G.Enum = { PlayerSwingType = { MainHand = 0, OffHand = 1, Ranged = 2 } }
	_G.C_SwingTimer = withSwingAPI and {} or nil
	_G.UnitAttackSpeed = function() return speeds[1], speeds[2], speeds[3] end
	---@diagnostic disable-next-line: missing-fields
	_G.PeaversCommons = {
		Utils = {
			GetDefaultFont = function() return "Fonts\\FRIZQT__.TTF" end,
			SafeSetFont = function() end,
		},
	}

	local PCB = {
		Secret = {
			IsSecret = isSecret,
			Number = function(v)
				if isSecret(v) or type(v) ~= "number" then return nil end
				return v
			end,
			Safe = function(fn, ...)
				if type(fn) ~= "function" then return nil end
				return fn(...)
			end,
		},
	}
	for _, file in ipairs({ "/src/UI/DockBar.lua", "/src/Core/SwingTimer.lua" }) do
		local path = h.root() .. file
		assert(loadfile(path), "cannot load " .. path)("PeaversCastBar", PCB)
	end
	return PCB.SwingTimer
end

local APPEARANCE = { showSwingTimer = true, fontSize = 11 }
local PLAYER = { enabled = true }
local function playerBar() return { frame = h.widget() } end

--------------------------------------------------------------------------------
-- Which clients
--------------------------------------------------------------------------------

h.equal("Forever (C_SwingTimer) has it", load(true).supported, true)
h.equal("no C_SwingTimer, no swing timer", load(false).supported, false)
do
	local swing = load(false)
	h.equal("unsupported takes no row", swing:Apply(APPEARANCE, playerBar(), PLAYER, false, 0), 0)
	h.equal("unsupported builds nothing", swing.rows, nil)
end

--------------------------------------------------------------------------------
-- Rows go to the weapons the player has
--------------------------------------------------------------------------------

do
	local swing = load(true)
	local bar = playerBar()
	-- Main hand and ranged, no off hand: two rows of gap + 4px fill + border.
	h.equal("two weapons, two rows", swing:Apply(APPEARANCE, bar, PLAYER, false, 0), 16)
	h.equal("main hand row in use", swing.rows.mainhand.inUse, true)
	h.equal("no off hand row", swing.rows.offhand.inUse, false)
	h.equal("ranged row in use", swing.rows.ranged.inUse, true)

	speeds[2] = 2.4
	h.equal("an off hand adds a row", swing:Apply(APPEARANCE, bar, PLAYER, false, 0), 24)

	-- In combat the speeds go secret: the rows stay where they are.
	speeds = { SECRET, SECRET, SECRET }
	local ok, height = pcall(swing.Apply, swing, APPEARANCE, bar, PLAYER, false, 0)
	h.equal("secret speeds do not error", ok, true)
	h.equal("secret speeds keep the rows", height, 24)

	h.equal("ranged row can be switched off",
		swing:Apply({ showSwingTimer = true, showSwingTimerRanged = false }, bar, PLAYER, false, 0), 16)
	h.equal("swing timer off takes no row",
		swing:Apply({ showSwingTimer = false }, bar, PLAYER, false, 0), 0)
	h.equal("player bar disabled takes no row",
		swing:Apply(APPEARANCE, bar, { enabled = false }, false, 0), 0)
end

--------------------------------------------------------------------------------
-- Swings
--------------------------------------------------------------------------------

do
	h.now = 5000
	local swing = load(true)
	swing:Apply(APPEARANCE, playerBar(), PLAYER, false, 0)
	local mh, ranged = swing.rows.mainhand, swing.rows.ranged

	h.equal("idle: main hand hidden", mh.frame:IsShown(), false)
	h.equal("idle: no OnUpdate", mh.frame:GetScript("OnUpdate"), nil)

	h.equal("a main hand swing runs its row", swing:OnSwing(2.5, 0), true)
	h.equal("main hand shown", mh.frame:IsShown(), true)
	h.check("main hand OnUpdate attached", mh.frame:GetScript("OnUpdate") ~= nil)
	h.equal("ranged untouched", ranged.frame:IsShown(), false)
	h.equal("starts empty", mh.strip:GetValue(), 0)

	h.now = 5001.25
	swing:UpdateRow(mh, h.now)
	h.equal("halfway", mh.strip:GetValue(), 0.5)

	h.now = 5002.5
	h.equal("over when the swing lands", swing:UpdateRow(mh, h.now), false)
	h.equal("hidden between swings", mh.frame:IsShown(), false)
	h.equal("nothing attached between swings", mh.frame:GetScript("OnUpdate"), nil)

	h.equal("an off hand swing without an off hand row is ignored", swing:OnSwing(2.4, 1), false)
	h.equal("an unknown swing type is ignored", swing:OnSwing(2.4, 7), false)
	h.equal("a secret swing type is ignored", swing:OnSwing(2.4, SECRET), false)
	h.equal("a zero duration is ignored", swing:OnSwing(0, 0), false)

	-- A secret duration: the weapon's last readable speed (2.6) stands in.
	h.now = 6000
	local ok, ran = pcall(swing.OnSwing, swing, SECRET, 0)
	h.equal("secret duration does not error", ok, true)
	h.equal("secret duration still runs the row", ran, true)
	h.now = 6001.3
	swing:UpdateRow(mh, h.now)
	h.check("secret duration uses the last readable speed",
		math.abs(mh.strip:GetValue() - 0.5) < 1e-6, tostring(mh.strip:GetValue()))
end

--------------------------------------------------------------------------------
-- Seconds and preview
--------------------------------------------------------------------------------

do
	h.now = 7000
	local swing = load(true)
	local bar = playerBar()
	swing:Apply({ showSwingTimer = true, showSwingTimerTime = true }, bar, PLAYER, false, 0)
	swing:OnSwing(2.0, 2)
	h.equal("ranged seconds", swing.rows.ranged.text:GetText(), "2.0")
	h.now = 7000.55
	swing:UpdateRow(swing.rows.ranged, h.now)
	h.equal("seconds count down, truncated", swing.rows.ranged.text:GetText(), "1.4")

	swing:Apply(APPEARANCE, bar, PLAYER, true, 0)
	h.equal("unlocked: preview shown", swing.rows.mainhand.frame:IsShown(), true)
	h.equal("unlocked: swings do not run it", swing:OnSwing(2.0, 0), false)
	swing:Apply(APPEARANCE, bar, PLAYER, false, 0)
	h.equal("locked again: preview gone", swing.rows.mainhand.frame:IsShown(), false)
end

os.exit(h.report("swing timer"))
