-- Tracker.lua: times the levels. At login the game is asked for /played (time played in total and on this level, which
-- the realm keeps); from then on the clock runs here, so every level-up is timed to the second, the level you were on
-- when you installed the addon is timed in full, and time spent logged out never counts.
local ADDON, ns = ...
local L, U, C, COLOR = ns.L, ns.U, ns.C, ns.COLOR
local Data = ns.Data

local Tracker = ns:NewModule("Tracker")

local floor, max, min, abs, format = math.floor, math.max, math.min, math.abs, string.format

-- How long after logging out a /reload still continues the session (XP per hour) and the clock.
local RELOAD_GRACE = 300
-- XP per hour needs this much of the session first (a quest turned in right after login is not a pace).
local MIN_RATE_TIME = 120
-- Two level-ups closer together than this are one jump: the level in between was skipped.
local SAME_MOMENT = 2
-- The pace right now: the XP and kills of the last 10 minutes.
local RECENT = 600
-- The level-up line in chat waits (up to this long) for a kill or quest whose XP is still on its way.
local ANNOUNCE_WAIT = 5
-- Level-ups this close together are levels gained at once: one line in chat.
local MERGE = 0.3

Tracker.RELOAD_GRACE, Tracker.RECENT = RELOAD_GRACE, RECENT

-- paused: seconds paused this session (Pause.lua), pausedXP: XP gained while paused, pauses: { start, stop } of the
-- paused stretches of the last 10 minutes; gains and killTimes: { time, XP } of the last 10 minutes.
local function newSession()
	return { start = GetTime(), xp = 0, levels = 0, kills = 0, quests = 0, paused = 0, pausedXP = 0, pauses = {},
		gains = {}, killTimes = {} }
end

Tracker.level = 0
Tracker.session = { start = 0, xp = 0, levels = 0, kills = 0, quests = 0, paused = 0, pausedXP = 0, pauses = {},
	gains = {}, killTimes = {} }
Tracker.xp = { cur = 0, max = 0, level = 0 }

local function readXP()
	local cur = tonumber(U.Plain(UnitXP("player"))) or 0
	local maxXP = tonumber(U.Plain(UnitXPMax("player"))) or 0
	return cur, maxXP
end

function Tracker.MaxLevel()
	if GameRulesUtil and GameRulesUtil.GetEffectiveMaxLevelForPlayer then
		local ok, v = pcall(GameRulesUtil.GetEffectiveMaxLevelForPlayer)
		if ok and type(v) == "number" and v > 0 then
			return v
		end
	end
	local fns = { GetMaxLevelForPlayerExpansion or false, GetMaxPlayerLevel or false }
	for i = 1, #fns do
		if fns[i] then
			local ok, v = pcall(fns[i])
			if ok and type(v) == "number" and v > 0 then
				return v
			end
		end
	end
	return 60
end

function Tracker:AtMax()
	return self.level >= Tracker.MaxLevel()
end

function Tracker:XPDisabled()
	return IsXPUserDisabled ~= nil and IsXPUserDisabled() and true or false
end

---------------------------------------------------------------------------
-- /played. The game prints the answer in chat; when we ask, the chat windows don't get it.
---------------------------------------------------------------------------
local muted = {}
-- Answers still to come for the /played requests made so far, by any addon or the /played command: the chat windows
-- stay muted until every answer that may arrive while they are muted has arrived (or 10 seconds have passed).
local outstanding = 0

if hooksecurefunc and RequestTimePlayed then
	hooksecurefunc("RequestTimePlayed", function()
		outstanding = outstanding + 1
	end)
end

local function restoreChat()
	Tracker.muting = false
	outstanding = 0
	for i = #muted, 1, -1 do
		local frame = muted[i]
		muted[i] = nil
		if not frame:IsEventRegistered("TIME_PLAYED_MSG") then
			frame:RegisterEvent("TIME_PLAYED_MSG")
		end
	end
end

