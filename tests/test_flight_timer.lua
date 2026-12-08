--------------------------------------------------------------------------------
-- FlightTimer - a flight-path journey on the player cast bar.
--
-- Checks that the first flight on a route counts up and is learned on landing,
-- that the next flight on it counts down, that an early landing is not kept as
-- the route's time, that a /reload mid-flight resumes from the saved start but
-- a long gap does not, that a stray stop event cannot end the flight, that a
-- cast mid-flight hands the bar back afterwards, that turning the timer off
-- takes it down, and that a route not flown yet counts down from an estimate
-- measured off the flight map and calibrated by the learned routes.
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

--------------------------------------------------------------------------------
-- A route not flown yet counts down from an estimate
--
-- A map 20000 by 10000 yards. Ironforge is 1000 yd north of Stormwind, and the
-- route to Sentinel Hill goes by way of Ironforge: 1000 yd, then 2828.4 yd.
--------------------------------------------------------------------------------

local POSITIONS = { { x = 0.5, y = 0.5 }, { x = 0.5, y = 0.4 }, { x = 0.4, y = 0.6 } }
local HOPS = { [2] = { { 1, 2 } }, [3] = { { 1, 2 }, { 2, 3 } } }
local VIA_IRONFORGE = 1000 + math.sqrt(2000 ^ 2 + 2000 ^ 2)
local SENTINEL = "Stormwind, Elwynn > Sentinel Hill, Westfall"

local function near(a, b) return type(a) == "number" and math.abs(a - b) < 0.05 end

local function installMap()
	_G.GetTaxiMapID = function() return 1415 end
	_G.C_Map = { GetMapWorldSize = function() return 20000, 10000 end }
	_G.TaxiNodePosition = function(slot)
		local p = POSITIONS[slot]
		if p then return p.x, p.y end
	end
	_G.GetNumRoutes = function(slot) return HOPS[slot] and #HOPS[slot] or 0 end
	_G.TaxiGetNodeSlot = function(slot, hop, isSource)
		local step = HOPS[slot] and HOPS[slot][hop]
		if step then return isSource and step[1] or step[2] end
	end
end

-- Learned before path lengths were kept: a time and nothing else.
_G.PeaversCastBarFlightDB = { times = { [ROUTE] = 100 } }
timer = loadFlightTimer()
installMap()
bar = h.bar(CastBar)
timer:Apply(APPEARANCE, bar, PLAYER)

fire(timer, "TAXIMAP_OPENED")
h.check("map: path follows the hops", near(timer.mapPaths[3], VIA_IRONFORGE))
h.equal("map: measured in yards", timer.mapUnit, "yd")
h.equal("map: no path to where you are", timer.mapPaths[1], nil)

TakeTaxiNode(3)
onTaxi = true
tick()
h.check("estimate: from the learned route's pace",
	near(bar.flight.duration, VIA_IRONFORGE * 100 / 1000))
h.equal("estimate: marked as one", bar.flight.estimated, true)
h.equal("estimate: starts empty", bar.bar:GetValue(), 0)
h.equal("estimate: counts down, marked", bar.timeText:GetText(), "~6:23")
h.check("estimate: kept for a /reload", near(PeaversCastBarFlightDB.current.estimate, 382.84))

advance(100)
bar:OnUpdate(0.016)
h.equal("estimate: counting down", bar.timeText:GetText(), "~4:43")

advance(300)
land(timer)
h.equal("estimate: the real time is learned", PeaversCastBarFlightDB.times[SENTINEL], 400)
h.check("estimate: its length kept with it",
	near(PeaversCastBarFlightDB.paths[SENTINEL].length, VIA_IRONFORGE))
h.equal("estimate: its unit kept with it", PeaversCastBarFlightDB.paths[SENTINEL].unit, "yd")
for _ = 1, 30 do bar:OnUpdate(0.016) end

takeOff(timer, 3)
h.equal("learned beats estimated", bar.flight.duration, 400)
h.equal("learned: not marked", bar.flight.estimated, nil)
h.equal("learned: clock unmarked", bar.timeText:GetText(), "6:40")
advance(400)
land(timer)
for _ = 1, 30 do bar:OnUpdate(0.016) end

-- A kept length calibrates from anywhere, with no map open to measure from.
timer.mapPaths = nil
h.check("rate: from kept lengths alone", near(timer:Rate("yd"), 400 / VIA_IRONFORGE))
h.equal("rate: nothing in another unit", timer:Rate("map:9"), nil)

-- No hops to follow: as the crow flies.
_G.TaxiGetNodeSlot = nil
fire(timer, "TAXIMAP_OPENED")
h.check("no hops: straight line", near(timer.mapPaths[3], math.sqrt(2000 ^ 2 + 1000 ^ 2)))

-- The retail flight map's positions, preferred where it gives them.
installMap()
_G.TaxiNodePosition = nil
_G.C_TaxiMap = { GetAllTaxiNodes = function()
	local all = {}
	for slot, p in ipairs(POSITIONS) do
		all[#all + 1] = { slotIndex = slot, name = NODES[slot].name, position = { x = p.x, y = p.y } }
	end
	return all
end }
fire(timer, "TAXIMAP_OPENED")
h.check("C_TaxiMap positions: same path", near(timer.mapPaths[3], VIA_IRONFORGE))

-- A map that will not say how big it is is measured in its own units.
_G.C_Map = nil
fire(timer, "TAXIMAP_OPENED")
h.equal("no world size: map units", timer.mapUnit, "map:1415")
-- Calibrated by the two learned routes from here, measured now in the same
-- units, and not by the kept length, which is in yards.
h.check("no world size: calibrated in its own units",
	near(timer:Estimate({ length = 1, unit = "map:1415" }), 500 / (0.1 + 0.1 + math.sqrt(0.05))))

-- A map that throws is no reason to lose the flight.
_G.GetNumRoutes = function() error("boom") end
_G.C_TaxiMap = nil
_G.TaxiNodePosition = function() error("boom") end
fire(timer, "TAXIMAP_OPENED")
h.equal("throwing map: no paths", timer.mapPaths and next(timer.mapPaths), nil)
takeOff(timer, 2)
h.equal("throwing map: still flies", bar.mode, "flight")
h.equal("throwing map: learned route still counts down", bar.flight.duration, 100)
land(timer)

os.exit(h.report("flight timer"))
