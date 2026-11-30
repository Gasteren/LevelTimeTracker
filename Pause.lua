-- Pause.lua: the pause button, for time that isn't leveling: waiting for friends, crafting, fishing and the like. While
-- paused the clock runs on as /played does, but the time counts apart: a level keeps both, "6h 00m (4h leveling + 2h
-- paused)", and records, comparisons and XP per hour go by the leveling time. A kill or a quest that gives XP ends the
-- pause by itself; gathering, exploring and quests worth only a little XP (low-level ones) don't.
local ADDON, ns = ...
local L, U, C, COLOR = ns.L, ns.U, ns.C, ns.COLOR

local Pause = ns:NewModule("Pause")

local floor, max = math.floor, math.max

-- Saved with the character, c.pause: { on = true while paused, level, done = seconds paused on that level so far,
-- ran = seconds of the pause going on when the game last saved, savedAt = when (realm time) }.
-- While the game runs: since = GetTime() from which the paused time isn't in done (and the session) yet, startedAt =
-- when the pause going on began (logged-in time only).
Pause.since, Pause.startedAt = nil, nil

-- The character's pause record, on the level it is on.
local function record()
	local T = ns.Tracker
	local p = T.char.pause
	if type(p) ~= "table" then
		p = {}
		T.char.pause = p
	end
	if p.level ~= T.level then
		p.level, p.done = T.level, 0
	end
	p.done = tonumber(p.done) or 0
	return p
end

function Pause:On()
	local c = ns.Tracker.char
	return c ~= nil and type(c.pause) == "table" and c.pause.on == true
end

local function running()
	return Pause.since and max(0, GetTime() - Pause.since) or 0
end

-- Seconds of the pause going on (0 when not paused).
function Pause:Current()
	return self.startedAt and max(0, GetTime() - self.startedAt) or 0
end

-- Seconds paused on this level.
function Pause:LevelPaused()
	local T = ns.Tracker
	local p = T.char and T.char.pause
	local done = type(p) == "table" and p.level == T.level and tonumber(p.done) or 0
	return done + running()
end

-- Seconds paused this session.
function Pause:SessionPaused()
	return (tonumber(ns.Tracker.session.paused) or 0) + running()
end

-- Seconds paused in the last `span` seconds.
function Pause:PausedWithin(span)
	local now = GetTime()
	local from, total = now - span, 0
	for _, seg in ipairs(ns.Tracker.session.pauses or {}) do
		local a, b = max(seg[1], from), seg[2] or now
		if b > a then
			total = total + b - a
		end
	end
	return total
end

-- The paused time since `since` goes into the level and the session.
local function bank(now)
	if not Pause.since then
		return
	end
	local p = ns.Tracker.char.pause
	local d = max(0, now - Pause.since)
	p.done = (tonumber(p.done) or 0) + d
	local s = ns.Tracker.session
	s.paused = (tonumber(s.paused) or 0) + d
	Pause.since = now
end

-- A stretch of paused time starts (the session keeps those of its last 10 minutes, for the pace right now).
local function begin(at)
	local s = ns.Tracker.session
	local list, keep = s.pauses, {}
	for _, seg in ipairs(list) do
		if not seg[2] or at - seg[2] <= ns.Tracker.RECENT then
			keep[#keep + 1] = seg
		end
	end
	keep[#keep + 1] = { at }
	s.pauses = keep
	Pause.since = at
end

local function finish(now)
	bank(now)
	Pause.since = nil
	local list = ns.Tracker.session.pauses
	local last = list[#list]
	if last and not last[2] then
		last[2] = now
	end
end

function Pause:Start()
	local T = ns.Tracker
	if not T.char then
		return false
	end
	if T:AtMax() then
		ns.Print(L["there's nothing to pause at max level."])
		return false
	end
	local p = record()
	if p.on then
		return true
	end
	p.on = true
	local now = GetTime()
	self.startedAt = now
	begin(now)
	ns.Print(L["paused. From now on the time counts apart from your leveling. A kill or quest that gives XP ends the pause."])
	ns:Fire("PAUSE", true)
	return true
end

local RESUMED = {
	kill = L["leveling again: a kill gave XP, after %s paused."],
	quest = L["leveling again: a quest gave XP, after %s paused."],
}

-- reason: "kill" or "quest" (it gave XP), "quiet" (no line in chat), nil (the player).
function Pause:Stop(reason)
	if not self:On() then
		return false
	end
	local ran = self:Current()
	finish(GetTime())
	local p = record()
	p.on, p.ran, p.savedAt = nil, nil, nil
	self.startedAt = nil
	if reason ~= "quiet" then
		ns.Print(RESUMED[reason] or L["leveling again, after %s paused."], C(COLOR.white, U.DurationLong(ran)))
	end
	ns:Fire("PAUSE", false)
	return true
end

function Pause:Toggle()
	if self:On() then
		return self:Stop()
	end
	return self:Start()
end

-- Options > Reset this character: the paused time goes too, and a pause ends.
function Pause:Reset()
	if self.since then
		finish(GetTime())
	end
	self.since, self.startedAt = nil, nil
	ns.Tracker.char.pause = nil
	ns:Fire("PAUSE", false)
end

-- At login, once the session is back: a pause goes on. The few seconds of a /reload count as paused, time logged out
-- doesn't (as for /played).
function Pause:Continue(isReloadingUi)
	local T = ns.Tracker
	if type(T.char.pause) ~= "table" or self.since then
		return
	end
	-- A level gained without Level Time Tracker starts with no paused time.
	local p = record()
	if not p.on then
		return
	end
	if T:AtMax() then
		p.on, p.ran, p.savedAt = nil, nil, nil
		return
	end
	local now, away = GetTime(), 0
	local saved = tonumber(p.savedAt)
	if isReloadingUi and saved then
		local gap = ns.Now() - saved
		if gap >= 0 and gap < T.RELOAD_GRACE then
			away = gap
		end
	end
	self.startedAt = now - away - (tonumber(p.ran) or 0)
	begin(now - away)
	p.savedAt = nil
end

-- Logging out or a /reload: the paused time so far is saved; the pause goes on at the next login.
function Pause:OnLogout()
	if not self:On() then
		return
	end
	local p = ns.Tracker.char.pause
	p.ran = floor(self:Current() + 0.5)
	finish(GetTime())
	p.savedAt = ns.Now()
end

-- A level-up: the paused time of the level goes with it (a level reached while paused, with XP from gathering, say,
-- takes its part up to the ding); the pause goes on, except at max level.
ns:On("LEVEL_UP", function(new, old)
	local T = ns.Tracker
	local c = T.char
	local p = c and c.pause
	if type(p) ~= "table" then
		return
	end
	bank(GetTime())
	if p.level == old then
		local done = tonumber(p.done) or 0
		local e = c.levels[old]
		if done >= 0.5 and type(e) == "table" and not e.skipped then
			e.paused = floor(done + 0.5)
		end
	end
	p.level, p.done = new, 0
	if p.on and T:AtMax() then
		Pause:Stop("quiet")
	end
end)

-- A kill or a quest that gives XP: back to leveling (small: a quest worth only a little XP, which doesn't). early: its
-- XP came in a moment before, still paused; it is leveling XP all the same.
ns:On("SOURCE", function(kind, xp, small, early)
	if not small and Pause:On() then
		Pause:Stop(kind)
		if early then
			ns.Tracker:Unpaused(xp)
		end
	end
end)
