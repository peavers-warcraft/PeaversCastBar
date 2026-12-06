--------------------------------------------------------------------------------
-- FlightTimer - a flight-path journey on the player cast bar.
--
-- Checks that the first flight on a route counts up and is learned on landing,
-- that the next flight on it counts down, that an early landing is not kept as
-- the route's time, that a /reload mid-flight resumes from the saved start but
-- a long gap does not, that a stray stop event cannot end the flight, that a
-- cast mid-flight hands the bar back afterwards, and that turning the timer off
-- takes it down.
--------------------------------------------------------------------------------

---@diagnostic disable: duplicate-set-field

local h = dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\][^/\\]+$") or ".")
	.. "/harness.lua")

local CastBar = h.load()

--------------------------------------------------------------------------------
-- Client stubs: a flight map with three nodes, the taxi, and the clocks
--------------------------------------------------------------------------------

local NODES = {
	{ name = "Stormwind, Elwynn", kind = "CURRENT" },
	{ name = "Ironforge, Dun Morogh", kind = "REACHABLE" },
	{ name = "Sentinel Hill, Westfall", kind = "REACHABLE" },
}

local onTaxi = false
local serverTime = 50000
local ticker

local function installClient()
	_G.UnitOnTaxi = function() return onTaxi end
	_G.TakeTaxiNode = function() end
	_G.TaxiRequestEarlyLanding = function() end
	_G.NumTaxiNodes = function() return #NODES end
	_G.TaxiNodeName = function(slot) return NODES[slot] and NODES[slot].name end
	_G.TaxiNodeGetType = function(slot) return NODES[slot] and NODES[slot].kind end
	_G.GetServerTime = function() return serverTime end
	_G.hooksecurefunc = function(name, hook)
		local original = _G[name]
		_G[name] = function(...)
			original(...)
			hook(...)
		end
	end
	_G.C_Timer = {
		NewTicker = function(_, fn)
			local t = { fn = fn }
			function t:Cancel() if ticker == t then ticker = nil end end
			ticker = t
			return t
		end,
	}
end

local function loadFlightTimer()
	installClient()
	local PCB = {}
	local path = h.root() .. "/src/Core/FlightTimer.lua"
	assert(loadfile(path), "cannot load " .. path)("PeaversCastBar", PCB)
	return PCB.FlightTimer
end

-- Move both clocks on.
local function advance(seconds)
	h.now = h.now + seconds
	serverTime = serverTime + seconds
end

-- Run the ticker the way C_Timer would, once.
local function tick()
	if ticker then ticker.fn() end
end

local APPEARANCE = { showFlightTimer = true, showSpark = true, fontSize = 11 }
local PLAYER = { enabled = true }

local function fire(timer, event)
	local onEvent = timer.events:GetScript("OnEvent")
	onEvent(timer.events, event)
end

-- Open the map, pick a node, and let the client put the player on the taxi.
local function takeOff(timer, slot)
	fire(timer, "TAXIMAP_OPENED")
	TakeTaxiNode(slot)
	onTaxi = true
	tick()
end

local function land(timer)
	onTaxi = false
	fire(timer, "PLAYER_CONTROL_GAINED")
end

local ROUTE = "Stormwind, Elwynn > Ironforge, Dun Morogh"

--------------------------------------------------------------------------------
-- Clock formatting
--------------------------------------------------------------------------------

h.equal("clock: seconds", CastBar.FormatClock(7), "0:07")
h.equal("clock: minutes", CastBar.FormatClock(125), "2:05")
h.equal("clock: hours", CastBar.FormatClock(3725), "1:02:05")
h.equal("clock: never negative", CastBar.FormatClock(-3), "0:00")

--------------------------------------------------------------------------------
-- First flight on a route: counts up, then is learned on landing
--------------------------------------------------------------------------------

_G.PeaversCastBarFlightDB = nil
local timer = loadFlightTimer()
h.equal("supported with the taxi API present", timer.supported, true)

local bar = h.bar(CastBar)
timer:Apply(APPEARANCE, bar, PLAYER)

takeOff(timer, 2)
h.equal("first flight: on the bar", bar.mode, "flight")
h.assertRunning("first flight", bar)
h.equal("first flight: destination shown", bar.spellText:GetText(), "Ironforge, Dun Morogh")
h.equal("first flight: no duration known", bar.flight.duration, nil)
h.equal("first flight: bar full", bar.bar:GetValue(), 1)
h.equal("first flight: clock starts at zero", bar.timeText:GetText(), "0:00")
h.equal("first flight: no spark on an unlearned route", bar:WantsSpark(), false)

advance(65)
bar:OnUpdate(0.016)
h.equal("first flight: counts up", bar.timeText:GetText(), "1:05")
h.equal("first flight: bar still full", bar.bar:GetValue(), 1)

-- A stray stop on the unit mid-flight belongs to nothing on the bar.
bar:OnEvent("UNIT_SPELLCAST_STOP", "player", "guid-X", 1)
h.assertRunning("stray STOP mid-flight leaves the flight alone", bar)
bar:OnEvent("UNIT_SPELLCAST_FAILED", "player", "guid-X", 1)
h.assertRunning("stray FAILED mid-flight leaves the flight alone", bar)

advance(55)
land(timer)
h.assertStopped("landing ends the flight", bar)
h.equal("landing: route learned", PeaversCastBarFlightDB.times[ROUTE], 120)
h.equal("landing: saved flight cleared", PeaversCastBarFlightDB.current, nil)
h.equal("landing: ticker gone", ticker, nil)

for _ = 1, 30 do bar:OnUpdate(0.016) end
h.equal("landing: bar hidden after its fade", bar.frame:IsShown(), false)

