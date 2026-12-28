# CoA Cooldown Manager

Cooldown bars, resources, buff and debuff trackers and buff reminders for every class and spec of **Conquest of Azeroth** (3.3.5a client, Interface 30300). It has no dependencies and runs beside your unit frame addon.

## What it does

- **Setup guide:** opens on a new character and shows every big choice with live pictures of your own bars.
- **Cooldowns:** the bars Essential and Utility come filled with what your spec has for itself, and new spells join them as you learn them (can be switched off). Spells of the whole class, racials and trinkets wait under "Available". Add, remove and reorder spells, trinkets and items with a click or by dragging.
- **Buffs and debuffs:** as icons or as timer bars, also for your target, focus or pet. A buff you put on your pets can stand beside your own (type `pet:Name of the buff` to add one).
- **Resources:** power, the resource of your class (Felfury, Oaths, Static and so on) and a tracker for your spec. The game's own class resource is faded out while a bar shows the same; a switch keeps it.
- **Summons:** what fights for you, and how long it stays.
- **Reminders:** missing class buffs, food, flasks, weapon enchants, threat stance and pets. Group members without your buff can be listed by name, and each click buffs the next one.
- **Looks:** nine styles and eight presets with live previews of your own spells, per-bar settings, and your class colour for every colour.
- **One solid block:** bars that belong together share one width and one shadow and move together. It can be switched off.
- **Profiles:** every character has its own settings, if you like one set per spec. Copy them between characters or share them as a string.

## Installation

1. Download `CoACDM-x.y.z.zip` from the [releases](../../releases). The green "Code" button gives you a folder with the wrong name.
2. Unpack it into `Interface\AddOns`, so that `Interface\AddOns\CoACDM\CoACDM.toc` exists.
3. Close the game completely and start it again. After an update, `/reload` is not enough when new files came with it.

## Commands

| Command | What it does |
| --- | --- |
| `/ccdm` | opens the options |
| `/ccdm setup` | opens the setup guide |
| `/ccdm unlock` | moves the bars |
| `/ccdm reset` | default positions |
| `/ccdm status` | class, spec and bars in chat |
| `/ccdm errors` | errors of the addon, ready to copy |

## The font

The default font is Expressway. Its licence does not allow passing the file on, so it is **not included**. The addon uses the copy of DragonUI or ElvUI if one of them is in your AddOns folder. You can also put your own `Expressway.ttf` into `CoACDM\Media`. Without it, Arial Narrow takes its place. Any other font can be chosen under Appearance.

## Reporting a problem

Open an issue with your class, your spec and the text of `/ccdm errors`. Some spec trackers come from talent texts only and have not been seen in a log yet; the options mark them. Corrections are welcome.

## Credits

The default spells of each spec come from public boss logs on [coac-logs.org](https://coac-logs.org) and the client's spell data.

This is a fan project, not affiliated with Blizzard Entertainment or the Conquest of Azeroth team.
