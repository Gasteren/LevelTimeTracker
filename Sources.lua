-- Sources.lua: where the XP comes from. Kills (the game's "Boar dies, you gain 120 experience.") and quests turned
-- in are counted per level with the XP each gave; the rest of a level's XP (exploring, gathering and the like) is
-- other XP. The last kills and quests also tell about how many more the level takes.
--
-- The game reports a kill or a quest before its XP comes in, and the XP of the one that finishes a level partly lands
-- in the next level. Every report waits for its XP and follows it, so it counts for the level it finished.
local ADDON, ns = ...
local U = ns.U

local Sources = ns:NewModule("Sources")

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

-- Seconds a report waits for its XP, and XP that came in first waits for its report.
local WAIT, LATE = 5, 1
-- How many of the last kills and quests the estimates go by.
local KEEP = 10

local pending = {} -- reports whose XP hasn't (all) come in: { kind, left, at, level, counted }
-- The last XP that came in without a report: a kill line may come right after its XP. { at, total, parts = { level,
-- left } }
local loose
local changed = false -- a finished level got more

---------------------------------------------------------------------------
-- The game's kill line
---------------------------------------------------------------------------
local killPattern, killCapture

-- The XP in "Boar dies, you gain 120 experience." (also with a rested, group or raid part after it); nil for any other
-- line, "You gain 50 experience." included.
function Sources.KillXP(text)
	if killPattern == nil then
		killPattern = false
		local fmt = COMBATLOG_XPGAIN_FIRSTPERSON
		if type(fmt) == "string" then
			local pattern, kinds = U.FormatPattern(fmt)
			for i, kind in ipairs(kinds) do
				if kind == "d" then
					killPattern, killCapture = pattern, i
					break
				end
			end
		end
	end
	if not killPattern or type(text) ~= "string" then
		return nil
	end
	local captures = { text:match(killPattern) }
	return tonumber(captures[killCapture])
end

---------------------------------------------------------------------------
-- The counts of a level
---------------------------------------------------------------------------
-- A finished level keeps its counts in its entry of levels; the level in progress (and the next one, for XP that rolled
-- over before the level-up came in) in tally.
local function tallyOf(level)
	local T = ns.Tracker
	local c = T.char
	if not c or type(level) ~= "number" then
		return nil
	end
	if level < T.level then
		local e = c.levels[level]
		return type(e) == "table" and type(e.xp) == "number" and e or nil
	end
	if level >= T.MaxLevel() then
		return nil
	end
	if type(c.tally) ~= "table" then
		c.tally = {}
	end
	local t = c.tally[level]
	if type(t) ~= "table" then
		t = { xp = 0 }
		c.tally[level] = t
	end
	return t
end

local function add(t, key, n)
	t[key] = (tonumber(t[key]) or 0) + n
end

-- A report's XP landed in a level; it counts for the level its XP went into first.
local function credit(report, level, amount)
	local t = tallyOf(level)
	if not t then
		return
	end
	local kill = report.kind == "kill"
	if not report.counted then
		report.counted = true
		add(t, kill and "kills" or "quests", 1)
	end
	if amount > 0 then
		add(t, kill and "killXP" or "questXP", amount)
	end
	if level < ns.Tracker.level then
		changed = true
	end
end

local function done()
	if changed then
		changed = false
		ns:Fire("DATA_CHANGED", ns.Tracker.key)
	end
end

-- A report whose XP never came in counts where it happened; XP without a report is other XP.
local function expire()
	local now = GetTime()
	while pending[1] and now - pending[1].at > WAIT do
		local report = table.remove(pending, 1)
		if not report.counted then
			credit(report, report.level, 0)
		end
	end
	if loose and now - loose.at > LATE then
		loose = nil
	end
end

function Sources:Report(kind, xp)
	expire()
	local report = { kind = kind, left = xp, at = GetTime(), level = ns.Tracker.xp.level }
	-- Its XP came in just before the report: the last XP without a report, if it is that much.
	if loose and math.abs(loose.total - xp) <= max(1, xp * 0.01) then
		for _, part in ipairs(loose.parts) do
			credit(report, part.level, part.left)
		end
		loose, report.left = nil, 0
	end
	if report.left > 0 then
		pending[#pending + 1] = report
		C_Timer.After(WAIT + 0.5, function()
			expire()
			done()
		end)
	end
	done()
	-- Whether its XP came in before it.
	return report.left <= 0
end

-- XP came in: parts = { { level, xp }, ... }, the level it finished first. A kill's or quest's XP comes in one update:
-- whatever a report doesn't get from it isn't coming (it went into levels skipped at once, or past the max level).
function Sources:OnGain(parts)
	expire()
	local rest, total, paid = {}, 0, {}
	for _, part in ipairs(parts) do
		local left = part.xp
		if left > 0 then
			local t = tallyOf(part.level)
			if t then
				add(t, "xp", left)
				if part.level < ns.Tracker.level then
					changed = true
				end
			end
			while left > 0 and pending[1] do
				local report = pending[1]
				local take = min(report.left, left)
				credit(report, part.level, take)
				paid[report] = true
				report.left, left = report.left - take, left - take
				if report.left <= 0 then
					table.remove(pending, 1)
				end
			end
			if left > 0 then
				rest[#rest + 1] = { level = part.level, left = left }
				total = total + left
			end
		end
	end
	while pending[1] and paid[pending[1]] do
		table.remove(pending, 1)
	end
	loose = total > 0 and { at = GetTime(), total = total, parts = rest } or nil
	done()
end

-- A kill or quest whose XP is still on its way (it may belong to the level just finished).
function Sources:Waiting()
	expire()
	return pending[1] ~= nil
end

-- A level-up: the counts of the finished level(s) go into their entries; the new level counts from its start.
function Sources:LevelDone(old, new)
	local T = ns.Tracker
	local c = T.char
	if not c then
		return
	end
	if type(c.tally) ~= "table" then
		c.tally = {}
	end
	local tallies = c.tally
	for lvl = old, new - 1 do
		local t, e = tallies[lvl], c.levels[lvl]
		if type(t) == "table" and type(e) == "table" and not e.skipped then
			e.xp, e.kills, e.killXP, e.quests, e.questXP = tonumber(t.xp) or 0, t.kills, t.killXP, t.quests, t.questXP
			if (tonumber(t.from) or 0) > 0 or (tonumber(t.missed) or 0) > 0 then
				e.partial = true
			end
		end
	end
	for lvl in pairs(tallies) do
		if type(lvl) ~= "number" or lvl < new then
			tallies[lvl] = nil
		end
	end
	if new < T.MaxLevel() and type(tallies[new]) ~= "table" then
		tallies[new] = { xp = 0 }
	end
end

-- At login: the tally of the level in progress (a new one counts from part way into the level).
function Sources:Start()
	local T = ns.Tracker
	local c = T.char
	c.tally = type(c.tally) == "table" and c.tally or {}
	c.lastKills = type(c.lastKills) == "table" and c.lastKills or {}
	c.lastQuests = type(c.lastQuests) == "table" and c.lastQuests or {}
	wipe(pending)
	loose = nil
	local tallies, level = c.tally, T.level
	for lvl, t in pairs(tallies) do
		if lvl ~= level or type(t) ~= "table" then
			tallies[lvl] = nil
		end
	end
	if level >= T.MaxLevel() then
		tallies[level] = nil
		return
	end
	local cur = T.xp.cur
	local t = tallies[level]
	if not t then
		tallies[level] = { xp = 0, from = cur > 0 and cur or nil }
	else
		local before = T.loginXP
		if before and before.level == level and type(before.cur) == "number" and cur > before.cur then
			-- XP gained while Level Time Tracker wasn't running (addons off, another computer).
			t.missed = (tonumber(t.missed) or 0) + cur - before.cur
		end
	end
end

---------------------------------------------------------------------------
-- Kills and quests
---------------------------------------------------------------------------
local function remember(c, key, value)
	local list = c[key]
	if type(list) ~= "table" then
		list = {}
		c[key] = list
	end
	list[#list + 1] = value
	while #list > KEEP do
		table.remove(list, 1)
	end
end

local function average(list)
	local n, sum = 0, 0
	for _, v in ipairs(type(list) == "table" and list or {}) do
		if type(v) == "number" and v > 0 then
			n, sum = n + 1, sum + v
		end
	end
	return n > 0 and sum / n or nil
end

function Sources:Kill(xp)
	local T = ns.Tracker
	local _, _, rested = T:XP()
	-- Rested XP doubles a kill's XP while it lasts: the kill is remembered without it.
	remember(T.char, "lastKills", xp - min(floor(xp / 2), rested))
	T:Counted("kills")
	local early = self:Report("kill", xp)
	ns:Fire("SOURCE", "kill", xp, false, early)
end

-- A quest worth less than this share of your last quests is small: a low-level one, turned in for completeness. It
-- doesn't end a pause, and one turned in while paused doesn't count for the quests to go.
local SMALL_QUEST = 0.25

function Sources:Quest(xp)
	local T = ns.Tracker
	local usual = average(T.char.lastQuests)
	local small = usual ~= nil and xp < usual * SMALL_QUEST
	if not (small and ns.Pause:On()) then
		remember(T.char, "lastQuests", xp)
	end
	T:Counted("quests")
	local early = self:Report("quest", xp)
	ns:Fire("SOURCE", "quest", xp, small, early)
end

-- About how many kills and how many quests the rest of this level takes, at the XP of the last ones (rested XP doubles
-- kills while it lasts): kills, quests, XP per kill, XP per quest; each nil without anything to go on.
function Sources:ToGo()
	local T = ns.Tracker
	local c = T.char
	if not c or T:AtMax() or T:XPDisabled() then
		return nil
	end
	local cur, maxXP, rested = T:XP()
	local need = maxXP - cur
	if need <= 0 then
		return nil
	end
	local perKill, perQuest = average(c.lastKills), average(c.lastQuests)
	local kills = perKill and max(1, ceil((need - min(rested, need / 2)) / perKill))
	local quests = perQuest and max(1, ceil(need / perQuest))
	return kills, quests, perKill, perQuest
end

function Sources:Enable()
	self:Start()
	ns:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN", function(_, text)
		local xp = Sources.KillXP(U.Plain(text))
		if xp and xp > 0 then
			Sources:Kill(xp)
		end
	end)
	ns:RegisterEvent("QUEST_TURNED_IN", function(_, _, xp)
		xp = tonumber(U.Plain(xp))
		if xp and xp > 0 then
			Sources:Quest(xp)
		end
	end)
end

ns:On("XP_GAINED", function(parts)
	Sources:OnGain(parts)
end)

ns:On("LEVEL_UP", function(new, old)
	Sources:LevelDone(old, new)
end)