--------------------------------------------------------------------------------
-- Second flight on it: counts down
--------------------------------------------------------------------------------

takeOff(timer, 2)
h.equal("known route: duration looked up", bar.flight.duration, 120)
h.equal("known route: starts empty", bar.bar:GetValue(), 0)
h.equal("known route: clock shows the whole route", bar.timeText:GetText(), "2:00")
h.equal("known route: spark on", bar:WantsSpark(), true)

advance(30)
bar:OnUpdate(0.016)
h.equal("known route: a quarter of the way", bar.bar:GetValue(), 0.25)
h.equal("known route: counts down", bar.timeText:GetText(), "1:30")

-- Running long, as a route that got a new stop in it would: full, at zero.
advance(100)
bar:OnUpdate(0.016)
h.equal("overrun: bar held full", bar.bar:GetValue(), 1)
h.equal("overrun: clock held at zero", bar.timeText:GetText(), "0:00")

-- The fallback: no PLAYER_CONTROL_GAINED, only the once-a-second check.
onTaxi = false
tick()
h.assertStopped("the ticker lands a flight the event missed", bar)
h.equal("relearned at the longer time", PeaversCastBarFlightDB.times[ROUTE], 130)
for _ = 1, 30 do bar:OnUpdate(0.016) end

--------------------------------------------------------------------------------
-- Early landing is not the route's time
--------------------------------------------------------------------------------

takeOff(timer, 2)
advance(40)
TaxiRequestEarlyLanding()
advance(5)
land(timer)
h.equal("early landing: route time kept", PeaversCastBarFlightDB.times[ROUTE], 130)
for _ = 1, 30 do bar:OnUpdate(0.016) end

--------------------------------------------------------------------------------
-- A refused flight never boards
--------------------------------------------------------------------------------

fire(timer, "TAXIMAP_OPENED")
TakeTaxiNode(3)
for _ = 1, 60 do
	advance(0.2)
	tick()
end
h.equal("refused: nothing pending", timer.pending, nil)
h.equal("refused: no ticker", ticker, nil)
h.equal("refused: bar not shown", bar.frame:IsShown(), false)

--------------------------------------------------------------------------------
-- /reload mid-flight resumes; a logout does not
--------------------------------------------------------------------------------

takeOff(timer, 2)
advance(50)
tick()
local saved = PeaversCastBarFlightDB.current

-- The reload: a fresh module and bar, the saved variable kept, still flying.
advance(5)
timer = loadFlightTimer()
PeaversCastBarFlightDB.current = saved
bar = h.bar(CastBar)
-- Early in the reload the client may not say yet that the player is flying.
onTaxi = false
timer:Apply(APPEARANCE, bar, PLAYER)
h.equal("reload: not resumed before the client says", bar.frame:IsShown(), false)
h.check("reload: saved flight kept until it does", PeaversCastBarFlightDB.current ~= nil)
-- The loading screen's own pass.
onTaxi = true
timer:Apply(APPEARANCE, bar, PLAYER)
h.equal("reload: flight resumed", bar.mode, "flight")
h.equal("reload: destination kept", bar.spellText:GetText(), "Ironforge, Dun Morogh")
h.equal("reload: picks up where it was", bar.timeText:GetText(), "1:15")
advance(75)
land(timer)
h.equal("reload: a resumed flight is not recorded", PeaversCastBarFlightDB.times[ROUTE], 130)
for _ = 1, 30 do bar:OnUpdate(0.016) end

takeOff(timer, 2)
advance(10)
tick()
saved = PeaversCastBarFlightDB.current
advance(600)
timer = loadFlightTimer()
PeaversCastBarFlightDB.current = saved
bar = h.bar(CastBar)
timer:Apply(APPEARANCE, bar, PLAYER)
h.equal("logout: not resumed", bar.frame:IsShown(), false)
h.equal("logout: saved flight dropped", PeaversCastBarFlightDB.current, nil)
onTaxi = false

--------------------------------------------------------------------------------
-- A cast mid-flight takes the bar, then hands it back
--------------------------------------------------------------------------------

takeOff(timer, 2)
h.startCast(bar, "guid-C", 55, 1)
h.equal("cast mid-flight: the cast has the bar", bar.mode, "manual")
h.casting = nil
bar:OnEvent("UNIT_SPELLCAST_STOP", "player", "guid-C", 55)
for _ = 1, 30 do bar:OnUpdate(0.016) end
h.equal("cast mid-flight: flight back afterwards", bar.mode, "flight")
h.assertRunning("cast mid-flight: flight running again", bar)

--------------------------------------------------------------------------------
-- Turning it off takes it down; the player bar being off does too
--------------------------------------------------------------------------------

timer:Apply({ showFlightTimer = false }, bar, PLAYER)
h.assertStopped("turned off: flight taken down", bar)
h.equal("turned off: no ticker", ticker, nil)
for _ = 1, 30 do bar:OnUpdate(0.016) end

-- Turned back on while still flying: the saved flight comes back.
timer:Apply(APPEARANCE, bar, PLAYER)
h.equal("turned on again mid-flight: resumed", bar.mode, "flight")

bar:SetEnabled(false)
timer:Apply(APPEARANCE, bar, { enabled = false })
h.equal("player bar off: flight dropped", timer.flight, nil)
h.equal("player bar off: bar hidden", bar.frame:IsShown(), false)

-- And with no flight map open there is nothing for a hooked TakeTaxiNode to do.
TakeTaxiNode(2)
h.equal("inactive: a taxi request is ignored", timer.pending, nil)

os.exit(h.report("flight timer"))
