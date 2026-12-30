# Changelog

## 1.3.2

- The bars no longer catch the mouse. With tooltips switched on, every icon blocked clicks and turning the camera, even icons that were not visible. Tooltips still work.
- Over a buff reminder the right mouse button turns the camera; a left click still casts. Reminders without anything to click let the mouse through.
- The grey block in the pictures stood for your character. It is now a small figure with a caption.
- The example of a summon has a picture instead of a question mark.

## 1.3.1

- Pictures of styles and presets no longer reach out of their cards. The icons beside a class resource (Oaths, for example) and its time now count as part of the picture, and example Oaths have their real icons instead of question marks.
- Fills of bars covered their frames and texts in the options after some clicks: the window climbed one step with each click until everything was on the same level.
- Your own presets can be renamed, and their cards say what is in them. "Before the update" is now called "Loose bars (old look)".

## 1.3.0

- New: a setup guide with live pictures of your own bars. Spec, layout, style, block, colours, spells, buffs, resources and reminders one after another. It opens once for new characters, and any time with `/ccdm setup` or the button in the options. "Undo all" takes everything back.
- Every character now has settings of its own instead of sharing the profile "Default". Characters you already play take a copy of what they used, so nothing changes at first. "Copy settings from..." under Profiles takes over another character's. Window size, position and the minimap button are per character too.
- Recommended spells go on Essential or Utility as soon as you learn them, now also on bars you have edited. A spell you took off stays off. The switch is in the guide and under General; when it is off, new spells wait under "Available".
- The options window can wear any colour, not only that of your class.
- Exported strings carry the name of your spec instead of your character's.

## 1.2.0

- Reminder for group members without your buff: while nobody without it is in range the icon is grey, faded and not clickable, and says "(not in range)".
- Buffs that go on one player at a time are no longer counted for the group by default. Switch on "Also buffs for one player at a time" under Buff reminders to get them back, now with the names of the players: each click buffs the next one from top to bottom. Players out of range or out of sight move to the end.
- The names can be shown for all group buffs or not at all, in the colour of each player's class or in one of your own.

## 1.1.1

- A spell without charges left shows the time until its next charge.
- Summons in one icon show the time of the one that stays longest, not of the first to go.

## 1.1.0

- Essential, Utility and Buffs start with the spells of your spec only. Spells of the whole class, racials, everything from the General tab and trinkets are no longer added by themselves; they stay under "Available". Lists you have edited stay as they are: "Default spells" brings the new ones.
- Cooldowns from your spec's talent tree appear once you know them, also when no log had them yet.
- The "Stone of Retreat" teleports are gone from all lists.
- New: buffs on your pets, with stacks and time, beside your own. Houndmaster shows Shadow Rage for you and for your hounds.
- Cells of a resource no longer touch each other above a short row of icons, and previews keep their gaps.

## 1.0.1

- Fixed "IsUsableSpell(): Invalid spell slot" and the same error in every other spell lookup, for all classes. It stopped the bars while the client's spellbook was loading or changing.
- Cooldowns stay as they are during that moment instead of showing the spell as ready.

## 1.0.0

First public release.

- Cooldown, buff, debuff, resource and summon bars with defaults for all classes and specs
- Buff reminders
- Nine styles, eight presets, profiles and sharing strings
- Bars join into one solid block (can be switched off)
- The game's own class resource is hidden while a bar shows the same (can be switched off)