local function muteChat()
	local seen = {}
	local function mute(frame)
		if type(frame) == "table" and not seen[frame] and frame.IsEventRegistered and frame:IsEventRegistered("TIME_PLAYED_MSG") then
			seen[frame] = true
			frame:UnregisterEvent("TIME_PLAYED_MSG")
			muted[#muted + 1] = frame
		end
	end
	for _, name in ipairs(type(CHAT_FRAMES) == "table" and CHAT_FRAMES or {}) do
		mute(_G[name])
	end
	for i = 1, NUM_CHAT_WINDOWS or 10 do
		mute(_G["ChatFrame" .. i])
	end
end

-- loud: the game prints the answer as for /played (the /ltt played command).
function Tracker:RequestPlayed(loud)
	if not RequestTimePlayed then
		return false
	end
	local t = GetTime()
	if not loud and self.lastRequest and t - self.lastRequest < 10 then
		return false
	end
	self.lastRequest = t
	if loud then
		restoreChat()
	elseif not self.muting then
		muteChat()
		self.muting = #muted > 0
		-- Never leave the chat deaf to /played, even if the answer doesn't come.
		C_Timer.After(10, function()
			if Tracker.muting then
				restoreChat()
			end
		end)
	end
	RequestTimePlayed()
	return true
end

function Tracker:SetSync(total, levelTime)
	self.sync = { total = total, level = levelTime, at = GetTime() }
	local c = self.char
	c.played, c.levelPlayed, c.playedAt = floor(total + 0.5), floor(levelTime + 0.5), ns.Now()
	self:JoinEarlier()
	ns:Fire("PLAYED")
end

-- Once /played is known: earlier records of this character (saved under another name) are joined into this one.
function Tracker:JoinEarlier()
	if self.joinChecked then
		return
	end
	self.joinChecked = true
	local c = self.char
	local joined = Data.JoinEarlier(c)
	if #joined == 0 then
		return
	end
	local since = c.first and c.first.level or self.level
	if #joined == 1 then
		ns.Print(L["found this character's earlier level times, saved as %s, and joined them back in. Timing since level %d."],
			Data.Label(joined[1]), since)
	else
		ns.Print(L["found this character's earlier level times in %d records and joined them back in. Timing since level %d."],
			#joined, since)
	end
	ns:Fire("DATA_CHANGED", self.key)
end

function Tracker:OnPlayed(total, levelTime)
	total, levelTime = tonumber(U.Plain(total)), tonumber(U.Plain(levelTime))
	outstanding = max(0, outstanding - 1)
	if self.muting and outstanding == 0 then
		-- The chat windows get the event back after this one has passed them by.
		C_Timer.After(0, restoreChat)
	end
	if not total or not levelTime or not self.char then
		return
	end
	-- A level-up before the first /played answer: /played at that moment is the total minus the time on the new level,
	-- and the level took the difference to /played when it was reached.
	local lvl = self.pending
	if lvl then
		self.pending = nil
		local e = self.char.levels[lvl]
		if e and not e.t then
			local ding = total - levelTime
			e.played = floor(ding + 0.5)
			local reached = Data.PlayedAt(self.char, lvl)
			if reached and ding - reached >= SAME_MOMENT then
				e.t = floor(ding - reached + 0.5)
			end
		end
	end
	self:SetSync(total, levelTime)
end

-- Seconds played on this level (nil until /played answered).
function Tracker:LevelTime()
	local s = self.sync
	if s then
		return s.level + (GetTime() - s.at)
	end
end

-- Seconds played in total: live once /played answered, the last known total before that.
function Tracker:Played()
	local s = self.sync
	if s then
		return s.total + (GetTime() - s.at)
	end
	return self.char and self.char.played
end

-- Seconds spent leveling on this level: its time without the time paused (it stands still while paused).
function Tracker:LevelingTime()
	local t = self:LevelTime()
	if not t then
		return nil
	end
	return max(0, t - ns.Pause:LevelPaused())
end

function Tracker:Synced()
	return self.sync ~= nil
end

---------------------------------------------------------------------------
-- Experience and the session
---------------------------------------------------------------------------
-- cur, max, rested XP, fraction of the level done
function Tracker:XP()
	local cur, maxXP = readXP()
	local rested = tonumber(U.Plain(GetXPExhaustion and GetXPExhaustion())) or 0
	return cur, maxXP, rested, maxXP > 0 and min(1, cur / maxXP) or 0
end

function Tracker:SessionTime()
	return max(0, GetTime() - self.session.start)
end

-- Seconds of this session spent leveling: without the time paused.
function Tracker:ActiveTime()
	return max(0, self:SessionTime() - ns.Pause:SessionPaused())
end

-- XP per hour of leveling this session (nil while there is too little to go on): time paused and the XP gained
-- meanwhile don't count.
function Tracker:Rate()
	local t = self:ActiveTime()
	local xp = self.session.xp - (self.session.pausedXP or 0)
	if t < MIN_RATE_TIME or xp <= 0 then
		return nil
	end
	return xp / t * 3600
end

-- Seconds to the next level at this session's pace.
function Tracker:ETA()
	if self:AtMax() or self:XPDisabled() then
		return nil
	end
	local rate = self:Rate()
	local cur, maxXP = readXP()
	if not rate or maxXP <= 0 then
		return nil
	end
	return max(0, maxXP - cur) / rate * 3600
end

-- Adds an XP gain or a kill to the session's list of the last 10 minutes ({ time, XP }).
function Tracker:Recent(list, value)
	local entries = self.session[list]
	local now = GetTime()
	entries[#entries + 1] = { now, value }
	local keep, n = 0, #entries
	for i = 1, n do
		local e = entries[i]
		if now - e[1] <= RECENT then
			keep = keep + 1
			entries[keep] = e
		end
	end
	for i = keep + 1, n do
		entries[i] = nil
	end
end

-- The XP of the kill or quest that ended a pause, counted as gained while paused because it came in a moment before
-- the game said what it was for: leveling XP after all.
function Tracker:Unpaused(xp)
	local s = self.session
	local moved = min(tonumber(xp) or 0, s.pausedXP or 0)
	if moved > 0 then
		s.pausedXP = s.pausedXP - moved
		self:Recent("gains", moved)
	end
end

-- A kill or quest this session.
function Tracker:Counted(kind)
	local s = self.session
	s[kind] = (s[kind] or 0) + 1
	if kind == "kills" then
		self:Recent("killTimes", 1)
	end
end

-- The pace right now: XP and kills per hour of leveling over the last 10 minutes (the session, while it is shorter;
-- time paused doesn't count); nil early on.
function Tracker:RecentRates()
	local span = min(RECENT, self:SessionTime())
	local active = span - ns.Pause:PausedWithin(span)
	if active < MIN_RATE_TIME then
		return nil
	end
	local now, xp, kills = GetTime(), 0, 0
	for _, e in ipairs(self.session.gains) do
		if now - e[1] <= RECENT then
			xp = xp + e[2]
		end
	end
	for _, e in ipairs(self.session.killTimes) do
		if now - e[1] <= RECENT then
			kills = kills + 1
		end
	end
	return xp / active * 3600, kills / active * 3600
end

-- Kills per hour of leveling this session (nil early on, or without kills).
function Tracker:KillRate()
	local t = self:ActiveTime()
	if t < MIN_RATE_TIME or self.session.kills <= 0 then
		return nil
	end
	return self.session.kills / t * 3600
end

function Tracker:OnXP()
	if not self.char then
		return
	end
	local unitLevel = tonumber(U.Plain(UnitLevel("player")))
	if unitLevel and unitLevel > self.level then
		self:LevelReached(unitLevel)
	end
	local cur, maxXP = readXP()
	local s = self.xp
	-- The XP gained, per level it went into.
	local parts
	if self.level > s.level then
		-- Levelled since the last reading: the rest of the old level, then the new one's XP.
		parts = { { level = s.level, xp = max(0, s.max - s.cur) }, { level = self.level, xp = cur } }
		s.level = self.level
	elseif cur < s.cur then
		-- The XP rolled over before the level-up event came in.
		parts = { { level = self.level, xp = max(0, s.max - s.cur) }, { level = self.level + 1, xp = cur } }
		s.level = self.level + 1
	else
		parts = { { level = self.level, xp = cur - s.cur } }
	end
	local gained = 0
	for _, part in ipairs(parts) do
		gained = gained + part.xp
	end
	s.cur, s.max = cur, maxXP
	self.char.xpCur, self.char.xpMax = cur, maxXP
	if gained > 0 then
		local session = self.session
		session.xp = session.xp + gained
		-- XP while paused (gathering, a low-level quest) isn't the pace of leveling.
		if ns.Pause:On() then
			session.pausedXP = (session.pausedXP or 0) + gained
		else
			self:Recent("gains", gained)
		end
		ns:Fire("XP_GAINED", parts)
	end
	ns:Fire("XP")
end

---------------------------------------------------------------------------
-- Level-ups
---------------------------------------------------------------------------
-- old: the level the time is for (the first of the levels gained), new: the level reached.
function Tracker:Announce(old, new)
	if not ns.S.announce then
		return
	end
	local c = self.char
	local e = c.levels[old]
	local msg, ending
	if Data.Timed(e) then
		local took = C(COLOR.white, U.DurationLong(e.t))
		local notes = {}
		-- The time paused, and the kills and quests of the level (counted from its start).
		local paused = Data.Paused(e)
		if paused then
			notes[#notes + 1] = format(L["%s leveling + %s paused"], U.Duration(e.t - paused), U.Duration(paused))
		end
		local counts = new - old == 1 and type(e.xp) == "number" and not e.partial and Data.CountText(e.kills, e.quests)
		if counts and counts ~= "" then
			notes[#notes + 1] = counts
		end
		if #notes > 0 then
			took = took .. " (" .. table.concat(notes, "; ") .. ")"
		end
		local diff = ns.S.compare and new - old == 1 and Data.Change(c, old)
		if diff and abs(diff) >= 1 then
			local how = diff < 0 and C(COLOR.green, format(L["%s faster"], U.DurationLong(-diff)))
				or C(COLOR.red, format(L["%s slower"], U.DurationLong(diff)))
			msg = format(L["Level %d in %s, %s than the level before"], new, took, how)
		else
			msg = format(L["Level %d in %s"], new, took)
		end
		ending = "."
	else
		msg, ending = format(L["Level %d"], new), "!"
	end
	if new - old > 1 then
		msg = msg .. " " .. format(L["(%d levels at once)"], new - old)
	end
	msg = msg .. ending
	if new >= Tracker.MaxLevel() then
		local played = self:Played()
		msg = msg .. " " .. (played and format(L["That's max level, after %s played."], C(COLOR.white, U.DurationLong(played)))
			or L["That's max level!"])
	end
	ns.Print(msg)
end

-- The game sends one event per level: levels gained together (within MERGE seconds) get one line in chat.
function Tracker:QueueAnnounce(old, new)
	local q = self.queued
	if q then
		if GetTime() - q.at <= MERGE then
			q.to = new
			return
		end
		-- A level-up of its own while the line before still waits: that one goes out now.
		self.queued = nil
		self:Announce(q.from, q.to)
	end
	local line = { from = old, to = new, at = GetTime() }
	self.queued = line
	local function announce()
		if Tracker.queued ~= line then
			return
		end
		-- The kill or quest that finished the level may still wait for its XP.
		if ns.Sources and ns.Sources:Waiting() and GetTime() - line.at < ANNOUNCE_WAIT then
			C_Timer.After(0.3, announce)
			return
		end
		Tracker.queued = nil
		Tracker:Announce(line.from, line.to)
	end
	C_Timer.After(MERGE, announce)
end

function Tracker:LevelReached(newLevel)
	newLevel = tonumber(newLevel)
	local old = self.level
	local c = self.char
	if not c or not newLevel or newLevel <= old or old <= 0 then
		return
	end
	local t, stamp = GetTime(), ns.Now()
	local zone = U.Plain(GetRealZoneText and GetRealZoneText())
	if zone == "" then
		zone = nil
	end
	local played, spent
	if self.sync then
		local since = t - self.sync.at
		played = floor(self.sync.total + since + 0.5)
		spent = self.sync.level + since
	end
	local e = { at = stamp, played = played, zone = zone }
	if spent and spent < SAME_MOMENT and self.lastLevelUp and t - self.lastLevelUp < SAME_MOMENT then
		e.t, e.skipped = 0, true
	elseif spent then
		e.t = max(1, floor(spent + 0.5))
	end
	c.levels[old] = e
	for lvl = old + 1, newLevel - 1 do
		c.levels[lvl] = { t = 0, skipped = true, at = stamp, played = played, zone = zone }
	end
	self.level = newLevel
	self.lastLevelUp = t
	c.level = newLevel
	c.maxLevel = Tracker.MaxLevel()
	if self.sync then
		self.sync = { total = played, level = 0, at = t }
		c.played, c.levelPlayed, c.playedAt = played, 0, stamp
	elseif not e.skipped then
		self.pending = old
	end
	self.session.levels = self.session.levels + (newLevel - old)
	self:QueueAnnounce(old, newLevel)
	ns:Fire("LEVEL_UP", newLevel, old)
end

---------------------------------------------------------------------------
-- Login, reload, logout
---------------------------------------------------------------------------
function Tracker:Enable()
	local me = Data.Me()
	local key = Data.Key(me)
	local there = Data.Get(key)
	if there and there.guid and me.guid and there.guid ~= me.guid then
		Data.MoveAside(key)
		there = nil
	end
	if not there and me.guid then
		-- The same character saved under another key: renamed, or the game changed how it names characters.
		local oldKey = Data.FindGUID(me.guid, key)
		if oldKey then
			Data.Rekey(oldKey, key)
		end
	end
	local c = Data.Ensure(key)
	local level = tonumber(U.Plain(UnitLevel("player"))) or 1
	local _, classFile = UnitClass("player")
	classFile = U.Plain(classFile)
	-- A record from before characters had a GUID, of a deleted character whose name a new one took: start over.
	if not c.guid and c.level and (level < c.level or (c.class and classFile and c.class ~= classFile)) then
		c.levels, c.first, c.played, c.levelPlayed, c.playedAt, c.session = {}, nil, nil, nil, nil, nil
		c.tally, c.lastKills, c.lastQuests, c.xpCur, c.pause = nil, nil, nil, nil, nil
	end
	-- The XP when the character was last seen here (XP gained since then wasn't counted).
	self.loginXP = { level = c.level, cur = c.xpCur }
	c.key = key
	c.guid = me.guid or c.guid
	c.name = me.name or c.name
	c.surname = me.surname
	c.realm = me.realm
	c.class = classFile or c.class
	c.race = U.Plain((UnitRace("player"))) or c.race
	c.faction = U.Plain((UnitFactionGroup("player"))) or c.faction
	c.level = level
	c.maxLevel = Tracker.MaxLevel()
	c.first = c.first or { level = level, at = ns.Now() }
	c.lastSeen = ns.Now()
	self.key, self.char, self.level = key, c, level
	local cur, maxXP = readXP()
	self.xp = { cur = cur, max = maxXP, level = level }
	c.xpCur, c.xpMax = cur, maxXP
	self.session = newSession()

	ns:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, isInitialLogin, isReloadingUi)
		Tracker:OnEnteringWorld(isInitialLogin, isReloadingUi)
	end)
	ns:RegisterEvent("TIME_PLAYED_MSG", function(_, total, levelTime)
		Tracker:OnPlayed(total, levelTime)
	end)
	ns:RegisterEvent("PLAYER_LEVEL_UP", function(_, newLevel)
		Tracker:LevelReached(U.Plain(newLevel))
	end)
	ns:RegisterEvent("PLAYER_LEVEL_CHANGED", function(_, _, newLevel, real)
		if real ~= false then
			Tracker:LevelReached(U.Plain(newLevel))
		end
	end)
	ns:RegisterEvent("PLAYER_XP_UPDATE", function(_, unit)
		if unit == nil or unit == "player" then
			Tracker:OnXP()
		end
	end)
	local function changed()
		ns:Fire("XP")
	end
	ns:RegisterEvent("UPDATE_EXHAUSTION", changed)
	ns:RegisterEvent("PLAYER_UPDATE_RESTING", changed)
	ns:RegisterEvent("ENABLE_XP_GAIN", changed)
	ns:RegisterEvent("DISABLE_XP_GAIN", changed)
	ns:RegisterEvent("PLAYER_LOGOUT", function()
		Tracker:OnLogout()
	end)
end

function Tracker:OnEnteringWorld(_, isReloadingUi)
	if self.entered then
		return
	end
	self.entered = true
	local c = self.char
	local t = ns.Now()
	local saved = c.session
	c.session = nil
	if isReloadingUi and type(saved) == "table" and saved.savedAt and t - saved.savedAt < RELOAD_GRACE then
		local away = max(0, t - saved.savedAt)
		local s = newSession()
		s.start = GetTime() - (tonumber(saved.elapsed) or 0) - away
		s.xp, s.levels = tonumber(saved.xp) or 0, tonumber(saved.levels) or 0
		s.kills, s.quests = tonumber(saved.kills) or 0, tonumber(saved.quests) or 0
		s.paused, s.pausedXP = tonumber(saved.paused) or 0, tonumber(saved.pausedXP) or 0
		-- The last 10 minutes, saved as seconds before logging out.
		for _, list in ipairs({ "gains", "killTimes" }) do
			for _, e in ipairs(type(saved[list]) == "table" and saved[list] or {}) do
				local ago, value = tonumber(e[1]), tonumber(e[2])
				if ago and value and ago + away <= RECENT then
					s[list][#s[list] + 1] = { GetTime() - away - ago, value }
				end
			end
		end
		for _, e in ipairs(type(saved.pauses) == "table" and saved.pauses or {}) do
			local from, to = tonumber(e[1]), tonumber(e[2])
			if from and to and to + away <= RECENT then
				s.pauses[#s.pauses + 1] = { GetTime() - away - from, GetTime() - away - to }
			end
		end
		self.session = s
	end
	ns.Pause:Continue(isReloadingUi)
	if isReloadingUi and c.playedAt and c.played and c.levelPlayed and t - c.playedAt < RELOAD_GRACE then
		local away = max(0, t - c.playedAt)
		self:SetSync(c.played + away, c.levelPlayed + away)
	else
		self:RequestPlayed()
		-- One more try when the realm didn't answer.
		C_Timer.After(20, function()
			if not Tracker.sync then
				Tracker.lastRequest = nil
				Tracker:RequestPlayed()
			end
		end)
	end
end

function Tracker:OnLogout()
	local c = self.char
	if not c then
		return
	end
	-- The paused time so far goes into the level and the session first.
	ns.Pause:OnLogout()
	local stamp = ns.Now()
	c.lastSeen = stamp
	if self.sync then
		c.played, c.levelPlayed, c.playedAt = floor(self:Played() + 0.5), floor(self:LevelTime() + 0.5), stamp
	end
	c.xpCur, c.xpMax = readXP()
	local s, now = self.session, GetTime()
	local function ages(list)
		local out = {}
		for _, e in ipairs(list) do
			if now - e[1] <= RECENT then
				out[#out + 1] = { floor(now - e[1] + 0.5), e[2] }
			end
		end
		return out
	end
	local pauses = {}
	for _, e in ipairs(s.pauses) do
		local stop = e[2] or now
		if now - stop <= RECENT then
			pauses[#pauses + 1] = { floor(now - e[1] + 0.5), floor(now - stop + 0.5) }
		end
	end
	c.session = { xp = s.xp, levels = s.levels, kills = s.kills, quests = s.quests,
		elapsed = floor(self:SessionTime() + 0.5), savedAt = stamp, gains = ages(s.gains), killTimes = ages(s.killTimes),
		paused = floor(s.paused + 0.5), pausedXP = s.pausedXP, pauses = pauses }
end
