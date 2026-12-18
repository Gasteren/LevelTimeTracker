-- test_main.lua: Level Time Tracker's tests. Each test runs in a fresh game (run_tests.py), once as World of Warcraft:
-- Midnight and once as World of Warcraft: Forever.
-- Midnight keeps a character under its name and realm, WoW: Forever under its two names.
local FOREVER = MOCK.flavor == "forever"
local KEY = FOREVER and "Frost-Winterborn" or "Frost-Lightbringer"

local function char()
	return NS.Tracker.char
end

local function tracker()
	return NS.Tracker
end

-- A saved character (the shape Level Time Tracker 2 saves).
local function savedChar(fields)
	local c = { name = "Frost", class = "MAGE", race = "Human", level = MOCK.player.level, levels = {} }
	if FOREVER then
		c.surname = "Winterborn"
	else
		c.realm = "Lightbringer"
	end
	for k, v in pairs(fields or {}) do c[k] = v end
	return c
end

local function db(chars, settings)
	return { version = 2, settings = settings or { hello = "2.0.0" }, chars = chars or {} }
end

---------------------------------------------------------------------------
-- The clock
---------------------------------------------------------------------------
T("first login asks the game for /played without printing it in chat", function()
	Boot()
	Eq(MOCK.requests, 1, "one /played request")
	Ok(tracker():Synced(), "the answer came in")
	Eq(MOCK.chatPlayed, 0, "no chat window printed /played")
	Ok(ChatFrame1:IsEventRegistered("TIME_PLAYED_MSG"), "the chat window gets /played back")
	Ok(ChatFrame3:IsEventRegistered("TIME_PLAYED_MSG"), "every chat window gets it back")
	-- The player's own /played prints as usual.
	MOCK.Fire("TIME_PLAYED_MSG", MOCK.Played())
	Eq(MOCK.chatPlayed, 3, "the player's /played reaches the chat windows")
end)

T("another addon asking for /played at login doesn't make ours print", function()
	-- The other addon asks a moment before this one: its answer comes in a few frames before ours.
	Boot({ wait = 0, afterLogin = function()
		RequestTimePlayed()
		MOCK.Advance(0.05)
	end })
	MOCK.Advance(1, 0.01)
	Eq(MOCK.requests, 2, "the other addon's request and ours")
	Eq(MOCK.chatPlayed, 0, "neither answer printed")
	Ok(ChatFrame1:IsEventRegistered("TIME_PLAYED_MSG"), "the chat windows got /played back after the last answer")
	RequestTimePlayed()
	MOCK.Advance(1)
	Eq(MOCK.chatPlayed, 3, "the player's own /played prints")
end)

T("another addon asking for /played while ours is on its way", function()
	Boot({ wait = 0.1 })
	RequestTimePlayed()
	MOCK.Advance(0.35)
	Ok(tracker():Synced(), "our answer came in")
	Ok(not ChatFrame1:IsEventRegistered("TIME_PLAYED_MSG"), "still muted: one more answer to come")
	MOCK.Advance(0.2)
	Eq(MOCK.chatPlayed, 0, "neither answer printed")
	Ok(ChatFrame1:IsEventRegistered("TIME_PLAYED_MSG"), "unmuted after the last answer")
end)

T("the chat windows get /played back even if the realm never answers, and the addon asks again", function()
	MOCK.playedNoAnswer = true
	Boot({ wait = 0.5 })
	Ok(not ChatFrame1:IsEventRegistered("TIME_PLAYED_MSG"), "muted while waiting")
	MOCK.Advance(10)
	Ok(ChatFrame1:IsEventRegistered("TIME_PLAYED_MSG"), "unmuted after 10 seconds without an answer")
	MOCK.playedNoAnswer = false
	MOCK.Advance(10)
	Eq(MOCK.requests, 2, "asked a second time")
	MOCK.Advance(1)
	Ok(tracker():Synced(), "the second answer came in")
	Eq(MOCK.chatPlayed, 0, "still nothing printed")
	MOCK.Advance(1)
	Ok(ChatFrame1:IsEventRegistered("TIME_PLAYED_MSG"), "unmuted again")
end)

