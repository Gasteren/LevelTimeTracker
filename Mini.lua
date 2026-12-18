-- Mini.lua: the mini tracker. A small box with your level, the time on it, the time to the next level and the XP bar.
-- Click: the window. Right-click: options. Drag: move it (unless locked). Its button pauses the leveling time.
local ADDON, ns = ...
local L, U, C, COLOR = ns.L, ns.U, ns.C, ns.COLOR
local W, Data, UI = ns.W, ns.Data, ns.UI

local format, floor, max = string.format, math.floor, math.max

local Mini = ns:NewModule("Mini")

local WIDTH, HEIGHT = 228, 50
-- The line with the kills and quests to go (Options: "Show kills and quests to go").
local LINE = 14
local TICK = 1
-- The pause and play buttons of the game's stopwatch.
local BUTTON = 20
local PAUSE_ART = "Interface\\TimeManager\\PauseButton"
local PLAY_ART = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
local BUTTON_GLOW = "Interface\\Buttons\\UI-Common-MouseHilight"

local frame

local function tip(self)
	local T = ns.Tracker
	local lines = {}
	if T:AtMax() then
		local played = T:Played()
		lines[#lines + 1] = { L["Max level"], tostring(T.level) }
		if played then
			lines[#lines + 1] = { L["Played in total"], U.DurationLong(played) }
		end
	else
		local cur, maxXP, rested, frac = T:XP()
		local leveling, rate, eta = T:LevelingTime(), T:Rate(), T:ETA()
		lines[#lines + 1] = { L["Time on this level"], leveling and U.DurationLong(leveling) or L["reading /played..."] }
		local paused = ns.Pause:LevelPaused()
		if paused >= 1 then
			lines[#lines + 1] = { L["Paused on this level"], U.DurationLong(paused) }
		end
		lines[#lines + 1] = { L["Experience"], format("%s / %s (%d%%)", U.Number(cur), U.Number(maxXP), floor(frac * 100)) }
		lines[#lines + 1] = { L["XP to go"], U.Number(max(0, maxXP - cur)) }
		local kills, quests = ns.Sources:ToGo()
		if kills then
			lines[#lines + 1] = { L["Kills to go"], format(L["about %s"], U.Number(kills)) }
		end
		if quests then
			lines[#lines + 1] = { L["Quests to go"], format(L["about %s"], U.Number(quests)) }
		end
		if rested > 0 then
			lines[#lines + 1] = { L["Rested XP"], U.Number(rested) }
		end
		lines[#lines + 1] = { L["XP per hour"], rate and U.Short(rate) or "-" }
		local s = T.session
		if s.kills > 0 then
			local killRate = T:KillRate()
			lines[#lines + 1] = { L["Kills this session"], U.Number(s.kills)
				.. (killRate and " (" .. format(L["%s/h"], U.Short(killRate)) .. ")" or "") }
		end
		local recentXP, recentKills = T:RecentRates()
		if recentXP then
			lines[#lines + 1] = { L["Last 10 minutes"], format(L["%s XP/h"], U.Short(recentXP))
				.. (recentKills > 0 and ", " .. format(L["%s kills/h"], U.Short(recentKills)) or "") }
		end
		lines[#lines + 1] = { L["Next level in"], eta and U.Duration(eta) or "-" }
		local c = T.char
		local prev = c and c.levels[T.level - 1]
		if Data.Timed(prev) then
			local prevPaused = Data.Paused(prev)
			lines[#lines + 1] = { format(L["Level %d took"], T.level - 1), U.DurationLong(Data.LevelingTime(prev))
				.. (prevPaused and C(COLOR.grey, " + " .. format(L["%s paused"], U.Duration(prevPaused))) or "") }
		end
	end
	lines[#lines + 1] = " "
	lines[#lines + 1] = C(COLOR.grey, L["Click: open Level Time Tracker"])
	lines[#lines + 1] = C(COLOR.grey, L["Right-click: options"])
	if not ns.S.miniLocked then
		lines[#lines + 1] = C(COLOR.grey, L["Drag: move"])
	end
	W.ShowTip(self, format(L["Level %d"], T.level), lines, "ANCHOR_BOTTOM")
end

-- With the line of kills and quests to go, or without.
local function layout()
	local line = ns.S.miniKills and true or false
	if frame.line == line then
		return
	end
	frame.line = line
	frame:SetHeight(HEIGHT + (line and LINE or 0))
	local y = line and 9 + LINE or 9
	frame.bar:ClearAllPoints()
	frame.bar:SetPoint("BOTTOMLEFT", 11, y)
	frame.bar:SetPoint("BOTTOMRIGHT", -11, y)
	frame.togo:SetShown(line)
	frame.pace:SetShown(line)
end

-- The pause button, while there is something to pause (not at max level); the time to go sits next to it.
local function showButton(shown)
	if frame.buttonShown == shown then
		return
	end
	frame.buttonShown = shown
	frame.pause:SetShown(shown)
	frame.eta:ClearAllPoints()
	if shown then
		frame.eta:SetPoint("RIGHT", frame.pause, "LEFT", -1, 0)
	else
		frame.eta:SetPoint("TOPRIGHT", -10, -10)
	end
end

-- The time to the next level as the big number (Options: "Show the time to level up instead"): "13m 28s to go" with
-- the words in grey, or all grey before there is a pace to go by ("- to go").
local function bigToGo(eta, paused)
	if paused then
		-- It stands still, in grey, and leaves room for "Paused 12m 26s" next to it.
		return C(COLOR.grey, eta and U.Duration(eta) or "-")
	end
	local text = L["%s to go"]
	local before, after = text:match("^(.-)%%s(.*)$")
	if not eta or not before then
		return C(COLOR.grey, format(text, eta and U.Duration(eta) or "-"))
	end
	return (before ~= "" and C(COLOR.grey, before) or "") .. U.Duration(eta) .. (after ~= "" and C(COLOR.grey, after) or "")
end

local function update()
	if not frame or not frame:IsShown() then
		return
	end
	layout()
	local T = ns.Tracker
	frame.level:SetText(tostring(T.level))
	if T:AtMax() then
		local played = T:Played()
		showButton(false)
		frame.time:SetText(L["Max level"])
		frame.eta:SetText(played and C(COLOR.grey, U.Duration(played) .. " " .. L["played"]) or "")
		frame.bar:Set("", 1, 1, W.GOLD[1] * 0.8, W.GOLD[2] * 0.8, 0, "")
		frame.bar:SetExtra(nil)
		frame.togo:SetText("")
		frame.pace:SetText("")
		return
	end
	showButton(true)
	local paused = ns.Pause:On()
	local b = frame.pause
	b:SetNormalTexture(paused and PLAY_ART or PAUSE_ART)
	b.tipTitle = paused and L["Resume"] or L["Pause"]
	b.tipText = paused and UI.RESUME_TIP or UI.PAUSE_TIP
	-- The big number: the time on this level (it stands still, in grey, while paused), or the time to the next level.
	local toGoFirst = ns.S.miniToGo
	local leveling, eta = T:LevelingTime(), T:ETA()
	if toGoFirst then
		frame.time:SetText(bigToGo(eta, paused))
	elseif leveling then
		frame.time:SetText(paused and C(COLOR.grey, U.Duration(leveling)) or U.Duration(leveling))
	else
		frame.time:SetText(C(COLOR.grey, "..."))
	end
	-- Next to the button: the pause or experience being off, else the time to go (when it isn't the big number).
	if paused then
		frame.eta:SetText(C(COLOR.orange, format(L["Paused %s"], U.Duration(ns.Pause:Current()))))
	elseif T:XPDisabled() then
		frame.eta:SetText(C(COLOR.orange, L["XP off"]))
	elseif toGoFirst then
		frame.eta:SetText("")
	else
		frame.eta:SetText(eta and C(COLOR.grey, format(L["%s to go"], U.Duration(eta))) or "")
	end
	local cur, maxXP, rested, frac = T:XP()
	local color = paused and W.PAUSED or W.XP
	frame.bar:Set("", cur, maxXP, color[1], color[2], color[3], format("%d%%", floor(frac * 100)))
	frame.bar:SetExtra(rested, W.RESTED[1], W.RESTED[2], W.RESTED[3])
	if frame.line then
		if T:XPDisabled() then
			frame.togo:SetText("")
			frame.pace:SetText("")
		else
			local kills, quests = ns.Sources:ToGo()
			frame.togo:SetText(UI.ToGoText(kills, quests, true) or C(COLOR.grey, L["no kills or quests yet"]))
			local recentXP = T:RecentRates()
			frame.pace:SetText(C(COLOR.grey, format(L["%s XP/h"], recentXP and U.Short(recentXP) or "-")))
		end
	end
end

local function build()
	frame = W.Frame(UIParent, "box", "LevelTimeTrackerMini")
	frame:SetSize(WIDTH, HEIGHT)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetDontSavePosition(true)
	frame:SetScale(W.Scale())
	W.windows[#W.windows + 1] = frame
	W.RestorePos(frame, "TOP", "TOP", 0, -84)

	frame.level = frame:CreateFontString(nil, "ARTWORK", "LevelTimeTrackerFontNormalLarge")
	frame.level:SetPoint("TOPLEFT", 10, -8)
	frame.time = W.OneLine(frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight"))
	frame.time:SetPoint("LEFT", frame.level, "RIGHT", 8, 0)
	frame.time:SetJustifyH("LEFT")
	frame.pause = CreateFrame("Button", nil, frame)
	frame.pause:SetSize(BUTTON, BUTTON)
	frame.pause:SetPoint("TOPRIGHT", -6, -6)
	frame.pause:SetNormalTexture(PAUSE_ART)
	frame.pause:SetHighlightTexture(BUTTON_GLOW, "ADD")
	frame.pause:SetScript("OnClick", function(self)
		W.Sound("click")
		-- The PAUSE message redraws the tracker right away; the tooltip under the mouse follows.
		ns.Pause:Toggle()
		W.RefreshTip(self)
	end)
	W.AttachTooltip(frame.pause, L["Pause"], UI.PAUSE_TIP, "ANCHOR_BOTTOM")
	frame.eta = W.OneLine(frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"))
	frame.eta:SetJustifyH("RIGHT")
	showButton(true)
	frame.time:SetPoint("RIGHT", frame.eta, "LEFT", -6, 0)

	frame.bar = W.Bar(frame, 11)
	frame.bar:SetPoint("BOTTOMLEFT", 11, 9)
	frame.bar:SetPoint("BOTTOMRIGHT", -11, 9)

	frame.pace = W.OneLine(frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"))
	frame.pace:SetPoint("BOTTOMRIGHT", -10, 7)
	frame.pace:SetJustifyH("RIGHT")
	frame.togo = W.OneLine(frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"))
	frame.togo:SetPoint("BOTTOMLEFT", 10, 7)
	frame.togo:SetPoint("RIGHT", frame.pace, "LEFT", -6, 0)
	frame.togo:SetJustifyH("LEFT")

	frame:SetScript("OnDragStart", function(self)
		self.locked = ns.S.miniLocked
		self.dragged = W.StartMoving(self)
	end)
	frame:SetScript("OnDragStop", W.StopMoving)
	frame:SetScript("OnMouseUp", function(self, button)
		if self.dragged then
			self.dragged = false
			return
		end
		if button == "RightButton" then
			W.Sound("click")
			UI.Show("options")
		elseif button == "LeftButton" then
			UI.Toggle()
		end
	end)
	frame:SetScript("OnEnter", tip)
	frame:SetScript("OnLeave", W.HideTip)
	frame:SetScript("OnShow", update)

	local elapsed = 0
	frame:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed >= TICK then
			elapsed = 0
			update()
		end
	end)
	return frame
end

-- Whether the mini tracker should be on the screen now.
function Mini.Wanted()
	local S, T = ns.S, ns.Tracker
	if not S.mini or not T.char then
		return false
	end
	if T:AtMax() and not S.miniAtMax then
		return false
	end
	if S.miniHideCombat and InCombatLockdown and InCombatLockdown() then
		return false
	end
	if C_PetBattles and C_PetBattles.IsInBattle and C_PetBattles.IsInBattle() then
		return false
	end
	return true
end

function Mini.Update()
	local wanted = Mini.Wanted()
	if wanted and not frame then
		build()
	end
	if frame then
		frame:SetShown(wanted)
		if wanted then
			update()
		end
	end
end

function Mini.Toggle()
	ns.S.mini = not ns.S.mini
	ns:Fire("SETTINGS_CHANGED", "mini")
	if ns.S.mini and not Mini.Wanted() then
		ns.Print(ns.Tracker:AtMax() and L["The mini tracker is on, but hidden at max level (see Options)."]
			or L["The mini tracker is on, but hidden right now."])
	end
end

function Mini:Enable()
	Mini.Update()
	local function refresh()
		Mini.Update()
	end
	ns:RegisterEvent("PLAYER_REGEN_DISABLED", refresh)
	ns:RegisterEvent("PLAYER_REGEN_ENABLED", refresh)
	ns:RegisterEvent("PET_BATTLE_OPENING_START", refresh)
	ns:RegisterEvent("PET_BATTLE_CLOSE", refresh)
end

for _, message in ipairs({ "LEVEL_UP", "PLAYED", "XP", "SETTINGS_CHANGED", "THEME_CHANGED", "DATA_CHANGED", "PAUSE" }) do
	ns:On(message, function()
		if ns.loggedIn then
			Mini.Update()
		end
	end)
end
