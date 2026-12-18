# Level Time Tracker

> ⏱️ See how long every level takes, on every character, in **World of Warcraft: Midnight** and **World of Warcraft: Forever**.

## 🧭 Introduction

**Level Time Tracker** times every level you gain, to the second, and keeps the times of all your characters. It counts time the way `/played` does: all the time you are logged in on a character, and never the time you spend logged out. It even times the level you are on when you install it, because the game tells it how long you have already played that level.

Everything is in one window in the style of the game's own frames, with a small **mini tracker** to keep on screen while you level.

## ✨ Features

- ⏱️ **Every level timed to the second**, with the date, the zone you were in and your `/played` at that moment
- ⚔️ **Kills and quests per level**, and where each level's XP came from: `37 kills (62%), 5 quests (35%)`, the rest from exploring and the like
- 🎯 **Kills or quests to go**: about how many more the level takes, at the XP of your last kills and quests (rested XP included)
- 💬 **A line in chat on every level-up**: `Level 24 in 41m 12s (37 kills, 5 quests), 3m 05s faster than the level before.`
- ⏸️ **A pause button** for time that isn't leveling (waiting for friends, crafting, fishing): it counts apart, so a level shows `Level 24 in 1h 05m 12s (41m 12s leveling + 24m 00s paused)`. Your next kill or quest that gives XP ends the pause by itself
- 📈 **XP per hour** for the session and **the time to your next level** at that pace (a `/reload` doesn't reset them)
- 🔥 **Your pace right now**: the XP and the kills per hour of the last 10 minutes, so you see how fast you are grinding
- 🛌 **Rested XP** on the experience bar, as in the game
- 🏆 **Records**: your fastest, slowest and average level, all the time you spent leveling, and where its XP came from
- 📜 **Every level in a list** you can sort, with a bar that shows how long each level took next to the others (time paused in grey), and its kills and quests
- 👥 **All your characters** on one page: level, time spent leveling, average level, `/played` and when you last played them
- 🪟 **Mini tracker**: your level, the time on it, the time to the next level, the XP bar, the pause button, and the kills or quests to go with your XP per hour, in a small box you can drag anywhere. It can also lead with the time to your next level instead of the time on this one
- 🎨 **Four looks**: Classic, Steel, Horde and Alliance, and a UI size slider
- ⚡ **Levels gained at once** (one big quest turn-in) are noted as such instead of showing up as zero-second levels
- 🗂️ **Keeps your Level Time Tracker 1.x times** when you update

## 🚀 How to Use

1. Download the addon. If you're not using an addon manager, place the `LevelTimeTracker` folder in the `Interface/AddOns` folder of the version you play: `World of Warcraft/_retail_/Interface/AddOns` for Midnight, or `World of Warcraft/_forever_/Interface/AddOns` for Forever.
2. Log in. The mini tracker shows your level and how long you have been on it.
3. Level up! Level Time Tracker tells you in chat how long the level took.
4. Type `/ltt` (or click the mini tracker, or use the addon list on the minimap) to open the window.

## 🪟 The Window

| Page | What's on it |
|---|---|
| **Overview** | Your character, the time on this level (and the Pause button), the kills or quests to go, where this level's XP came from, the time to the next level, XP per hour, this session (kills per hour and your pace of the last 10 minutes), your most recent levels and your records |
| **Levels** | Every level with the time it took, its kills and quests, when you reached the next one, `/played` then and the zone. Point at a level for the XP its kills and quests gave. Click a column to sort |
| **Characters** | All your characters. Click one to see its levels, right-click to forget one |
| **Options** | Chat, the mini tracker, the window's size and look, and a list of the commands |

## ⌨️ Commands

| Command | What it does |
|---|---|
| `/ltt` | Open or close the window |
| `/ltt levels` | Every level of this character |
| `/ltt chars` | All your characters |
| `/ltt options` | The options |
| `/ltt mini` | Show or hide the mini tracker |
| `/ltt lock` | Lock or unlock the mini tracker |
| `/ltt pause` | Pause or resume the leveling time (`/ltt resume` only resumes) |
| `/ltt played` | Ask the game for `/played` again (and show it in chat) |
| `/ltt reset` | Delete this character's level times (asks first) |
| `/ltt help` | List the commands in chat |

You can also set keys for the window, the mini tracker and the pause in the game's key bindings, under **AddOns**.

## ⚙️ Options

Open them with `/ltt options`, or in the game's **Options → AddOns → Level Time Tracker**.

| Option | What it does |
|---|---|
| Tell me in chat when I level up | A line in chat with the time the level took |
| Compare with the level before | Adds how much faster or slower the level was |
| Show the mini tracker | The small box with your level, time and XP bar |
| Lock its position | The mini tracker can't be dragged |
| Keep it at max level | Without this, the mini tracker goes away at max level |
| Hide it in combat | The mini tracker steps aside while you fight |
| Show kills and quests to go | A line on the mini tracker with about how many kills or quests the level still takes, and your XP per hour of the last 10 minutes |
| Show the time to level up instead | The mini tracker's big number is the time to your next level (at your pace this session) instead of the time on this level |
| UI size | Makes the window and the mini tracker bigger or smaller |
| Look | Classic, Steel, Horde or Alliance |

## ❓ Good to Know

- **Time counts like `/played`.** When you log in, Level Time Tracker asks the game for `/played` once (without printing it in chat) and runs its own clock from there. AFK time while logged in counts, just like it does for `/played`.
- **The pause.** Click the pause button on the mini tracker (or **Pause** on the Overview, `/ltt pause` or a key) when you stop leveling for a while. The time on the level stands still and the paused time counts apart: records, comparisons, XP per hour, your pace of the last 10 minutes and the time to the next level only go by your leveling time, so they stand still while you're paused. A kill or a quest that gives XP ends the pause by itself, so you can't forget it; gathering, exploring and low-level quests (worth under a quarter of your usual quest XP) don't. The pause carries on through a `/reload` or logging out, and a level reached while paused keeps its paused part.
- **Kills and quests** are the kills that gave you XP (the game's "Boar dies, you gain 120 experience.") and the quests you turned in for XP. The kill or quest that finishes a level counts for that level. Counting began with version 2.1, so the level you were on then shows its counts in grey: they don't cover the whole level.
- **Kills or quests to go** go by your last 10 kills and quests. Rested XP doubles the XP of kills while it lasts, so it's taken into account.
- **Updating from 1.x?** Your old level times are kept and marked as such (1.x didn't keep dates or zones). Times that 1.x couldn't measure show as *not timed*.
- **XP per hour** needs a couple of minutes of play before it shows, so one quest turned in right after logging in doesn't look like your pace.
- **WoW: Forever's two-part names.** Characters are kept under their full name ("Drek Stone"), so characters with the same first name each keep their own times. If version 2.0.0 split a character's times in two after Forever stopped naming realms, they're joined back together the next time you log in on that character.

---

Thanks for checking out the addon.