T("a level-up records the time on the level to the second, with the date, /played and zone", function()
	Boot()
	Chat()
	MOCK.Advance(1200)
	MOCK.LevelUp()
	local e = char().levels[12]
	Ok(e, "level 12 recorded")
	-- 900 s on the level at login (the realm's count) + 1 s of login + 1200 s.
	Eq(e.t, 2101, "time on level 12")
	Eq(e.played, 5 * 3600 + 1201, "/played when level 13 was reached")
	Eq(e.at, MOCK.ServerTime(), "date")
	Eq(e.zone, "Elwynn Forest", "zone")
	Eq(char().level, 13, "the character is level 13")
	Near(tracker():LevelTime(), 0, 0.01, "the clock starts again on level 13")
	MOCK.Advance(0.5)
	Has(Chat(), "Level Time Tracker: Level 13 in 35m 01s.", "chat line")
end)

T("the next level is compared with the one before", function()
	Boot()
	MOCK.Advance(1200)
	MOCK.LevelUp()
	MOCK.Advance(0.5)
	Chat()
	MOCK.Advance(999.5)
	MOCK.LevelUp()
	Eq(char().levels[13].t, 1000)
	MOCK.Advance(0.5)
	Has(Chat(), "Level 14 in 16m 40s, 18m 21s faster than the level before.")
	MOCK.Advance(1099.5)
	MOCK.LevelUp()
	MOCK.Advance(0.5)
	Has(Chat(), "Level 15 in 18m 20s, 1m 40s slower than the level before.")
	NS.S.compare = false
	MOCK.Advance(59.5)
	MOCK.LevelUp()
	MOCK.Advance(0.5)
	local line = Chat()
	Has(line, "Level 16 in 1m 00s.")
	HasNot(line, "than the level before")
	NS.S.announce = false
	MOCK.LevelUp()
	MOCK.Advance(0.5)
	Eq(Chat(), "", "nothing in chat with announcing off")
end)

T("PLAYER_LEVEL_UP and PLAYER_LEVEL_CHANGED for one level-up count once", function()
	Boot()
	Chat()
	MOCK.Advance(30)
	MOCK.LevelUp()
	MOCK.Advance(0.5)
	local _, count = Chat():gsub("Level 13", "")
	Eq(count, 1, "one chat line")
	Eq(tracker().session.levels, 1, "one level this session")
	MOCK.noLevelChanged = true
	MOCK.Advance(29.5)
	MOCK.LevelUp()
	Eq(char().levels[13].t, 30, "PLAYER_LEVEL_UP alone works")
	MOCK.noLevelChanged = false
	-- Only PLAYER_LEVEL_CHANGED (a level that arrives that way): still recorded.
	MOCK.Advance(40)
	local p = MOCK.player
	p.level = 15
	p.xp, p.xpMax = 0, MOCK.XPFor(15)
	MOCK.Fire("PLAYER_LEVEL_CHANGED", 14, 15, true)
	Eq(char().levels[14].t, 40, "PLAYER_LEVEL_CHANGED alone works")
	-- Level sync and the like (real == false) is not a level-up.
	MOCK.Fire("PLAYER_LEVEL_CHANGED", 15, 20, false)
	Eq(char().level, 15, "a scaled level is ignored")
end)

T("XP rolling over before the level-up event is counted once", function()
	MOCK.order = "xpFirst"
	Boot()
	local max12 = MOCK.player.xpMax
	MOCK.GainXP(max12 - 100)
	Eq(tracker().session.xp, max12 - 100)
	MOCK.Advance(60)
	MOCK.GainXP(300)
	Eq(char().level, 13)
	Eq(tracker().session.xp, max12 + 200, "the rest of level 12 and 200 into level 13")
	MOCK.GainXP(50)
	Eq(tracker().session.xp, max12 + 250, "no double count afterwards")
	Eq(char().levels[12].t, 961, "the level is timed too")
end)

T("XP after the level-up event is counted once", function()
	MOCK.order = "levelFirst"
	Boot()
	local max12 = MOCK.player.xpMax
	MOCK.GainXP(max12 - 100)
	MOCK.GainXP(300)
	MOCK.GainXP(50)
	Eq(tracker().session.xp, max12 + 250)
end)

T("several levels at once: the first is timed, the levels in between are skipped", function()
	Boot()
	Chat()
	MOCK.Advance(100)
	MOCK.GainXP(MOCK.XPFor(12) + MOCK.XPFor(13) + MOCK.XPFor(14) + 10)
	Eq(char().level, 15)
	Eq(char().levels[12].t, 1001, "level 12 timed")
	Ok(char().levels[13].skipped and char().levels[14].skipped, "13 and 14 skipped")
	Eq(tracker().session.levels, 3)
	MOCK.Advance(0.5)
	local line = Chat()
	Has(line, "Level 15 in 16m 41s (3 levels at once).", "one line for the three levels")
	HasNot(line, "Level 14")
end)

T("several levels at once in one PLAYER_LEVEL_UP", function()
	MOCK.oneLevelUpEvent = true
	MOCK.noLevelChanged = true
	Boot()
	MOCK.Advance(100)
	MOCK.GainXP(MOCK.XPFor(12) + MOCK.XPFor(13) + 10)
	Eq(char().level, 14)
	Eq(char().levels[12].t, 1001)
	Ok(char().levels[13].skipped, "13 skipped")
end)

T("a level-up before /played answered is timed from the /played totals", function()
	MOCK.playedDelay = 5
	-- Level 12 was reached at /played 17100 (18000 now, 900 of it on level 12).
	local c = savedChar({ level = 12, levels = { [11] = { t = 800, played = 17100 } } })
	Boot({ db = db({ [KEY] = c }), wait = 0.1 })
	Ok(not tracker():Synced(), "no answer yet")
	MOCK.Advance(1)
	MOCK.LevelUp()
	Eq(char().levels[12].t, nil, "not known yet")
	MOCK.Advance(5)
	Ok(tracker():Synced(), "answered")
	Near(char().levels[12].t, 901, 1, "filled in from the totals")
	Near(char().levels[12].played, 18001, 1)
end)

T("a fresh login asks /played again: time logged out never counts", function()
	-- Logged out a day ago with 100 s on the level; the realm says 900 s (it only counts time played).
	local c = savedChar({ played = 17000, levelPlayed = 100, playedAt = MOCK.ServerTime() - 86400 })
	Boot({ db = db({ [KEY] = c }) })
	Eq(MOCK.requests, 1)
	Near(tracker():LevelTime(), 901, 0.01, "the realm's count, not the saved one plus a day")
end)

T("a /reload continues the clock and the session without asking /played", function()
	local now = MOCK.ServerTime()
	local c = savedChar({ played = 17500, levelPlayed = 400, playedAt = now - 3,
		session = { xp = 1234, levels = 1, elapsed = 600, savedAt = now - 3 } })
	Boot({ db = db({ [KEY] = c }), reload = true })
	Eq(MOCK.requests, 0, "no /played request")
	Ok(tracker():Synced())
	Near(tracker():LevelTime(), 404, 0.01, "the saved time, the 3 s of the reload and 1 s since")
	Eq(tracker().session.xp, 1234, "session XP kept")
	Eq(tracker().session.levels, 1, "session levels kept")
	Near(tracker():SessionTime(), 604, 0.01, "session length kept")
	Eq(char().session, nil, "the saved session is used up")
end)

T("logging out saves the clock, the XP and the session", function()
	Boot()
	MOCK.GainXP(500)
	MOCK.Advance(100)
	local saved = Logout().chars[KEY]
	Near(saved.levelPlayed, 1001, 1)
	Near(saved.played, 18101, 1)
	Eq(saved.playedAt, MOCK.ServerTime())
	Eq(saved.xpCur, 500)
	Eq(saved.session.xp, 500)
	Near(saved.session.elapsed, 101, 1)
	Eq(saved.lastSeen, MOCK.ServerTime())
end)

T("a /reload long after logging out starts a new session and asks /played", function()
	local now = MOCK.ServerTime()
	local c = savedChar({ played = 17500, levelPlayed = 400, playedAt = now - 3600,
		session = { xp = 1234, levels = 1, elapsed = 600, savedAt = now - 3600 } })
	Boot({ db = db({ [KEY] = c }), reload = true })
	Eq(MOCK.requests, 1)
	Eq(tracker().session.xp, 0)
end)

T("XP per hour and the time to the next level", function()
	Boot()
	Eq(tracker():Rate(), nil, "nothing gained yet")
	MOCK.GainXP(1200)
	MOCK.Advance(50)
	Eq(tracker():Rate(), nil, "too early for a pace")
	MOCK.Advance(549)
	-- 1200 XP in the first 600 s of the session.
	Near(tracker():Rate(), 7200, 0.01, "XP per hour")
	local cur, maxXP = tracker():XP()
	Near(tracker():ETA(), (maxXP - cur) / 7200 * 3600, 0.01, "time to the next level")
end)

T("max level: nothing more to time", function()
	Boot({ player = { level = MOCK.maxLevel } })
	Ok(tracker():AtMax())
	Eq(tracker():ETA(), nil)
	MOCK.Fire("PLAYER_LEVEL_UP", MOCK.maxLevel + 1)
	Eq(char().level, MOCK.maxLevel + 1, "a higher cap later still records")
end)

T("max level from the game rules, with fallbacks", function()
	Boot()
	Eq(NS.Tracker.MaxLevel(), MOCK.maxLevel)
	MOCK.api.GameRulesUtil = nil
	Eq(NS.Tracker.MaxLevel(), MOCK.maxLevel, "GetMaxLevelForPlayerExpansion")
	MOCK.api.GetMaxLevelForPlayerExpansion = nil
	Eq(NS.Tracker.MaxLevel(), MOCK.maxLevel, "GetMaxPlayerLevel")
	MOCK.missingGlobals = {}
end)

T("experience turned off", function()
	Boot({ player = { xpDisabled = true } })
	Eq(tracker():ETA(), nil)
	NS.UI.Show("overview")
	Has(Text(NS.UI.panels.overview.this.rows[3].value), "experience is off")
	Has(Text(LevelTimeTrackerFrame.state.text), "Experience is off")
end)

T("a deleted character's name on a new character starts over", function()
	local old = savedChar({ class = "WARRIOR", level = 40, levels = { [30] = { t = 999 } }, played = 99999 })
	Boot({ db = db({ [KEY] = old }), player = { level = 1 } })
	Eq(next(char().levels), nil, "the old levels are gone")
	Eq(char().first.level, 1)
	Eq(char().class, "MAGE")
end)

T("secret values are treated as unknown", function()
	MOCK.secrets = { MAGE = true, Human = true }
	Boot()
	Eq(char().class, nil, "a secret class isn't stored")
	NS.UI.Show("overview")
	NS.UI.Show("characters")
	MOCK.Advance(1)
end)

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function legacy()
	return {
		["Frost-Lightbringer"] = {
			_lastLevelXP = 0, totalTime = 1506.6, currentLevel = 12, _lastRecordedLevel = 12, _xpStarted = false,
			startLevel = 7, maxLevel = 80, _lastXP = 0,
			levelTimes = { [7] = 0, [8] = 67.115000000016, [9] = 291.07, [10] = -12, [11] = 692.82 },
		},
		["Alt-Draenor"] = { currentLevel = 35, maxLevel = 80, startLevel = 1, levelTimes = {}, totalTime = 0 },
		ui = { position = { "LEFT", "LEFT", 61.3, -60.1 }, compact = true },
		profile = {
			characters = {
				["Frost-Lightbringer"] = { currentLevel = 12, startLevel = 7, startedAt = 1768006186,
					levelTimes = { [7] = 206.2, [8] = 99 } },
				["Other-Kazzak"] = { expansion = "Dragonflight", currentLevel = 73, startLevel = 70, startedAt = 1768006495,
					levelTimes = { [70] = 246.9, [71] = 256.7, [72] = 0 }, maxLevel = 80 },
			},
		},
	}
end

T("Level Time Tracker 1.x data is kept", function()
	Boot({ db = legacy() })
	local saved = LevelTimeTrackerDB
	Eq(saved.version, 2)
	Eq(saved.ui, nil, "the old window settings are gone")
	Eq(saved.profile, nil)
	-- Midnight: the character playing. WoW: Forever keeps it apart: 1.x knew no second names.
	local c = saved.chars["Frost-Lightbringer"]
	Eq(c.levels[8].t, 67, "1.x time kept (rounded)")
	Ok(c.levels[8].legacy, "marked as 1.x")
	Eq(c.levels[9].t, 291)
	Eq(c.levels[10].t, nil, "a negative time is unknown")
	Ok(c.levels[10].legacy)
	Eq(c.levels[7].t, 206, "an untimed level takes the time the other 1.x table had")
	Eq(c.levels[11].t, 693)
	Eq(saved.chars["Alt-Draenor"].level, 35)
	Eq(saved.chars["Other-Kazzak"].levels[71].t, 257)
	Eq(saved.chars["Other-Kazzak"].first.at, 1768006495)
	Eq(saved.migratedFrom, 1)
	Chat()
	MOCK.Advance(6)
	Has(Chat(), "version " .. NS.version .. " has a new look and now times your levels like /played does. Type /ltt to open it.")
	-- The 1.x levels show up as such.
	NS.UI.ShowLevels("Frost-Lightbringer")
	local list = NS.UI.panels.levels.list
	Ok(#list.view >= 5)
	MOCK.Advance(1)
end)

T("a new install says hello once", function()
	Boot()
	Chat()
	MOCK.Advance(6)
	Has(Chat(), "Level Time Tracker: timing your levels. Type /ltt to open it.")
	Eq(NS.S.hello, NS.version)
end)

T("broken saved variables don't stop the addon", function()
	Boot({ db = { version = 2, settings = "oops", chars = 5 } })
	Ok(type(LevelTimeTrackerDB.chars) == "table")
	Ok(LevelTimeTrackerDB.chars[KEY], "the character is recorded")
	Eq(NS.S.announce, true, "defaults")
end)

T("an update of version 2 doesn't say hello again", function()
	Boot({ db = db(nil, { hello = "an earlier version" }) })
	Chat()
	MOCK.Advance(6)
	Eq(Chat(), "")
	Eq(NS.S.hello, NS.version)
end)

---------------------------------------------------------------------------
-- Who is playing: a name and a realm, or WoW: Forever's two names
---------------------------------------------------------------------------
T("a character is kept under its name and realm, or its two names on WoW: Forever", function()
	Boot()
	Eq(tracker().key, KEY)
	Ok(LevelTimeTrackerDB.chars[KEY] == char(), "recorded under " .. KEY)
	Eq(char().guid, MOCK.player.guid)
	Eq(NS.Data.Label(char()), FOREVER and "Frost Winterborn" or "Frost - Lightbringer")
end)

T("WoW: Forever: characters with the same first name keep their own levels", function()
	local pyah = savedChar({ surname = "Pyah", class = "PALADIN", level = 30, guid = "Player-1084-0000AAAA",
		played = 91000, levelPlayed = 1000, levels = { [29] = { t = 3000, played = 90000 } } })
	Boot({ db = db({ ["Frost-Pyah"] = pyah }) })
	local chars = LevelTimeTrackerDB.chars
	Eq(tracker().key, "Frost-Winterborn")
	Eq(chars["Frost-"], nil, "not under the first name alone")
	MOCK.LevelUp()
	Ok(char().levels[12].t, "Frost Winterborn's level 12")
	Eq(chars["Frost-Pyah"].levels[12], nil, "isn't Frost Pyah's")
	Eq(chars["Frost-Pyah"].level, 30)
	Eq(chars["Frost-Pyah"].levels[29].t, 3000)
end, "forever")

T("WoW: Forever: the two names win over a server name from the realm functions", function()
	-- Before November 2026 Forever's realm functions named the server, which many characters share.
	Boot({ player = { realm = "CAMWOWEU5Realm5PvE" } })
	Eq(tracker().key, "Frost-Winterborn")
	Eq(NS.Data.Label(char()), "Frost Winterborn")
end, "forever")

T("a character saved under another name is found by its GUID, right at login", function()
	local old = savedChar({ name = "Oldname", guid = MOCK.player.guid, levels = { [11] = { t = 800, played = 17100 } } })
	local oldKey = FOREVER and "Oldname-Winterborn" or "Oldname-Lightbringer"
	Boot({ db = db({ [oldKey] = old }), wait = 0.1 })
	Ok(not tracker():Synced(), "before /played answers")
	Eq(LevelTimeTrackerDB.chars[oldKey], nil, "moved")
	Ok(LevelTimeTrackerDB.chars[KEY] == char(), "under the name it has now")
	Eq(char().levels[11].t, 800, "with its levels")
	Eq(char().name, "Frost")
end)

T("a name another character had: that character's levels move aside, under its GUID", function()
	-- Two characters swapped names: the one playing now (Beta before) takes Frost; the old Frost is called Beta now.
	local oldFrost = savedChar({ guid = "Player-1084-0000A1FA", level = 30, levels = { [29] = { t = 3000, played = 90000 } } })
	local beta = savedChar({ name = "Beta", guid = MOCK.player.guid, levels = { [11] = { t = 800, played = 17100 } } })
	local betaKey = FOREVER and "Beta-Winterborn" or "Beta-Lightbringer"
	Boot({ db = db({ [KEY] = oldFrost, [betaKey] = beta }) })
	local chars = LevelTimeTrackerDB.chars
	Ok(chars[KEY] == char(), "this character under its name")
	Eq(char().levels[11].t, 800, "with its own levels")
	Eq(char().levels[29], nil, "and not the old Frost's")
	Eq(chars[betaKey], nil)
	local moved = chars["Player-1084-0000A1FA"]
	Ok(moved, "the old Frost's record, kept under its GUID")
	Eq(moved.levels[29].t, 3000)
	Eq(moved.level, 30)
end)

T("characters that only share a name and class and a small /played are never joined", function()
	-- This character was timed from level 1 (/played 0 then); a namesake alt is still on level 1, another one reached
	-- level 3 two seconds after this one did.
	local mine = savedChar({ levels = { [1] = { t = 600, played = 600 }, [2] = { t = 900, played = 1500 },
		[3] = { t = 1200, played = 2700 } } })
	local onFirst = { name = "Frost", realm = "Draenor", class = "MAGE", level = 1, levels = {}, played = 300,
		levelPlayed = 300, playedAt = MOCK.ServerTime() - 86400 }
	local closeCall = { name = "Frost", realm = "Kazzak", class = "MAGE", level = 3, levels = {}, played = 1802,
		levelPlayed = 300, playedAt = MOCK.ServerTime() - 86400 }
	Boot({ db = db({ [KEY] = mine, ["Frost-Draenor"] = onFirst, ["Frost-Kazzak"] = closeCall }) })
	Ok(LevelTimeTrackerDB.chars["Frost-Draenor"], "the level 1 alt stays")
	Ok(LevelTimeTrackerDB.chars["Frost-Kazzak"], "the level 3 alt stays")
	HasNot(Chat(), "earlier level times")
end)

T("a namesake that can't be this character isn't joined, even when it reached the level at the same /played", function()
	-- This character reached level 12 at /played 17100 (18000 - 900 now); so did all three namesakes. One has more /played
	-- than this character, one would have played 800 s in the last minute, one is known as another character (GUID).
	local now = MOCK.ServerTime()
	local ahead = { name = "Frost", realm = "Draenor", class = "MAGE", level = 12, levels = {}, played = 30000,
		levelPlayed = 12900, playedAt = now - 86400 }
	local tooFast = { name = "Frost", realm = "Kazzak", class = "MAGE", level = 12, levels = {}, played = 17200,
		levelPlayed = 100, playedAt = now - 60 }
	local another = { name = "Frost", realm = "Silvermoon", class = "MAGE", level = 12, levels = {}, played = 17500,
		levelPlayed = 400, playedAt = now - 86400, guid = "Player-1084-0000BEEF" }
	Boot({ db = db({ ["Frost-Draenor"] = ahead, ["Frost-Kazzak"] = tooFast, ["Frost-Silvermoon"] = another }) })
	Ok(LevelTimeTrackerDB.chars["Frost-Draenor"], "more /played than this character")
	Ok(LevelTimeTrackerDB.chars["Frost-Kazzak"], "more /played than time went by")
	Ok(LevelTimeTrackerDB.chars["Frost-Silvermoon"], "another character's GUID")
	HasNot(Chat(), "earlier level times")
end)

T("this character's own record is never wiped, even at a lower level (a level squish)", function()
	Boot({ db = db({ [KEY] = savedChar({ guid = MOCK.player.guid, level = 20, levels = { [15] = { t = 999 } } }) }) })
	Eq(char().levels[15].t, 999)
	Eq(char().level, 12)
end)

T("an earlier record of this character, saved before characters had a GUID, is joined by its /played", function()
	-- Saved under the realm the game named then. Level 12 was reached at /played 17100, as the game says now (18000 - 900).
	local old = { name = "Frost", realm = "Oldrealm", class = "MAGE", race = "Human", level = 12, played = 17500,
		levelPlayed = 400, levels = { [11] = { t = 800, played = 17100 } }, first = { level = 11, at = 1792000000 } }
	Boot({ db = db({ ["Frost-Oldrealm"] = old }) })
	Eq(LevelTimeTrackerDB.chars["Frost-Oldrealm"], nil, "joined")
	Eq(char().levels[11].t, 800)
	Eq(char().first.level, 11)
	Has(Chat(), "found this character's earlier level times, saved as Frost - Oldrealm, and joined them back in. Timing since level 11.")
end)

T("WoW: Forever: levels split by the realm name changing are joined back together", function()
	-- Drek timed levels 8 to 44 while the game named the realm (Drek-CAMWOWEU5Realm4PVP). Then the game answered "" and
	-- 2.0.0 started a new record (Drek-), which timed level 44. /played: level 44 reached at 400000 s, level 45 at
	-- 423640 s (6h 34m later), 1000 s on level 45 now.
	local now = MOCK.ServerTime()
	local levels = {}
	for lvl = 8, 43 do
		levels[lvl] = { t = 9000, played = 400000 - (43 - lvl) * 9000, at = now - 2 * 86400 }
	end
	local old = { name = "Drek", realm = "CAMWOWEU5Realm4PVP", class = "WARRIOR", race = "Orc", level = 44,
		levels = levels, first = { level = 8, at = now - 40 * 86400 }, played = 405000, levelPlayed = 5000,
		playedAt = now - 86400, lastSeen = now - 86400 }
	local split = { name = "Drek", realm = "", class = "WARRIOR", race = "Orc", level = 45,
		levels = { [44] = { t = 23640, played = 423640, at = now - 4000, zone = "Desolace" } },
		first = { level = 44, at = now - 30000 }, played = 424000, levelPlayed = 360, playedAt = now - 3600,
		lastSeen = now - 3600 }
	-- Another Drek on another server, a Drek of another class with the very same /played, and Drekstar.
	local otherDrek = { name = "Drek", realm = "CAMWOWEU4Realm1PvE", class = "WARRIOR", level = 44, levels = {},
		played = 500000, levelPlayed = 2000 }
	local namesake = { name = "Drek", realm = "CAMWOWEU5Realm5PvE", class = "MAGE", level = 44, levels = {},
		played = 405000, levelPlayed = 5000 }
	local drekstar = { name = "Drekstar", realm = "CAMWOWEU5Realm4PVP", class = "HUNTER", level = 26, levels = {},
		played = 138000, levelPlayed = 900 }
	MOCK.played = { total = 424640, level = 1000, at = MOCK.now }
	Boot({
		db = db({ ["Drek-CAMWOWEU5Realm4PVP"] = old, ["Drek-"] = split, ["Drek-CAMWOWEU4Realm1PvE"] = otherDrek,
			["Drek-CAMWOWEU5Realm5PvE"] = namesake, ["Drekstar-CAMWOWEU5Realm4PVP"] = drekstar }),
		player = { name = "Drek", surname = "Stone", class = "WARRIOR", className = "Warrior", race = "Orc", level = 45 },
	})
	local chars = LevelTimeTrackerDB.chars
	Eq(tracker().key, "Drek-Stone")
	Eq(chars["Drek-CAMWOWEU5Realm4PVP"], nil, "levels 8 to 44 joined in")
	Eq(chars["Drek-"], nil, "level 44 joined in")
	local c = chars["Drek-Stone"]
	Eq(c.levels[8].t, 9000)
	Eq(c.levels[43].t, 9000)
	Eq(c.levels[44].t, 23640)
	Eq(c.levels[44].zone, "Desolace")
	Eq(c.first.level, 8)
	Eq(c.first.at, now - 40 * 86400)
	Ok(chars["Drek-CAMWOWEU4Realm1PvE"], "another Drek stays apart")
	Ok(chars["Drek-CAMWOWEU5Realm5PvE"], "a Drek of another class stays apart")
	Ok(chars["Drekstar-CAMWOWEU5Realm4PVP"], "Drekstar stays")
	Has(Chat(), "found this character's earlier level times in 2 records and joined them back in. Timing since level 8.")
	NS.UI.Show("characters")
	MOCK.Advance(0.01)
	local list = NS.UI.panels.characters.list
	Eq(#list.view, 4)
	Has(Text(list.rows[1].cells[1]), "Drek Stone (you)")
	Eq(Text(list.rows[1].cells[3]), "4d 0h", "time leveling: 36 levels of 2h 30m, and 6h 34m")
end, "forever")

---------------------------------------------------------------------------
-- Kills and quests: per level, with the XP each gave, and the pace while killing
---------------------------------------------------------------------------
local function line(text)
	MOCK.Fire("CHAT_MSG_COMBAT_XP_GAIN", text, "", "", "", "", "", 0, 0, "")
end

T("kills and quests are counted per level, with the XP each gave", function()
	Boot()
	local need = MOCK.player.xpMax
	local kill, quest = math.floor(need / 20), math.floor(need / 5)
	for _ = 1, 6 do
		MOCK.Kill(kill)
	end
	MOCK.Quest(quest)
	MOCK.GainXP(50) -- exploring
	local t = char().tally[12]
	Eq(t.kills, 6)
	Eq(t.killXP, 6 * kill)
	Eq(t.quests, 1)
	Eq(t.questXP, quest)
	Eq(t.xp, 6 * kill + quest + 50)
	Chat()
	-- A quest that finishes the level with 300 XP to spare.
	local last = need - MOCK.player.xp + 300
	MOCK.Quest(last)
	MOCK.Advance(1)
	local e = char().levels[12]
	Eq(e.kills, 6, "the kills of level 12")
	Eq(e.quests, 2, "the quest that finished level 12 counts for it")
	Eq(e.killXP, 6 * kill)
	Eq(e.questXP, quest + last - 300)
	Eq(e.xp, need, "all of the level's XP")
	Eq(e.partial, nil, "counted from the start of the level")
	Eq(NS.Data.Split(e).other, 50, "the rest is other XP")
	local t13 = char().tally[13]
	Eq(t13.questXP, 300, "the rest of its XP went into level 13")
	Eq(t13.quests, nil, "without counting for level 13")
	Has(Chat(), "Level 13 in 15m 01s (6 kills, 2 quests).", "the level-up line says what the level took")
end)

for _, case in ipairs({ { "levelFirst", false }, { "xpFirst", false }, { "levelFirst", true }, { "xpFirst", true } }) do
	local order, late = case[1], case[2]
	T(("a kill that finishes a level counts for it (%s, kill line %s the XP)"):format(order, late and "after" or "before"), function()
		MOCK.order, MOCK.reportLate = order, late
		Boot()
		local need = MOCK.player.xpMax
		MOCK.GainXP(need - 60)
		Chat()
		MOCK.Kill(100)
		MOCK.Advance(1)
		local e = char().levels[12]
		Eq(e.kills, 1)
		Eq(e.killXP, 60, "the part of its XP that finished level 12")
		Eq(e.xp, need)
		Eq(char().tally[13].killXP, 40, "the rest went into level 13")
		Eq(char().tally[13].kills, nil)
		Eq(char().tally[13].xp, 40)
		Has(Chat(), "(1 kill).")
	end)
end

T("the level-up line waits for the XP of the kill that finished the level", function()
	Boot()
	MOCK.GainXP(MOCK.player.xpMax - 60)
	Chat()
	-- The kill line and the level-up now, the XP a second later.
	line("Boar dies, you gain 100 experience.")
	local p = MOCK.player
	p.level, p.xp, p.xpMax = 13, 40, MOCK.XPFor(13)
	MOCK.Fire("PLAYER_LEVEL_UP", 13)
	MOCK.Advance(1)
	Eq(Chat(), "", "not yet")
	MOCK.Fire("PLAYER_XP_UPDATE", "player")
	MOCK.Advance(1)
	Has(Chat(), "Level 13 in 15m 01s (1 kill).")
end)

T("a quest that gives two levels doesn't take the XP of the kills after it", function()
	Boot()
	-- Level 12 to 14, with 100 XP into level 14.
	MOCK.Quest(MOCK.player.xpMax + MOCK.XPFor(13) + 100)
	MOCK.Advance(1)
	MOCK.Kill(50)
	MOCK.Advance(0.2)
	MOCK.Kill(50)
	MOCK.Advance(10)
	Eq(char().levels[12].quests, 1, "the quest counts for the level it finished")
	Ok(char().levels[13].skipped)
	Eq(char().levels[13].quests, nil)
	local t = char().tally[14]
	Eq(t.kills, 2)
	Eq(t.killXP, 100, "the kills keep their XP")
	Eq(t.questXP, 100, "the quest's XP into level 14")
	Eq(t.xp, 200)
end)

T("a kill past the max level: the level-up line comes right away", function()
	Boot({ player = { level = MOCK.maxLevel - 1 } })
	MOCK.GainXP(MOCK.player.xpMax - 60)
	Chat()
	MOCK.Kill(500)
	MOCK.Advance(0.5)
	Has(Chat(), "That's max level")
	Eq(char().levels[MOCK.maxLevel - 1].kills, 1)
	Eq(char().levels[MOCK.maxLevel - 1].killXP, 60, "the part of its XP the level took")
end)

T("a level-up of its own while the line before still waits gets its own line", function()
	Boot()
	MOCK.GainXP(MOCK.player.xpMax - 60)
	Chat()
	-- The kill line and two level-ups 2.5 s apart, before any XP update.
	line("Boar dies, you gain 100 experience.")
	local p = MOCK.player
	p.level, p.xp, p.xpMax = 13, 40, MOCK.XPFor(13)
	MOCK.Fire("PLAYER_LEVEL_UP", 13)
	MOCK.Advance(2.5)
	p.level, p.xp, p.xpMax = 14, 0, MOCK.XPFor(14)
	MOCK.Fire("PLAYER_LEVEL_UP", 14)
	MOCK.Advance(0.1)
	local first = Chat()
	Has(first, "Level 13 in 15m 01s.")
	HasNot(first, "levels at once")
	MOCK.Advance(6)
	Has(Chat(), "Level 14 in 3s")
end)

T("counting that began part way into a level shows as such", function()
	Boot({ player = { xp = 1000 } })
	Eq(char().tally[12].from, 1000, "updated to 2.1 with 1,000 XP into the level")
	MOCK.Kill(100)
	Chat()
	MOCK.LevelUp()
	MOCK.Advance(1)
	local e = char().levels[12]
	Ok(e.partial)
	Eq(e.kills, 1)
	HasNot(Chat(), "(1 kill)", "no counts in chat for a level counted from part way")
	Eq(char().tally[13].from, nil, "the next level counts from its start")
	NS.UI.ShowLevels(nil)
	MOCK.Advance(0.01)
	local row = NS.UI.panels.levels.list.rows[1]
	Eq(Text(row.cells[4]), "1")
	Eq(Text(row.cells[5]), "0")
	Eq((row.cells[4]:GetTextColor()), 0.6, "in grey")
	Fire(row, "OnEnter")
	Has(MOCK.TooltipText(), "Counted from part way into the level")
end)

T("XP gained without Level Time Tracker marks the level as counted from part way", function()
	local c = savedChar({ xpCur = 400, tally = { [11] = { xp = 5 }, [12] = { xp = 400, kills = 4, killXP = 400 } } })
	Boot({ db = db({ [KEY] = c }), player = { xp = 900 } })
	local t = char().tally[12]
	Eq(t.missed, 500)
	Eq(t.kills, 4, "the counts so far are kept")
	Eq(char().tally[11], nil, "a level that was finished without Level Time Tracker")
	MOCK.LevelUp()
	MOCK.Advance(1)
	Ok(char().levels[12].partial)
end)

T("about how many kills or quests the level still takes, rested XP included", function()
	Boot()
	Eq(NS.Sources:ToGo(), nil, "nothing to go on yet")
	for _ = 1, 3 do
		MOCK.Kill(100)
	end
	MOCK.Quest(1000)
	local need = MOCK.player.xpMax - MOCK.player.xp
	local kills, quests, perKill, perQuest = NS.Sources:ToGo()
	Eq(perKill, 100)
	Eq(perQuest, 1000)
	Eq(kills, math.ceil(need / 100))
	Eq(quests, math.ceil(need / 1000))
	-- Rested XP doubles kills while it lasts.
	MOCK.player.rested = need
	Eq((NS.Sources:ToGo()), math.ceil(need / 2 / 100), "half the kills")
	MOCK.player.rested = 500
	Eq((NS.Sources:ToGo()), math.ceil((need - 500) / 100), "500 rested XP saves 5 kills")
	-- A rested kill is remembered without its bonus.
	Eq(MOCK.Kill(100), 200)
	local last = char().lastKills
	Eq(last[#last], 100)
	NS.UI.Show("overview")
	MOCK.Advance(1)
	kills, quests = NS.Sources:ToGo()
	Has(Text(NS.UI.panels.overview.this.rows[2].value), ("(about %d kills or %d quests)"):format(kills, quests))
end)

T("a quest whose XP never comes in still counts, where it was turned in", function()
	Boot()
	MOCK.Fire("QUEST_TURNED_IN", 9, 700, 100)
	MOCK.Advance(3)
	Eq(char().tally[12].quests, nil, "waiting for its XP")
	MOCK.Advance(3)
	Eq(char().tally[12].quests, 1)
	Eq(char().tally[12].questXP, nil, "without XP")
end)

T("only the game's kill line is a kill, and a secret one is skipped", function()
	Boot()
	line("You gain 50 experience.")
	MOCK.GainXP(50)
	MOCK.Fire("QUEST_TURNED_IN", 5, 0, 100)
	Eq(tracker().session.kills, 0)
	Eq(tracker().session.quests, 0, "a quest without XP")
	local text = "Kobold Vermin dies, you gain 80 experience."
	MOCK.secrets = { [text] = true }
	line(text)
	MOCK.GainXP(80)
	Eq(tracker().session.kills, 0, "a secret line can't be read")
	MOCK.Advance(6)
	Eq(char().tally[12].xp, 130, "both are other XP")
	Eq(char().tally[12].kills, nil)
end)

T("the kill line in other languages: words in another order, Korean word endings", function()
	Boot()
	MOCK.api.COMBATLOG_XPGAIN_FIRSTPERSON = "Ihr erhaltet %2$d Erfahrung, weil %1$s stirbt."
	Eq(NS.Sources.KillXP("Ihr erhaltet 120 Erfahrung, weil Eber stirbt. (+60 Erholungsbonus)"), 120)
	Eq(NS.Sources.KillXP("Ihr erhaltet 120 Erfahrung."), nil)
	local pattern, kinds = NS.U.FormatPattern("%s|1\236\157\180;\234\176\128; \236\163\189\236\151\136\236\138\181\235\139\136\235\139\164. %d")
	Eq(kinds[2], "d")
	Eq(select(2, ("\235\138\145\235\140\128\234\176\128 \236\163\189\236\151\136\236\138\181\235\139\136\235\139\164. 45"):match(pattern)), "45")
end)

T("the pace of the last 10 minutes: XP and kills per hour", function()
	Boot()
	MOCK.Advance(1200)
	Eq(tracker():RecentRates(), 0, "nothing in the last 10 minutes")
	for _ = 1, 20 do
		MOCK.Kill(50)
		MOCK.Advance(15)
	end
	local xpRate, killRate = tracker():RecentRates()
	Near(xpRate, 1000 / 600 * 3600, 0.01)
	Near(killRate, 20 / 600 * 3600, 0.01)
	Near(tracker():KillRate(), 20 / tracker():SessionTime() * 3600, 0.01)
	NS.UI.Show("overview")
	MOCK.Advance(0.5)
	local rows = NS.UI.panels.overview.session.rows
	Eq(Text(rows[4].value), ("20 kills (%s/h)"):format(NS.U.Short(tracker():KillRate())))
	Eq(Text(rows[5].value), "6,000 XP/h, 120 kills/h")
	MOCK.Advance(600)
	Eq(Text(rows[5].value), "0 XP/h", "an idle 10 minutes")
end)

T("a /reload keeps the kills and quests of the session and its last 10 minutes", function()
	local now = MOCK.ServerTime()
	local c = savedChar({ played = 17500, levelPlayed = 400, playedAt = now - 3,
		session = { xp = 900, levels = 0, kills = 9, quests = 1, elapsed = 900, savedAt = now - 3,
			gains = { { 700, 100 }, { 300, 400 }, { 60, 400 } }, killTimes = { { 300, 1 }, { 60, 1 } } } })
	Boot({ db = db({ [KEY] = c }), reload = true })
	local s = tracker().session
	Eq(s.kills, 9)
	Eq(s.quests, 1)
	Eq(#s.gains, 2, "11 minutes ago is past the last 10 minutes")
	local xpRate, killRate = tracker():RecentRates()
	Near(xpRate, 800 / 600 * 3600, 0.01)
	Near(killRate, 2 / 600 * 3600, 0.01)
	local saved = Logout().chars[KEY].session
	Eq(saved.kills, 9)
	Eq(#saved.gains, 2)
	Eq(#saved.killTimes, 2)
end)

T("kills and quests on the Overview, the Levels page and the mini tracker", function()
	Boot()
	for _ = 1, 4 do
		MOCK.Kill(100)
	end
	MOCK.Quest(MOCK.player.xpMax - MOCK.player.xp)
	MOCK.Advance(60)
	for _ = 1, 3 do
		MOCK.Kill(100)
	end
	MOCK.Advance(120)
	NS.UI.Show("overview")
	MOCK.Advance(1)
	local p = NS.UI.panels.overview
	Eq(Text(p.this.rows[4].value), "3 kills (100%)", "level 13 so far")
	Has(Text(p.this.rows[2].value), " kills or ")
	Has(Text(p.session.rows[4].value), "7 kills (")
	Has(Text(p.session.rows[4].value), "/h), 1 quest")
	Has(Text(p.session.rows[5].value), " kills/h")
	Has(Text(p.records.rows[5].value), "4 kills (")
	Has(Text(p.records.rows[5].value), "), 1 quest (")
	NS.UI.ShowLevels(nil)
	MOCK.Advance(0.01)
	local row = NS.UI.panels.levels.list.rows[1]
	Eq(Text(row.cells[4]), "4")
	Eq(Text(row.cells[5]), "1")
	Fire(row, "OnEnter")
	Has(MOCK.TooltipText(), "Kills | 4  \194\183  400 XP (")
	Has(MOCK.TooltipText(), "Quests | 1  \194\183  ")
	HasNot(MOCK.TooltipText(), "Other XP", "nothing else gave XP")
	local mini = LevelTimeTrackerMini
	Has(Text(mini.togo), " kills or ")
	Has(Text(mini.pace), " XP/h")
	Ok(Inside(mini.togo, mini) and Inside(mini.pace, mini), "the line fits the mini tracker")
	Ok(not mini.togo:IsTruncated(), "and isn't cut short")
	Ok(Rect(mini.togo).l + Rect(mini.togo).w <= Rect(mini.pace).l, "side by side")
	Fire(mini, "OnEnter")
	Has(MOCK.TooltipText(), "Kills to go | about ")
	Has(MOCK.TooltipText(), "Kills this session | 7 (")
	NS.S.miniKills = false
	NS:Fire("SETTINGS_CHANGED", "miniKills")
	Ok(not mini.togo:IsShown(), "the option takes the line away")
	Eq(mini:GetHeight(), 50)
end)

T("at their first places, the window opens clear of the mini tracker", function()
	Boot()
	NS.UI.Show("overview")
	MOCK.Advance(0.1)
	local mini, plate = Rect(LevelTimeTrackerMini), Rect(LevelTimeTrackerFrame.header)
	Eq(LevelTimeTrackerMini:GetHeight(), 64, "with its line of kills and quests to go")
	Ok(mini.b >= plate.b + plate.h, "the mini tracker sits above the window's title plate")
	local f = Rect(LevelTimeTrackerFrame)
	Ok(f.b - 32 >= 0, "the tabs under the window are on the screen")
end)

---------------------------------------------------------------------------
-- The pause: time that isn't leveling counts apart
---------------------------------------------------------------------------
local PAUSE_ART = "Interface\\TimeManager\\PauseButton"
local PLAY_ART = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"

T("the pause button: the leveling time stands still, the time paused counts apart", function()
	Boot()
	MOCK.Advance(99)
	local mini = LevelTimeTrackerMini
	Eq(mini.pause:GetNormalTexture():GetTexture(), PAUSE_ART, "the stopwatch's pause button")
	Ok(Inside(mini.pause, mini) and Inside(mini.eta, mini), "the button and the time to go fit the mini tracker")
	Ok(Rect(mini.eta).l + Rect(mini.eta).w <= Rect(mini.pause).l, "the time to go sits left of the button")
	Chat()
	Fire(mini.pause, "OnClick")
	Ok(NS.Pause:On())
	Has(Chat(), "Level Time Tracker: paused. ")
	Eq(mini.pause:GetNormalTexture():GetTexture(), PLAY_ART, "the play button while paused")
	MOCK.Advance(600)
	Near(tracker():LevelTime(), 1600, 0.01, "the level's time runs on, as /played does")
	Near(tracker():LevelingTime(), 1000, 0.01, "the leveling time stood still")
	Near(NS.Pause:LevelPaused(), 600, 0.01)
	Eq(Text(mini.time), "16m 40s")
	Eq(Text(mini.eta), "Paused 10m 00s")
	Eq((mini.bar:GetStatusBarTexture():GetVertexColor()), 0.5, "a grey XP bar")
	Fire(mini, "OnEnter")
	Has(MOCK.TooltipText(), "Time on this level | 16m 40s")
	Has(MOCK.TooltipText(), "Paused on this level | 10m 00s")
	Fire(mini.pause, "OnEnter")
	Has(MOCK.TooltipText(), "Resume")
	Fire(mini.pause, "OnClick")
	Ok(not NS.Pause:On())
	Has(Chat(), "leveling again, after 10m 00s paused.")
	Has(MOCK.TooltipText(), "For time that isn't leveling", "the tooltip under the mouse says what the button does now")
	MOCK.Advance(100)
	Near(tracker():LevelingTime(), 1100, 0.01, "leveling again")
	MOCK.LevelUp()
	Eq(char().levels[12].t, 1700)
	Eq(char().levels[12].paused, 600)
	MOCK.Advance(0.5)
	Has(Chat(), "Level 13 in 28m 20s (18m 20s leveling + 10m 00s paused).")
end)

T("a level partly paused: comparisons, records, bars and tooltips go by its leveling time", function()
	Boot()
	MOCK.Advance(99)
	MOCK.LevelUp() -- level 12: 16m 40s
	MOCK.Advance(500)
	NS.Pause:Start()
	MOCK.Advance(1000)
	NS.Pause:Stop()
	MOCK.Advance(100)
	Chat()
	MOCK.LevelUp() -- level 13: 26m 40s, 10m 00s of it leveling
	MOCK.Advance(0.5)
	Has(Chat(), "Level 14 in 26m 40s (10m 00s leveling + 16m 40s paused), 6m 40s faster than the level before.")
	NS.Pause:Start()
	MOCK.Advance(200)
	NS.Pause:Stop()
	MOCK.Advance(799.5)
	MOCK.LevelUp() -- level 14: 16m 40s, 13m 20s of it leveling
	local s = NS.Data.Stats(char())
	Eq(s.fastest.level, 13)
	Eq(s.slowest.level, 12)
	Eq(s.total, 2400)
	Eq(s.paused, 1200)
	Eq(s.longest, 1600)

	NS.UI.ShowLevels(nil)
	MOCK.Advance(0.01)
	local p = NS.UI.panels.levels
	local row13 = p.list.rows[2]
	Eq(Text(row13.cells[1]), "13 \194\187 14")
	Eq(Text(row13.cells[2]), "10m 00s", "the leveling time")
	local r, g = row13.cells[2]:GetTextColor()
	Ok(r == 0.25 and g == 1, "the fastest level by its leveling time")
	Eq(row13.pace:GetValue(), 600)
	Eq(select(2, row13.pace:GetMinMaxValues()), 1600, "bars next to the longest level, paused time included")
	Ok(row13.pace.extra:IsShown(), "the paused part of the bar")
	Near(Rect(row13.pace.extra).w, Rect(row13.pace).w, 1, "in grey, from the leveling part to the level's whole time")
	local row14 = p.list.rows[1]
	Eq(Text(row14.cells[2]), "13m 20s")
	Ok(row14.pace.extra:IsShown(), "a level neither fastest nor slowest shows its paused part too")
	Near(Rect(row14.pace.extra).w, Rect(row14.pace).w * 1000 / 1600, 1)
	Ok(not p.list.rows[3].pace.extra:IsShown(), "no grey part without a pause")
	Has(Text(p.summary), "40m 00s in total")
	Has(Text(p.summary), "13m 20s on average")
	Has(Text(p.summary), "20m 00s paused")
	Fire(row13, "OnEnter")
	Has(MOCK.TooltipText(), "Took | 26m 40s")
	Has(MOCK.TooltipText(), "Leveling | 10m 00s")
	Has(MOCK.TooltipText(), "Paused | 16m 40s")

	NS.UI.Show("overview")
	MOCK.Advance(1)
	local o = NS.UI.panels.overview
	Has(Text(o.records.rows[1].value), "10m 00s")
	Has(Text(o.records.rows[4].value), "40m 00s")
	local recent = o.recent.rows[2]
	Eq(Text(recent.time), "10m 00s")
	Ok(recent.bar.extra:IsShown(), "the recent levels show the paused part too")
end)

T("a kill or a quest that gives XP ends the pause; gathering and small quests don't", function()
	Boot()
	NS.Pause:Start()
	Chat()
	MOCK.Quest(300)
	Ok(not NS.Pause:On(), "a quest, with none before it to compare")
	Has(Chat(), "leveling again: a quest gave XP, after ")
	MOCK.Quest(300)
	NS.Pause:Start()
	MOCK.GainXP(40) -- gathering, exploring
	Ok(NS.Pause:On(), "XP without a kill or a quest")
	MOCK.Quest(60) -- a low-level quest: under a quarter of the usual 300
	Ok(NS.Pause:On(), "a small quest")
	Eq(#char().lastQuests, 2, "it doesn't count for the quests to go")
	MOCK.Quest(75)
	Ok(not NS.Pause:On(), "a quest worth a quarter of the usual")
	NS.Pause:Start()
	Chat()
	MOCK.Kill(20)
	Ok(not NS.Pause:On(), "a kill")
	Has(Chat(), "leveling again: a kill gave XP, after ")
	Eq(char().tally[12].quests, 4, "every quest counts for the level")
end)

for _, late in ipairs({ false, true }) do
	T(("the kill that ends a pause is leveling XP (kill line %s its XP)"):format(late and "after" or "before"), function()
		Boot()
		NS.Pause:Start()
		MOCK.GainXP(300) -- gathering
		MOCK.reportLate = late
		MOCK.Kill(100)
		Ok(not NS.Pause:On())
		local s = tracker().session
		Eq(s.pausedXP, 300, "only the gathering was XP while paused")
		local recent = 0
		for _, gain in ipairs(s.gains) do
			recent = recent + gain[2]
		end
		Eq(recent, 100, "the kill is in the pace of the last 10 minutes")
	end)
end

T("time paused doesn't count for XP per hour, the time to the next level or the pace of the last 10 minutes", function()
	Boot()
	MOCK.GainXP(1200)
	MOCK.Advance(599)
	Near(tracker():Rate(), 7200, 0.01)
	NS.Pause:Start()
	MOCK.GainXP(300) -- gathering while paused
	MOCK.Advance(1200)
	Near(tracker():Rate(), 7200, 0.01, "the paused 20 minutes and their XP don't count")
	Near(tracker():RecentRates(), 7200, 0.01, "the last 10 minutes of leveling were before the pause")
	NS.Pause:Stop()
	MOCK.Kill(600)
	MOCK.Advance(300)
	-- 1800 XP in 900 s of leveling.
	Near(tracker():ActiveTime(), 900, 0.01)
	Near(tracker():Rate(), 7200, 0.01)
	local cur, maxXP = tracker():XP()
	Near(tracker():ETA(), (maxXP - cur) / 7200 * 3600, 0.01)
	-- The last 10 minutes of leveling: 300 s before the pause without XP, and 300 s after it with a kill of 600 XP.
	local xpRate, killRate = tracker():RecentRates()
	Near(xpRate, 600 / 600 * 3600, 0.01)
	Near(killRate, 1 / 600 * 3600, 0.01)
	Near(tracker():KillRate(), 1 / 900 * 3600, 0.01)
end)

T("the pace of the last 10 minutes stands still while paused, even right after turning in quests", function()
	Boot()
	MOCK.Advance(299)
	for _ = 1, 10 do
		MOCK.Kill(50)
		MOCK.Advance(30)
	end
	-- The quests at the end of a dungeon, turned in back in town, then a pause.
	MOCK.Quest(600)
	MOCK.Quest(600)
	local xpRate, killRate = tracker():RecentRates()
	Near(xpRate, 1700 / 600 * 3600, 0.01)
	Near(killRate, 10 / 600 * 3600, 0.01)
	NS.Pause:Start()
	for minute = 1, 30 do
		MOCK.Advance(60)
		local x, k = tracker():RecentRates()
		Near(x, xpRate, 0.01, ("XP per hour after %d minutes paused"):format(minute))
		Near(k, killRate, 0.01, ("kills per hour after %d minutes paused"):format(minute))
	end
	-- Back to leveling: the last 10 minutes of leveling go on from before the pause.
	MOCK.Kill(50)
	Ok(not NS.Pause:On())
	MOCK.Advance(300)
	xpRate, killRate = tracker():RecentRates()
	Near(xpRate, 1750 / 600 * 3600, 0.01, "the 5 minutes before the pause and the 5 after it")
	Near(killRate, 11 / 600 * 3600, 0.01)
	MOCK.Advance(60)
	xpRate, killRate = tracker():RecentRates()
	Near(xpRate, 1650 / 600 * 3600, 0.01, "the first two kills are past the last 10 minutes of leveling")
	Near(killRate, 9 / 600 * 3600, 0.01)
end)

T("a level reached while paused: the paused time splits at the ding and the pause goes on", function()
	Boot()
	MOCK.Advance(99)
	NS.Pause:Start()
	MOCK.Advance(200)
	Chat()
	MOCK.LevelUp() -- with XP from gathering, say
	Ok(NS.Pause:On(), "still paused on level 13")
	Eq(char().levels[12].paused, 200)
	MOCK.Advance(0.5)
	Has(Chat(), "Level 13 in 20m 00s (16m 40s leveling + 3m 20s paused).")
	MOCK.Advance(99.5)
	Near(NS.Pause:LevelPaused(), 100, 0.01, "level 13's paused time")
	Near(tracker():LevelingTime(), 0, 0.01)
	Near(NS.Pause:Current(), 300, 0.01, "one pause, over both levels")
end)

T("max level ends the pause, and there's nothing to pause there", function()
	Boot({ player = { level = MOCK.maxLevel - 1 } })
	NS.Pause:Start()
	MOCK.Advance(60)
	MOCK.LevelUp()
	Ok(not NS.Pause:On(), "the pause ended")
	Eq(char().levels[MOCK.maxLevel - 1].paused, 60)
	Chat()
	SlashCmdList.LEVELTIMETRACKER("pause")
	Ok(not NS.Pause:On())
	Has(Chat(), "there's nothing to pause at max level.")
	NS.S.miniAtMax = true
	NS:Fire("SETTINGS_CHANGED", "miniAtMax")
	local mini = LevelTimeTrackerMini
	Ok(mini:IsShown() and not mini.pause:IsShown(), "no pause button on the mini tracker")
	Eq(select(2, mini.eta:GetPoint(1)), mini, "the time played goes back to the corner")
	NS.UI.Show("overview")
	MOCK.Advance(1)
	Ok(not NS.UI.panels.overview.this.pause:IsShown(), "nor on the Overview")
end)

T("logging out while paused saves the pause and the session's paused time", function()
	Boot()
	MOCK.Advance(99)
	MOCK.Quest(500)
	NS.Pause:Start()
	MOCK.GainXP(200)
	MOCK.Advance(300)
	local saved = Logout().chars[KEY]
	Eq(saved.pause.on, true)
	Eq(saved.pause.level, 12)
	Near(saved.pause.done, 300, 0.01)
	Eq(saved.pause.ran, 300)
	Eq(saved.pause.savedAt, MOCK.ServerTime())
	Eq(saved.session.paused, 300)
	Eq(saved.session.pausedXP, 200)
	Eq(#saved.session.gains, 1, "the XP while paused isn't in the last 10 minutes of leveling")
	Eq(saved.session.gains[1][1], 0, "the quest is 0 s of leveling ago: the 300 s paused don't age it")
	Eq(saved.session.gains[1][2], 500)
end)

T("a /reload while paused: the pause goes on and the seconds of the reload count as paused", function()
	local now = MOCK.ServerTime()
	local c = savedChar({ played = 17500, levelPlayed = 1300, playedAt = now - 3,
		pause = { on = true, level = 12, done = 300, ran = 300, savedAt = now - 3 },
		session = { xp = 900, levels = 0, elapsed = 600, savedAt = now - 3, paused = 300, pausedXP = 0,
			gains = { { 0, 600 }, { 200, 300 } } } })
	Boot({ db = db({ [KEY] = c }), reload = true })
	Ok(NS.Pause:On(), "still paused")
	Near(tracker():LevelTime(), 1304, 0.01)
	Near(tracker():LevelingTime(), 1000, 0.01, "the leveling time stood still through the reload")
	Near(NS.Pause:Current(), 304, 0.01, "the pause, the reload included")
	Near(NS.Pause:SessionPaused(), 304, 0.01)
	Near(tracker():ActiveTime(), 300, 0.01)
	Near(tracker():RecentRates(), 900 / 300 * 3600, 0.01, "the pace of the last 10 minutes as it was: the reload didn't age it")
	Eq(char().pause.savedAt, nil)
	-- Back to leveling, the XP ages from where it was.
	NS.Pause:Stop()
	MOCK.Advance(401)
	Near(tracker():RecentRates(), 600 / 600 * 3600, 0.01, "the 300 XP from 200 s of leveling before the reload is past the last 10 minutes")
end)

T("a new login while paused: the pause goes on, the time logged out doesn't count", function()
	-- Logged out 10 seconds ago (a /reload as quick as that counts as paused).
	local now = MOCK.ServerTime()
	local c = savedChar({ played = 17000, levelPlayed = 100, playedAt = now - 10,
		pause = { on = true, level = 12, done = 300, ran = 300, savedAt = now - 10 } })
	Boot({ db = db({ [KEY] = c }) })
	Ok(NS.Pause:On())
	-- The realm says 900 s on the level (+1 s of login), 300 s + 1 s of it paused.
	Near(tracker():LevelingTime(), 600, 0.01)
	Near(NS.Pause:Current(), 301, 0.01, "the pause so far, without the time logged out")
	Near(NS.Pause:SessionPaused(), 1, 0.01, "a new session")
end)

T("a pause saved on a level the character has left doesn't count on the new one", function()
	local c = savedChar({ pause = { on = false, level = 11, done = 500 } })
	Boot({ db = db({ [KEY] = c }) })
	Eq(NS.Pause:LevelPaused(), 0)
	Near(tracker():LevelingTime(), 901, 0.01)
end)

T("while paused: the Overview, the status line and the addon compartment", function()
	Boot()
	MOCK.Advance(98.5)
	NS.UI.Show("overview")
	MOCK.Advance(0.5)
	local p = NS.UI.panels.overview
	local button = p.this.pause
	Eq(button:GetText(), "Pause")
	Ok(Inside(button, p, 0.5), "the button fits the page")
	Fire(button, "OnEnter")
	Fire(button, "OnClick")
	Ok(NS.Pause:On())
	Eq(button:GetText(), "Resume", "right away")
	Has(MOCK.TooltipText(), "Back to leveling", "and its tooltip")
	MOCK.Advance(600)
	Eq(Text(p.banner.tiles[2].value), "16m 40s", "the leveling time")
	Eq(Text(p.this.rows[1].value), "16m 40s (10m 00s paused)")
	Has(Text(p.session.rows[1].value), "(10m 00s paused)")
	Has(Text(LevelTimeTrackerFrame.state.text), "Paused 10m 00s")
	LevelTimeTracker_OnAddonCompartmentEnter(ADDON_NAME, UIParent)
	Has(MOCK.TooltipText(), "Time on level 12 | 16m 40s")
	Has(MOCK.TooltipText(), "Paused | 10m 00s")
	Fire(button, "OnClick")
	Ok(not NS.Pause:On())
	Eq(button:GetText(), "Pause")
	MOCK.Advance(0.5)
	Has(Text(LevelTimeTrackerFrame.state.text), "Timing level 12")
end)

T("resetting the character ends the pause and its paused time", function()
	Boot()
	NS.Pause:Start()
	MOCK.Advance(60)
	NS.Options.ResetCharacter()
	Ok(not NS.Pause:On())
	Eq(char().pause, nil)
	Eq(NS.Pause:LevelPaused(), 0)
	Eq(NS.Pause:SessionPaused(), 60, "the session keeps what was paused")
end)

T("a level paused from start to end has no leveling time to rank", function()
	local c = savedChar({ levels = { [10] = { t = 600, paused = 600, at = MOCK.ServerTime() - 7200 } } })
	Boot({ db = db({ [KEY] = c }) })
	local s = NS.Data.Stats(char())
	Eq(s.count, 1)
	Eq(s.ranked, 0)
	Eq(s.fastest, nil)
	Eq(s.average, nil)
	NS.UI.Show("characters")
	MOCK.Advance(0.1)
	Fire(NS.UI.panels.characters.list.rows[1], "OnEnter")
	Has(MOCK.TooltipText(), "Time paused | 10m 00s")
	HasNot(MOCK.TooltipText(), "Fastest level")
	NS.UI.Show("overview")
	MOCK.Advance(1)
	Eq(Text(NS.UI.panels.overview.records.rows[1].value), "-")
end)

T("the Options page fits: the switches above the commands, the commands in their box", function()
	MOCK.fontScale = 1.2
	Boot()
	NS.UI.Show("options")
	local p = NS.UI.panels.options
	local box = p.commands
	Eq(#box.rows, #NS.COMMANDS)
	for i, row in ipairs(box.rows) do
		Ok(Inside(row, box, 0.5), ("command %d inside the box"):format(i))
		for _, fs in ipairs({ row.cmd, row.text }) do
			Ok(Inside(fs, box, 0.5) and Rect(fs).h <= Rect(row).h, ("command %d's text fits its line, with bigger fonts"):format(i))
		end
	end
	-- The switches of the left column (chat and the mini tracker) stay clear of the commands' title and of the right
	-- column, with bigger fonts.
	local title, right, seen = Rect(box.title), Rect(p.about).l, 0
	for _, w in ipairs(p.controls) do
		if w.label and Rect(w).l < right then
			seen = seen + 1
			local name = Text(w.label)
			Ok(Rect(w).b >= title.b + title.h, name .. ": above the commands")
			Ok(Rect(w.label).l + Rect(w.label).w <= right, name .. ": clear of the right column")
		end
	end
	Eq(seen, 8, "two chat switches and six for the mini tracker")
end)

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function playSomeLevels()
	local times = { 1200, 1000, 1500, 300, 2400 }
	for _, t in ipairs(times) do
		MOCK.GainXP(math.floor(MOCK.player.xpMax / 2))
		MOCK.Advance(t)
		MOCK.LevelUp()
	end
end

T("/ltt opens the window on the Overview and Escape closes it", function()
	Boot()
	SlashCmdList.LEVELTIMETRACKER("")
	local f = LevelTimeTrackerFrame
	Ok(f:IsShown(), "shown")
	Eq(NS.UI.current, "overview")
	Eq(Text(f.header.text), "Level Time Tracker")
	Has(Text(f.status), "1 character ")
	HasNot(Text(f.status), "1 characters")
	Has(Text(f.state.text), "Timing level 12")
	MOCK.PressEscape()
	Ok(not f:IsShown(), "Escape closes it")
	SlashCmdList.LEVELTIMETRACKER("")
	Ok(f:IsShown())
	SlashCmdList.LEVELTIMETRACKER("")
	Ok(not f:IsShown(), "/ltt again closes it")
end)

T("the Overview shows the banner, this level, the session, recent levels and records", function()
	Boot({ player = { rested = 800, resting = true } })
	playSomeLevels()
	MOCK.GainXP(500)
	MOCK.Advance(30)
	NS.UI.Show("overview")
	MOCK.Advance(1)
	local p = NS.UI.panels.overview
	local b = p.banner
	Eq(Text(b.name), FOREVER and "Frost Winterborn" or "Frost")
	Eq(Text(b.sub), "Level 17 Human Mage")
	Has(Text(b.since), "Timing since level 12")
	Eq(b.portrait:GetTexture(), "portrait:player")
	Eq(Text(b.tiles[1].value), "17")
	Eq(Text(b.tiles[2].value), "31s", "time on level 17")
	Ok(Text(b.tiles[3].value) ~= "-", "time to the next level")
	Ok(Text(b.tiles[4].value) ~= "-", "XP per hour")
	Has(Text(p.this.title), "This level: 17 \194\187 18")
	Has(Text(p.this.bar.value), "500 / ")
	Has(Text(p.this.rows[1].value), "31s")
	Has(Text(p.this.rows[5].value), "800")
	Has(Text(p.this.rows[5].value), "resting")
	Ok(p.this.bar.extra:IsShown(), "rested XP on the bar")
	local sessionXP = 500
	for lvl = 12, 16 do
		sessionXP = sessionXP + MOCK.XPFor(lvl)
	end
	Eq(Text(p.session.rows[2].value), NS.U.Number(sessionXP) .. " (5 levels)", "XP and levels this session")
	local rows = p.recent.rows
	Eq(Text(rows[1].level), "16 \194\187 17")
	Eq(Text(rows[1].time), "40m 00s")
	Eq(Text(rows[1].date), "Today")
	Eq(Text(rows[2].time), "5m 00s")
	Ok(rows[1].bar:GetValue() > rows[2].bar:GetValue(), "the longer level has the longer bar")
	Ok(Rect(rows[1].bar:GetStatusBarTexture()).w > Rect(rows[2].bar:GetStatusBarTexture()).w, "drawn longer")
	Ok(not rows[6]:IsShown(), "only the levels there are")
	Ok(not p.recent.empty:IsShown())
	Has(Text(p.records.rows[1].value), "5m 00s")
	Has(Text(p.records.rows[1].value), "(level 15)")
	Has(Text(p.records.rows[2].value), "40m 00s")
	Has(Text(p.records.rows[4].value), "(5 levels)")
	Fire(rows[1], "OnEnter")
	Has(MOCK.TooltipText(), "Level 16 \194\187 17")
	Has(MOCK.TooltipText(), "Took | 40m 00s")
	Has(MOCK.TooltipText(), "Zone | Elwynn Forest")
	Fire(rows[1], "OnClick", "LeftButton")
	Eq(NS.UI.current, "levels", "a click on a recent level opens the Levels page")
end)

T("the Overview before any level and before /played answered", function()
	MOCK.playedDelay = 10
	Boot({ wait = 0.5 })
	NS.UI.Show("overview")
	MOCK.Advance(1)
	local p = NS.UI.panels.overview
	Has(Text(p.this.rows[1].value), "reading /played")
	Ok(p.recent.empty:IsShown(), "the empty note")
	Has(Text(LevelTimeTrackerFrame.state.text), "Reading /played")
	MOCK.Advance(10)
	HasNot(Text(p.this.rows[1].value), "reading")
end)

T("the Overview at max level", function()
	Boot({ player = { level = MOCK.maxLevel } })
	NS.UI.Show("overview")
	MOCK.Advance(1)
	local p = NS.UI.panels.overview
	Eq(Text(p.banner.tiles[1].label), "Max level")
	Eq(Text(p.banner.tiles[2].label), "Played")
	Has(Text(p.this.title), "Max level")
	Has(Text(LevelTimeTrackerFrame.state.text), "Max level")
end)

local function checkFits(scale)
	MOCK.fontScale = scale
	Boot()
	playSomeLevels()
	NS.UI.Show("overview")
	MOCK.Advance(1)
	local p = NS.UI.panels.overview
	local frame = LevelTimeTrackerFrame
	for _, box in ipairs({ p.banner, p.this, p.session, p.recent, p.records }) do
		Ok(Inside(box, frame.content, 0.5), "box inside the window")
		for i, row in ipairs(box.rows or {}) do
			if row:IsShown() then
				Ok(Inside(row, box, 0.5), ("row %d inside its box (font %d%%)"):format(i, scale * 100))
				for _, fs in ipairs({ row.label, row.value }) do
					if fs then
						Ok(Inside(fs, box, 0.5), ("text of row %d inside its box: %s"):format(i, Text(fs)))
					end
				end
			end
		end
	end
	for i, t in ipairs(p.banner.tiles) do
		Ok(Inside(t.value, p.banner, 0.5) and Inside(t.label, p.banner, 0.5), "banner tile " .. i .. " inside the banner")
	end
	Ok(Inside(p.banner.name, p.banner, 0.5) and Inside(p.banner.since, p.banner, 0.5), "banner text inside")
	local ring = Rect(p.banner.ring)
	local banner = Rect(p.banner)
	Ok(ring.b >= banner.b and ring.b + ring.h <= banner.b + banner.h, "the portrait ring fits the banner")
	for _, page in ipairs({ "levels", "characters", "options" }) do
		NS.UI.Show(page)
	end
	for _, tab in ipairs(frame.tabs.tabs) do
		Ok(Rect(tab).b < Rect(frame).b, "tabs under the window")
	end
end

T("the Overview fits at Blizzard's font sizes", function()
	checkFits(1)
end)

T("the Overview fits with fonts a UI addon made bigger", function()
	checkFits(1.2)
end)

T("the Levels page: every level, fastest green, slowest orange, sorting", function()
	Boot()
	playSomeLevels()
	NS.UI.ShowLevels(nil)
	MOCK.Advance(0.01)
	local p = NS.UI.panels.levels
	local list = p.list
	Eq(#list.view, 5)
	local first = list.rows[1]
	Eq(Text(first.cells[1]), "16 \194\187 17", "highest level first")
	Eq(Text(first.cells[2]), "40m 00s")
	local r, g = first.cells[2]:GetTextColor()
	Ok(r == 1 and g == 0.5, "slowest in orange")
	local fastest = list.rows[2]
	r, g = fastest.cells[2]:GetTextColor()
	Ok(r == 0.25 and g == 1, "fastest in green")
	Ok(first.pace:GetValue() > fastest.pace:GetValue(), "pace bars")
	Ok(Inside(first.pace, first, 0.5), "the pace bar sits in its row")
	Has(Text(first.cells[6]), ", ")
	Eq(Text(first.cells[8]), "Elwynn Forest")
	Has(Text(p.summary), "5 levels timed")
	Ok(not p.mine:IsShown(), "no back button on your own levels")
	-- Sort by time (longest first), then shortest first.
	list:ToggleSort("time")
	Eq(Text(list.rows[1].cells[2]), "40m 00s")
	list:ToggleSort("time")
	Eq(Text(list.rows[1].cells[2]), "5m 00s")
	Fire(list.rows[1], "OnEnter")
	Has(MOCK.TooltipText(), "Took | 5m 00s")
end)

T("the Characters page: click shows a character's levels, right-click forgets one (asking first)", function()
	local alt = savedChar({ name = "Alt", class = "ROGUE", level = 30, lastSeen = MOCK.ServerTime() - 3 * 86400,
		played = 50000, levels = { [28] = { t = 1800, at = MOCK.ServerTime() - 4 * 86400 }, [29] = { t = 2400 } } })
	local altKey, altLabel = "Alt-Draenor", "Alt - Draenor"
	if FOREVER then
		alt.surname, altKey, altLabel = "Shadowmere", "Alt-Shadowmere", "Alt Shadowmere"
	else
		alt.realm = "Draenor"
	end
	Boot({ db = db({ [altKey] = alt }) })
	NS.UI.Show("characters")
	MOCK.Advance(0.01)
	local p = NS.UI.panels.characters
	local list = p.list
	Eq(#list.view, 2)
	Has(Text(p.summary), "2 characters, 2 still leveling")
	local mine, other = list.rows[1], list.rows[2]
	Has(Text(mine.cells[1]), FOREVER and "Frost Winterborn (you)" or "Frost (you)  Lightbringer")
	Eq(Text(mine.cells[6]), "Now")
	Has(Text(other.cells[1]), FOREVER and "Alt Shadowmere" or "Alt  Draenor")
	Eq(Text(other.cells[3]), "1h 10m", "time leveling")
	Eq(Text(other.cells[6]), "3 days ago")
	Fire(other, "OnEnter")
	Has(MOCK.TooltipText(), altLabel)
	Has(MOCK.TooltipText(), "Right-click: forget this character")
	Fire(other, "OnClick", "LeftButton")
	Eq(NS.UI.current, "levels")
	Has(Text(NS.UI.panels.levels.name), FOREVER and "Alt Shadowmere" or "Alt  Draenor")
	Ok(NS.UI.panels.levels.mine:IsShown(), "a way back to your own levels")
	NS.UI.panels.levels.mine:Click()
	Has(Text(NS.UI.panels.levels.name), "Frost")
	NS.UI.Show("characters")
	Fire(list.rows[1], "OnClick", "RightButton")
	Eq(#MOCK.popups, 0, "you can't forget yourself")
	Fire(list.rows[2], "OnClick", "RightButton")
	Eq(#MOCK.popups, 1, "asks first")
	Has(MOCK.popups[1].text, "Forget " .. altLabel .. "?")
	MOCK.AcceptPopup()
	Eq(LevelTimeTrackerDB.chars[altKey], nil, "forgotten")
	MOCK.Advance(1)
	Eq(#list.view, 1)
end)

T("Options: switches, the UI size and the look", function()
	Boot()
	NS.UI.Show("options")
	local p = NS.UI.panels.options
	local announce = p.controls[1]
	announce:Click()
	Eq(NS.S.announce, false)
	MOCK.Advance(1)
	Ok(not p.compare:IsEnabled(), "compare greyed out without announcing")
	Chat()
	MOCK.LevelUp()
	MOCK.Advance(0.5)
	Eq(Chat(), "", "no chat line")
	announce:Click()
	Eq(NS.S.announce, true)
	-- The UI size changes when the slider is let go.
	local slider
	for _, w in ipairs(p.controls) do
		if w.GetObjectType and w:GetObjectType() == "Slider" then slider = w end
	end
	slider:SetValue(120)
	Eq(LevelTimeTrackerFrame:GetScale(), 1, "not while dragging")
	MOCK.DragSlider(slider, 120)
	Eq(NS.S.scale, 1.2)
	Near(LevelTimeTrackerFrame:GetScale(), 1.2, 0.001, "the window")
	Near(LevelTimeTrackerMini:GetScale(), 1.2, 0.001, "the mini tracker")
	-- Themes repaint the classic art.
	local steel
	for _, w in ipairs(p.controls) do
		if w.label and Text(w.label) == "Steel" then steel = w end
	end
	steel:Click()
	Eq(NS.W.themeId, "steel")
	Eq(NS.S.theme, "steel")
	Ok(LevelTimeTrackerFrame.header.art[1]:IsDesaturated(), "the header plate in steel")
	Ok(steel:GetChecked(), "the radio button")
	for _, page in ipairs({ "overview", "levels", "characters" }) do
		NS.UI.Show(page)
	end
	Has(Text(p.version), "Version " .. NS.version)
	Eq(NS.version, MOCK.api.C_AddOns.GetAddOnMetadata("LevelTimeTracker", "Version"), "the version comes from the TOC")
end)

T("every look paints every page", function()
	Boot()
	playSomeLevels()
	for _, id in ipairs(NS.W.THEME_ORDER) do
		NS.W.SetTheme(id)
		for _, page in ipairs({ "overview", "levels", "characters", "options" }) do
			NS.UI.Show(page)
			MOCK.Advance(0.6)
		end
	end
	Ok(not NS.W.SetTheme("nope"), "an unknown look")
	Eq(NS.W.themeId, "alliance", "the look stays as it was")
end)

T("reset asks first and starts timing again", function()
	Boot()
	playSomeLevels()
	SlashCmdList.LEVELTIMETRACKER("reset")
	Eq(#MOCK.popups, 1)
	Eq(next(char().levels) ~= nil, true, "nothing gone yet")
	Chat()
	MOCK.AcceptPopup()
	Eq(next(char().levels), nil)
	Eq(char().first.level, 17)
	Has(Chat(), "Timing starts again from level 17.")
end)

T("the page in the game's settings", function()
	Boot()
	Ok(MOCK.settings.registered, "registered under AddOns")
	Eq(MOCK.settings.name, "Level Time Tracker")
	local panel = MOCK.settings.panel
	panel:Show()
	Ok(panel.checks[1]:GetChecked(), "announce on")
	panel.checks[2]:Click()
	Eq(NS.S.mini, false)
	Ok(not LevelTimeTrackerMini:IsShown(), "the mini tracker went away")
	panel:OnDefault()
	Eq(NS.S.mini, true)
	Ok(LevelTimeTrackerMini:IsShown(), "back with the defaults")
	panel.open:Click()
	Ok(LevelTimeTrackerFrame:IsShown(), "the button opens the window")
end)

---------------------------------------------------------------------------
-- The mini tracker
---------------------------------------------------------------------------
T("the mini tracker: level, time, XP bar; click, right-click, drag", function()
	Boot({ player = { rested = 500 } })
	local mini = LevelTimeTrackerMini
	Ok(mini:IsShown(), "on by default")
	MOCK.GainXP(1000)
	MOCK.Advance(200)
	Eq(Text(mini.level), "12")
	Eq(Text(mini.time), "18m 21s")
	Has(Text(mini.bar.value), "%")
	Ok(mini.bar.extra:IsShown(), "rested XP")
	Fire(mini, "OnEnter")
	Has(MOCK.TooltipText(), "Time on this level | 18m 21s")
	Has(MOCK.TooltipText(), "Click: open Level Time Tracker")
	Fire(mini, "OnMouseUp", "LeftButton")
	Ok(LevelTimeTrackerFrame:IsShown(), "click opens the window")
	Fire(mini, "OnMouseUp", "LeftButton")
	Ok(not LevelTimeTrackerFrame:IsShown(), "and closes it")
	Fire(mini, "OnMouseUp", "RightButton")
	Eq(NS.UI.current, "options", "right-click: options")
	-- Dragging moves it and remembers where; the click that ends a drag doesn't toggle the window.
	NS.UI.Hide()
	Fire(mini, "OnDragStart")
	Ok(mini._moving, "moving")
	MOCK.dragTo = { 300, 600 }
	Fire(mini, "OnDragStop")
	Fire(mini, "OnMouseUp", "LeftButton")
	Ok(not LevelTimeTrackerFrame:IsShown(), "no toggle after a drag")
	local pos = NS.S.pos.LevelTimeTrackerMini
	Ok(pos and pos.point == "CENTER", "saved, relative to the centre of the screen")
	local r = Rect(mini)
	Near(r.l, 300, 1, "where it was dropped (left)")
	Near(r.b + r.h, 600, 1, "where it was dropped (top)")
	-- Locked: no drag, clicks still work.
	NS.S.miniLocked = true
	Fire(mini, "OnDragStart")
	Ok(not mini._moving, "locked")
	Fire(mini, "OnMouseUp", "LeftButton")
	Ok(LevelTimeTrackerFrame:IsShown(), "the click still works")
end)

T("the mini tracker goes away at max level, in combat (if wanted) and in pet battles", function()
	Boot()
	local mini = LevelTimeTrackerMini
	Ok(mini:IsShown())
	NS.S.miniHideCombat = true
	MOCK.combat = true
	MOCK.Fire("PLAYER_REGEN_DISABLED")
	Ok(not mini:IsShown(), "hidden in combat")
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	Ok(mini:IsShown(), "back after combat")
	MOCK.petBattle = true
	MOCK.Fire("PET_BATTLE_OPENING_START")
	Ok(not mini:IsShown(), "hidden in a pet battle")
	MOCK.petBattle = false
	MOCK.Fire("PET_BATTLE_CLOSE")
	Ok(mini:IsShown())
	-- Up to max level.
	MOCK.player.level = MOCK.maxLevel - 1
	MOCK.player.xpMax = MOCK.XPFor(MOCK.player.level)
	MOCK.Fire("PLAYER_LEVEL_UP", MOCK.maxLevel - 1)
	MOCK.LevelUp()
	Ok(not mini:IsShown(), "hidden at max level")
	NS.S.miniAtMax = true
	NS:Fire("SETTINGS_CHANGED", "miniAtMax")
	Ok(mini:IsShown(), "kept at max level when wanted")
	Eq(Text(mini.time), "Max level")
end)

T("an option makes the time to the next level the mini tracker's big number", function()
	Boot()
	local mini = LevelTimeTrackerMini
	Eq(NS.S.miniToGo, false, "off by default")
	NS.UI.Show("options")
	local check = NS.UI.panels.options.miniToGo
	check:Click()
	Eq(NS.S.miniToGo, true)
	Eq(Text(mini.time), "- to go", "before there is a pace to go by")
	Eq(Text(mini.eta), "", "the time on this level is gone")
	MOCK.GainXP(1000)
	MOCK.Advance(200)
	local eta = tracker():ETA()
	Ok(eta, "a pace")
	local shown = NS.U.Duration(eta)
	Eq(mini.time:GetText(), shown .. "|cff9d9d9d to go|r", "the time in white, the words in grey")
	Eq(Text(mini.eta), "", "nothing next to the button")
	Ok(Inside(mini.time, mini) and not mini.time:IsTruncated(), "room for it")
	Fire(mini, "OnEnter")
	Has(MOCK.TooltipText(), "Time on this level | 18m 21s", "the time on this level is still in the tooltip")
	-- Paused: it stands still, in grey, next to the pause (both fit, with bigger fonts too).
	NS.Pause:Start()
	MOCK.Advance(90)
	Eq(mini.time:GetText(), "|cff9d9d9d" .. shown .. "|r")
	Eq(Text(mini.eta), "Paused 1m 30s")
	MOCK.fontScale = 1.2
	MOCK.Advance(600) -- "Paused 11m 30s"
	Ok(not mini.time:IsTruncated() and Rect(mini.time).l + 0.55 * 12 * 1.2 * #shown <= Rect(mini.eta).l,
		"the time to go and the pause side by side")
	MOCK.fontScale = 1
	NS.Pause:Stop()
	-- Experience off: nothing to go by.
	MOCK.player.xpDisabled = true
	MOCK.Advance(1)
	Eq(Text(mini.time), "- to go")
	Eq(Text(mini.eta), "XP off")
	MOCK.player.xpDisabled = false
	-- Off again: the time on this level, and the time to go small next to the button.
	check:Click()
	Eq(NS.S.miniToGo, false)
	Eq(Text(mini.time), NS.U.Duration(tracker():LevelingTime()))
	Eq(Text(mini.eta), NS.U.Duration(tracker():ETA()) .. " to go")
end)

---------------------------------------------------------------------------
-- Commands, compartment, key bindings
---------------------------------------------------------------------------
T("slash commands", function()
	Boot()
	local run = SlashCmdList.LEVELTIMETRACKER
	run("levels")
	Eq(NS.UI.current, "levels")
	run("chars")
	Eq(NS.UI.current, "characters")
	run("options")
	Eq(NS.UI.current, "options")
	run("OVERVIEW")
	Eq(NS.UI.current, "overview")
	run("mini")
	Eq(NS.S.mini, false)
	Ok(not LevelTimeTrackerMini:IsShown())
	run("mini")
	Ok(LevelTimeTrackerMini:IsShown())
	Chat()
	run("lock")
	Eq(NS.S.miniLocked, true)
	Has(Chat(), "Mini tracker locked.")
	MOCK.Advance(20)
	run("played")
	Eq(MOCK.requests, 2)
	MOCK.Advance(1)
	Eq(MOCK.chatPlayed, 3, "/ltt played shows /played in chat")
	run("pause")
	Ok(NS.Pause:On(), "/ltt pause")
	run("pause")
	Ok(not NS.Pause:On(), "again: back to leveling")
	run("pause")
	run("resume")
	Ok(not NS.Pause:On(), "/ltt resume")
	Chat()
	run("resume")
	Has(Chat(), "the leveling time isn't paused.")
	run("help")
	local help = Chat()
	Has(help, "/ltt levels")
	Has(help, "/ltt pause")
	Has(help, "/ltt reset")
	run("dance")
	Has(Chat(), "There's no command dance.")
end)

T("the addon compartment", function()
	Boot()
	LevelTimeTracker_OnAddonCompartmentClick(ADDON_NAME, "LeftButton")
	Ok(LevelTimeTrackerFrame:IsShown())
	LevelTimeTracker_OnAddonCompartmentClick(ADDON_NAME, "LeftButton")
	Ok(not LevelTimeTrackerFrame:IsShown())
	LevelTimeTracker_OnAddonCompartmentClick(ADDON_NAME, "RightButton")
	Eq(NS.S.mini, false)
	MOCK.Advance(100)
	LevelTimeTracker_OnAddonCompartmentEnter(ADDON_NAME, UIParent)
	Has(MOCK.TooltipText(), "Time on level 12 | 16m 41s")
	LevelTimeTracker_OnAddonCompartmentLeave(ADDON_NAME, UIParent)
	Ok(not GameTooltip:IsShown())
end)

T("the key bindings", function()
	Boot()
	local f = assert(io.open(ROOT .. "/Bindings.xml", "r"))
	local xml = f:read("*a")
	f:close()
	local ran = 0
	for name, body in xml:gmatch('<Binding name="([%w_]+)"[^>]*>(.-)</Binding>') do
		Ok(rawget(_G, "BINDING_NAME_" .. name), "a label for " .. name)
		assert(loadstring(body))()
		ran = ran + 1
	end
	Eq(ran, 3)
	Ok(LevelTimeTrackerFrame:IsShown(), "toggle binding")
	Eq(NS.S.mini, false, "mini tracker binding")
	Ok(NS.Pause:On(), "pause binding")
	Ok(rawget(_G, "BINDING_HEADER_LEVELTIMETRACKER"))
end)

T("the tabs stay under the window's border when a click raises it", function()
	Boot()
	NS.UI.Show()
	local f = LevelTimeTrackerFrame
	Eq(f:GetFrameStrata(), "MEDIUM", "among the game's own windows")
	Eq(f.tabs.tabs[1]:GetFrameLevel(), math.max(1, f:GetFrameLevel() - 1))
	f:SetFrameLevel(40) -- the game raised it
	MOCK.Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
	MOCK.Advance(0.01)
	Eq(f.tabs.tabs[1]:GetFrameLevel(), 39, "tabs followed")
end)

T("the window remembers where it was and fits the screen at any UI size", function()
	Boot()
	NS.UI.Show()
	local f = LevelTimeTrackerFrame
	Fire(f, "OnDragStart")
	MOCK.dragTo = { 200, 700 }
	Fire(f, "OnDragStop")
	local pos = NS.S.pos.LevelTimeTrackerFrame
	Ok(pos, "saved")
	local before = Rect(f)
	NS.S.scale = 1.5
	NS:Fire("SETTINGS_CHANGED", "scale")
	local after = Rect(f)
	Near(after.l + after.w / 2, before.l + before.w / 2, 1, "the centre stays put")
	Ok(after.h + 18 + 28 <= MOCK.screen.height, "fits the screen with its header and tabs")
end)
